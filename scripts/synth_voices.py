#!/usr/bin/env python3
"""
Build-time Russian neural voice generator for NEVA 5.0 (runs in CI before iOS IPA packaging).
Synthesizes all scenario steps x 3 Russian Piper neural voices (Dmitri, Denis, Natasha)
with per-emotion prosody into:
  - voices/<voice>/<id>.pcm    (8 kHz mono Int16 LE PCM for SIP/RTP telephony & app playback)
  - voices_hd/<voice>/<id>.m4a (22.05 kHz mono AAC for HD OpenVoice V2 voice cloning on iPhone)
"""

import argparse
import array
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIO_SWIFT = ROOT / "Sources" / "Core" / "Scenario.swift"
CACHE_DIR = ROOT / "build" / "piper-cache"

PIPER_URL = "https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_linux_x86_64.tar.gz"

VOICE_MODELS = {
    "dmitri": {
        "name": "Дмитрий",
        "onnx": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/dmitri/medium/ru_RU-dmitri-medium.onnx",
        "json": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/dmitri/medium/ru_RU-dmitri-medium.onnx.json",
    },
    "denis": {
        "name": "Денис",
        "onnx": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/denis/medium/ru_RU-denis-medium.onnx",
        "json": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/denis/medium/ru_RU-denis-medium.onnx.json",
    },
    "natasha": {
        "name": "Наташа",
        "onnx": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/natasha/medium/ru_RU-natasha-medium.onnx",
        "json": "https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/natasha/medium/ru_RU-natasha-medium.onnx.json",
    },
}

EMOTION_PROSODY = {
    "friendly":   {"length_scale": 0.96, "noise_scale": 0.68, "noise_w": 0.82, "sentence_silence": 0.18},
    "empathetic": {"length_scale": 1.03, "noise_scale": 0.62, "noise_w": 0.78, "sentence_silence": 0.22},
    "confident":  {"length_scale": 0.95, "noise_scale": 0.66, "noise_w": 0.80, "sentence_silence": 0.16},
    "energetic":  {"length_scale": 0.91, "noise_scale": 0.72, "noise_w": 0.86, "sentence_silence": 0.14},
    "persuasive": {"length_scale": 0.94, "noise_scale": 0.70, "noise_w": 0.84, "sentence_silence": 0.16},
    "calm":       {"length_scale": 1.02, "noise_scale": 0.60, "noise_w": 0.75, "sentence_silence": 0.20},
}


def parse_scenario_steps(swift_path: Path):
    src = swift_path.read_text(encoding="utf-8")
    # Match Step( ... ) blocks inside defaultScenario
    start = src.find("public let defaultScenario")
    end = src.find("public func findStep", start)
    assert start != -1 and end != -1, "Could not locate defaultScenario in Scenario.swift"
    block = src[start:end]

    step_re = re.compile(
        r'Step\(\s*'
        r'id:\s*"([^"]+)",\s*title:\s*"([^"]+)",\s*group:\s*"([^"]+)",\s*'
        r'text:\s*"((?:[^"\\]|\\.)*)"'
        r'(?:.*?emotion:\s*\.(\w+))?'
        r'\s*\)',
        re.DOTALL,
    )
    steps = []
    for m in step_re.finditer(block):
        sid = m.group(1)
        title = m.group(2)
        text = m.group(4).replace('\\"', '"')
        emotion = m.group(5) or "confident"
        steps.append({"id": sid, "title": title, "text": text, "emotion": emotion})
    assert len(steps) >= 60, f"Expected >= 60 scenario steps, parsed only {len(steps)}"
    return steps


def prepare_tts_text(text: str, voice_id: str) -> str:
    t = text
    if voice_id == "denis":
        t = t.replace("Меня зовут Дмитрий", "Меня зовут Денис")
    elif voice_id == "natasha":
        t = t.replace("Меня зовут Дмитрий", "Меня зовут Наташа")

    # Expand security & business abbreviations for crisp, natural Russian Piper pronunciation
    replacements = [
        ("«НЕВА»", "Нева"),
        ("«", ""),
        ("»", ""),
        (" — ", ", "),
        ("КТС", "ка-тэ-эс"),
        ("ОПС", "о-пэ-эс"),
        ("ГБР", "гэ-бэ-эр"),
        ("СКУД", "скуд"),
        ("ЧОПом", "чопом"),
        ("ЧОПа", "чопа"),
        ("ЧОП", "чоп"),
        ("МЧС", "эм-чэ-эс"),
        ("ЮФО", "ю-эф-о"),
        ("WhatsApp", "ватсап"),
        ("Telegram", "телеграм"),
        ("эконом-расчёт", "эконом расчёт"),
    ]
    for src, dst in replacements:
        t = t.replace(src, dst)

    t = re.sub(r"\bОС\b", "о-эс", t)
    t = re.sub(r"\bКП\b", "ка-пэ", t)
    t = re.sub(r"\s+", " ", t).strip()
    return t


def download_file(url: str, dst: Path):
    if dst.exists() and dst.stat().st_size > 1000:
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_suffix(dst.suffix + ".part")
    subprocess.run(
        ["curl", "-fL", "--retry", "6", "--retry-all-errors", "--retry-delay", "3", "--connect-timeout", "20", url, "-o", str(tmp)],
        check=True,
    )
    tmp.replace(dst)


def ensure_piper() -> Path:
    piper_bin = CACHE_DIR / "piper" / "piper"
    if piper_bin.exists():
        return piper_bin
    tarball = CACHE_DIR / "piper_linux_x86_64.tar.gz"
    download_file(PIPER_URL, tarball)
    subprocess.run(["tar", "-xzf", str(tarball), "-C", str(CACHE_DIR)], check=True)
    assert piper_bin.exists(), f"Piper binary missing at {piper_bin}"
    os.chmod(piper_bin, 0o755)
    return piper_bin


def ensure_voice_model(voice_id: str) -> tuple[Path, Path]:
    info = VOICE_MODELS[voice_id]
    onnx_path = CACHE_DIR / "models" / f"{voice_id}.onnx"
    json_path = CACHE_DIR / "models" / f"{voice_id}.onnx.json"
    download_file(info["onnx"], onnx_path)
    download_file(info["json"], json_path)

    # Strip multi-character phoneme keys (required for ru_RU-natasha-medium in Piper C++ loader)
    cfg = json.loads(json_path.read_text(encoding="utf-8"))
    pmap = cfg.get("phoneme_id_map", {})
    cleaned = {k: v for k, v in pmap.items() if len(k) == 1}
    if len(cleaned) != len(pmap):
        cfg["phoneme_id_map"] = cleaned
        json_path.write_text(json.dumps(cfg, ensure_ascii=False, indent=2), encoding="utf-8")
    return onnx_path, json_path


def trim_and_normalize_wav(wav_in: Path, wav_out: Path, target_peak: int = 27500):
    with wave.open(str(wav_in), "rb") as w:
        rate = w.getframerate()
        nch = w.getnchannels()
        sw = w.getsampwidth()
        raw = w.readframes(w.getnframes())
    assert nch == 1 and sw == 2, f"Unexpected WAV format: ch={nch} sw={sw}"

    samples = array.array("h")
    samples.frombytes(raw)
    if sys.byteorder != "little":
        samples.byteswap()

    n = len(samples)
    start = n
    end = 0
    peak = 1
    for i, s in enumerate(samples):
        a = abs(s)
        if a > peak:
            peak = a
        if a > 220:
            if i < start:
                start = i
            end = i
    if end <= start:
        start, end = 0, n - 1

    pad_before = int(rate * 0.05)
    pad_after = int(rate * 0.12)
    s0 = max(0, start - pad_before)
    s1 = min(n, end + pad_after)
    sliced = samples[s0:s1]

    gain = min(3.2, float(target_peak) / float(peak))
    out = array.array("h", (max(-32768, min(32767, int(round(v * gain)))) for v in sliced))
    if sys.byteorder != "little":
        out.byteswap()

    with wave.open(str(wav_out), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(out.tobytes())


def synthesize_voice(piper_bin: Path, voice_id: str, steps: list[dict]):
    onnx_path, json_path = ensure_voice_model(voice_id)
    pcm_dir = ROOT / "voices" / voice_id
    hd_dir = ROOT / "voices_hd" / voice_id
    pcm_dir.mkdir(parents=True, exist_ok=True)
    hd_dir.mkdir(parents=True, exist_ok=True)

    # Remove stale clips no longer in scenario
    valid_ids = {s["id"] for s in steps}
    for old in list(pcm_dir.glob("*.pcm")):
        if old.stem not in valid_ids:
            old.unlink()
    for old in list(hd_dir.glob("*.m4a")):
        if old.stem not in valid_ids:
            old.unlink()

    # Group by emotion so each Piper invocation synthesizes a batch with one model load
    by_emotion: dict[str, list[dict]] = {}
    for s in steps:
        by_emotion.setdefault(s["emotion"], []).append(s)

    with tempfile.TemporaryDirectory(prefix=f"neva-{voice_id}-") as tmpdir:
        tmp = Path(tmpdir)
        for emotion, group in by_emotion.items():
            prosody = EMOTION_PROSODY.get(emotion, EMOTION_PROSODY["confident"])
            lines = []
            for s in group:
                wav_raw = tmp / f"{s['id']}_raw.wav"
                spoken = prepare_tts_text(s["text"], voice_id)
                lines.append(json.dumps({"text": spoken, "output_file": str(wav_raw)}, ensure_ascii=False))

            cmd = [
                str(piper_bin),
                "--model", str(onnx_path),
                "--config", str(json_path),
                "--json-input",
                "--length_scale", str(prosody["length_scale"]),
                "--noise_scale", str(prosody["noise_scale"]),
                "--noise_w", str(prosody["noise_w"]),
                "--sentence_silence", str(prosody["sentence_silence"]),
            ]
            res = subprocess.run(
                cmd,
                input=("\n".join(lines) + "\n").encode("utf-8"),
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            if res.returncode != 0:
                sys.stderr.write(res.stderr.decode("utf-8", errors="replace") + "\n")
                raise RuntimeError(f"Piper failed for voice={voice_id}, emotion={emotion}")

            for s in group:
                wav_raw = tmp / f"{s['id']}_raw.wav"
                wav_clean = tmp / f"{s['id']}_clean.wav"
                assert wav_raw.exists() and wav_raw.stat().st_size > 4000, f"Missing raw WAV for {voice_id}/{s['id']}"
                trim_and_normalize_wav(wav_raw, wav_clean)

                # 1. Wideband 22.05 kHz AAC (.m4a) for HD OpenVoice V2 voice cloning on iPhone
                m4a_out = hd_dir / f"{s['id']}.m4a"
                subprocess.run(
                    [
                        "ffmpeg", "-y", "-loglevel", "error",
                        "-i", str(wav_clean),
                        "-af", "highpass=f=75",
                        "-ar", "22050", "-ac", "1",
                        "-c:a", "aac", "-b:a", "64k",
                        "-movflags", "+faststart",
                        str(m4a_out),
                    ],
                    check=True,
                )

                # 2. Narrowband 8 kHz Int16 LE mono PCM (.pcm) for SIP G.711 & instant playback
                pcm_out = pcm_dir / f"{s['id']}.pcm"
                subprocess.run(
                    [
                        "ffmpeg", "-y", "-loglevel", "error",
                        "-i", str(wav_clean),
                        "-af", "highpass=f=120,lowpass=f=3600",
                        "-ar", "8000", "-ac", "1",
                        "-f", "s16le", "-acodec", "pcm_s16le",
                        str(pcm_out),
                    ],
                    check=True,
                )

                pcm_size = pcm_out.stat().st_size
                m4a_size = m4a_out.stat().st_size
                assert 16000 <= pcm_size <= 560000 and pcm_size % 2 == 0, (
                    f"Bad PCM size for {voice_id}/{s['id']}: {pcm_size} bytes"
                )
                assert m4a_size >= 3000, f"Bad M4A size for {voice_id}/{s['id']}: {m4a_size} bytes"

    print(f"✓ Synthesized {len(steps)} clips (PCM 8k + HD M4A 22k) for voice '{voice_id}'")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true", help="Only parse and validate scenario steps")
    args = parser.parse_args()

    steps = parse_scenario_steps(SCENARIO_SWIFT)
    print(f"Parsed {len(steps)} scenario steps from {SCENARIO_SWIFT.name}")
    if args.dry_run:
        for i, s in enumerate(steps, 1):
            spoken = prepare_tts_text(s["text"], "dmitri")
            print(f"{i:02d}. [{s['emotion']:10s}] {s['id']:16s} -> {spoken[:70]}")
        return

    assert shutil.which("ffmpeg"), "ffmpeg is required"
    piper_bin = ensure_piper()
    for voice_id in ["dmitri", "denis", "natasha"]:
        synthesize_voice(piper_bin, voice_id, steps)
    print(f"ALL {len(steps) * 3} VOICE CLIPS READY (8kHz PCM + 22.05kHz HD M4A)")


if __name__ == "__main__":
    main()
