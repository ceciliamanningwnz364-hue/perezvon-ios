#include "onnxruntime_cxx_api.h"
#include <vector>
#include <array>
#include <cmath>
#include <random>
#include <complex>
#include <algorithm>
#include <memory>
#include <string>
#include <cstring>
#include <stdint.h>

using Vec = std::vector<float>;
using namespace std;

static Ort::Env &environment() {
    static Ort::Env env(ORT_LOGGING_LEVEL_ERROR, "NEVA");
    return env;
}

static unique_ptr<Ort::Session> loadNet(const char* root, const char* file) {
    Ort::SessionOptions opt;
    opt.SetIntraOpNumThreads(2);
    opt.SetInterOpNumThreads(1);
    opt.DisableCpuMemArena();
    opt.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_BASIC);
    return make_unique<Ort::Session>(environment(), (string(root) + "/" + file).c_str(), opt);
}

template<class T>
Ort::Value tensor(T* x, size_t len, initializer_list<int64_t> shape) {
    auto mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    return Ort::Value::CreateTensor<T>(mem, x, len, shape.begin(), shape.size());
}

static unique_ptr<Ort::Session> bert;

extern "C" int loadBrain(const char* path) {
    try {
        bert = loadNet(path, "model.onnx");
        return 1;
    } catch (...) {
        return 0;
    }
}

extern "C" int embedPhrase(const int64_t* ids, int count, float* result) {
    try {
        if (!bert || count <= 0) return 0;
        vector<int64_t> idBuf(ids, ids + count);
        vector<int64_t> masks(count, 1);
        Ort::Value xs[] = {
            tensor(idBuf.data(), count, {1, count}),
            tensor(masks.data(), count, {1, count})
        };
        const char* names[] = {"input_ids", "attention_mask"};
        const char* output = "sentence_embedding";
        auto y = bert->Run(Ort::RunOptions{nullptr}, names, xs, 2, &output, 1);
        if (y[0].GetTensorTypeAndShapeInfo().GetElementCount() != 312) return 0;
        copy_n(y[0].GetTensorData<float>(), 312, result);
        return 1;
    } catch (...) {
        return 0;
    }
}

// Band-limited Hann-windowed sinc resampling to 22050 Hz + 80 Hz DC/rumble high-pass filter.
static Vec resampleTo22050(const int16_t* src, int n, int rate) {
    if (n <= 0 || rate <= 0) return {};
    Vec out;
    if (rate == 22050) {
        out.resize(size_t(n));
        for (int i = 0; i < n; i++) out[size_t(i)] = float(src[i]) / 32768.0f;
    } else {
        int len = int(ceil(double(n) * 22050.0 / double(rate)));
        out.resize(size_t(len), 0.0f);
        const int radius = 12;
        const double ratio = double(rate) / 22050.0;
        const double cutoff = min(1.0, 22050.0 / double(rate)) * 0.92;
        for (int i = 0; i < len; i++) {
            double pos = double(i) * ratio;
            int center = int(floor(pos));
            double sum = 0.0;
            double wsum = 0.0;
            int j0 = max(0, center - radius + 1);
            int j1 = min(n - 1, center + radius);
            for (int j = j0; j <= j1; j++) {
                double d = pos - double(j);
                double x = M_PI * d;
                double s = (fabs(x) < 1e-9) ? cutoff : (sin(cutoff * x) / x);
                double w = 0.5 * (1.0 + cos(M_PI * d / double(radius)));
                double k = s * w;
                sum += double(src[j]) * k;
                wsum += k;
            }
            out[size_t(i)] = float((wsum > 1e-6 ? sum / wsum : 0.0) / 32768.0);
        }
    }
    // 1st-order high-pass filter (~80 Hz @ 22050 Hz) to remove rumble & DC offset
    const float alpha = 0.977f;
    float prevX = 0.0f, prevY = 0.0f;
    for (size_t i = 0; i < out.size(); i++) {
        float x = out[i];
        float y = alpha * (prevY + x - prevX);
        prevX = x;
        prevY = y;
        out[i] = y;
    }
    return out;
}

// Energy-based Voice Activity Detection to strip silence & background hiss from reference audio.
static Vec stripSilenceVAD(const Vec& a) {
    const size_t frame = 441; // 20 ms at 22050 Hz
    if (a.size() < frame * 10) return a;
    size_t numFrames = a.size() / frame;
    vector<float> rms(numFrames, 0.0f);
    float peakRms = 0.0f;
    for (size_t i = 0; i < numFrames; i++) {
        double e = 0.0;
        for (size_t j = 0; j < frame; j++) {
            float v = a[i * frame + j];
            e += double(v) * double(v);
        }
        rms[i] = sqrtf(float(e / double(frame)));
        peakRms = max(peakRms, rms[i]);
    }
    if (peakRms < 1e-4f) return a;
    float thresh = max(0.010f, peakRms * 0.09f);
    vector<uint8_t> keep(numFrames, 0);
    // Keep voiced frames + 4 frames (80 ms) hangover padding on each side
    for (size_t i = 0; i < numFrames; i++) {
        if (rms[i] >= thresh) {
            size_t s = (i >= 4) ? (i - 4) : 0;
            size_t e = min(numFrames - 1, i + 4);
            for (size_t k = s; k <= e; k++) keep[k] = 1;
        }
    }
    Vec clean;
    clean.reserve(a.size());
    for (size_t i = 0; i < numFrames; i++) {
        if (keep[i]) {
            clean.insert(clean.end(), a.begin() + ptrdiff_t(i * frame), a.begin() + ptrdiff_t((i + 1) * frame));
        }
    }
    if (clean.size() < 22050 * 2) return a; // fallback if too little passed VAD
    // Cap at 30 seconds of pure active speech for fast, stable embedding extraction
    if (clean.size() > 22050 * 30) clean.resize(22050 * 30);
    // RMS normalize to comfortable level (~0.12 RMS) without clipping
    double sumSq = 0.0;
    float peak = 1e-4f;
    for (float v : clean) { sumSq += double(v) * double(v); peak = max(peak, fabsf(v)); }
    float curRms = sqrtf(float(sumSq / double(clean.size())));
    float gain = min(0.90f / peak, 0.12f / max(1e-4f, curRms));
    for (float& v : clean) v *= gain;
    return clean;
}

// OpenVoice V2 STFT: 1024-point periodic Hann window, hop=256, 384-sample reflection padding.
static Vec stftMagnitude(const Vec& a) {
    int len = int(a.size());
    if (len < 1024) return {};
    int frames = len / 256;
    Vec spec;
    spec.reserve(size_t(frames) * 513);
    for (int i = 0; i < frames; i++) {
        complex<float> x[1024];
        for (int j = 0; j < 1024; j++) {
            int k = abs(i * 256 + j - 384);
            if (k >= len) k = max(0, min(len - 1, 2 * len - k - 2));
            x[j] = a[size_t(k)] * float(0.5 - 0.5 * cos(2.0 * M_PI * j / 1024.0));
        }
        for (int u = 1, v = 0; u < 1024; u++) {
            int bit = 512;
            for (; v & bit; bit >>= 1) v ^= bit;
            v ^= bit;
            if (u < v) swap(x[u], x[v]);
        }
        for (int step = 1; step < 1024; step *= 2) {
            complex<float> w = polar(1.0f, float(-M_PI / step));
            for (int j = 0; j < 1024; j += step * 2) {
                complex<float> mult = 1.0f;
                for (int k = j; k < j + step; k++) {
                    auto b = x[k + step] * mult;
                    x[k + step] = x[k] - b;
                    x[k] += b;
                    mult *= w;
                }
            }
        }
        for (int j = 0; j <= 512; j++) {
            spec.push_back(sqrtf(norm(x[j]) + 1e-6f));
        }
    }
    return spec;
}

static Vec runSpeakerEncoder(Ort::Session& encoder, const Vec& spec) {
    int64_t frames = int64_t(spec.size() / 513);
    if (frames <= 0) throw 1;
    Vec mutableSpec = spec;
    auto x = tensor(mutableSpec.data(), mutableSpec.size(), {1, frames, 513});
    const char* name = "spec";
    auto out = encoder.GetOutputNameAllocated(0, Ort::AllocatorWithDefaultOptions{});
    const char* dst = out.get();
    auto y = encoder.Run(Ort::RunOptions{nullptr}, &name, &x, 1, &dst, 1);
    if (y[0].GetTensorTypeAndShapeInfo().GetElementCount() != 256) throw 1;
    auto p = y[0].GetTensorData<float>();
    return Vec(p, p + 256);
}

// Compute averaged speaker embedding across ~5-second active speech chunks (matches OpenVoice V2 se_extractor).
static Vec extractAveragedEmbedding(Ort::Session& encoder, const Vec& audio22k) {
    Vec clean = stripSilenceVAD(audio22k);
    const size_t chunkSamples = 22050 * 5;
    if (clean.size() <= chunkSamples + 22050 * 2) {
        Vec spec = stftMagnitude(clean);
        return runSpeakerEncoder(encoder, spec);
    }
    Vec avg(256, 0.0f);
    int chunks = 0;
    for (size_t off = 0; off + 22050 * 2 <= clean.size(); off += chunkSamples) {
        size_t end = min(clean.size(), off + chunkSamples);
        Vec slice(clean.begin() + ptrdiff_t(off), clean.begin() + ptrdiff_t(end));
        Vec spec = stftMagnitude(slice);
        if (spec.empty()) continue;
        Vec emb = runSpeakerEncoder(encoder, spec);
        for (int i = 0; i < 256; i++) avg[size_t(i)] += emb[size_t(i)];
        chunks++;
    }
    if (chunks == 0) {
        Vec spec = stftMagnitude(clean);
        return runSpeakerEncoder(encoder, spec);
    }
    for (int i = 0; i < 256; i++) avg[size_t(i)] /= float(chunks);
    return avg;
}

struct Voice {
    unique_ptr<Ort::Session> encoder, converter;
    Vec target;
};

extern "C" int extractSpeakerEmbedding(const char* path, const int16_t* raw, int n, int sampleRate, float* outEmbedding256) {
    try {
        if (!path || !raw || n < 2000 || !outEmbedding256) return 0;
        auto enc = loadNet(path, "ref_encoder.onnx");
        Vec audio = resampleTo22050(raw, n, sampleRate);
        Vec emb = extractAveragedEmbedding(*enc, audio);
        copy_n(emb.data(), 256, outEmbedding256);
        return 1;
    } catch (...) {
        return 0;
    }
}

extern "C" void* newVoice(const char* path, const int16_t* raw, int n) {
    try {
        auto v = make_unique<Voice>();
        v->encoder = loadNet(path, "ref_encoder.onnx");
        v->converter = loadNet(path, "converter.onnx");
        Vec audio = resampleTo22050(raw, n, 22050);
        v->target = extractAveragedEmbedding(*v->encoder, audio);
        return v.release();
    } catch (...) {
        return nullptr;
    }
}

extern "C" void* newVoiceWithEmbedding(const char* path, const float* targetEmbedding256) {
    try {
        if (!path || !targetEmbedding256) return nullptr;
        auto v = make_unique<Voice>();
        v->encoder = loadNet(path, "ref_encoder.onnx");
        v->converter = loadNet(path, "converter.onnx");
        v->target.assign(targetEmbedding256, targetEmbedding256 + 256);
        return v.release();
    } catch (...) {
        return nullptr;
    }
}

extern "C" void freeVoice(void* ptr) {
    delete static_cast<Voice*>(ptr);
}

extern "C" int applyVoiceWithParams(
    void* ptr,
    const int16_t* raw,
    int n,
    int sampleRate,
    const float* srcEmbedding256,
    float tau,
    int16_t* out,
    int cap
) {
    try {
        auto v = static_cast<Voice*>(ptr);
        if (!v || !raw || n <= 0 || !out || cap <= 0) return 0;

        Vec audio22k = resampleTo22050(raw, n, sampleRate);
        Vec f = stftMagnitude(audio22k);
        int64_t t = int64_t(f.size() / 513);
        if (t <= 0) return 0;

        Vec src;
        if (srcEmbedding256 != nullptr) {
            src.assign(srcEmbedding256, srcEmbedding256 + 256);
        } else {
            src = runSpeakerEncoder(*v->encoder, f);
        }

        Vec spec(f.size());
        for (int64_t i = 0; i < t; i++) {
            for (int64_t j = 0; j < 513; j++) {
                spec[size_t(j * t + i)] = f[size_t(i * 513 + j)];
            }
        }

        // OpenVoice V2 scales posterior noise by tau (default ~0.22-0.30, NOT 1.0!).
        float clampedTau = max(0.05f, min(0.55f, tau));
        Vec noise(size_t(t) * 192);
        mt19937 gen(42);
        normal_distribution<float> dist(0.0f, clampedTau);
        for (auto& val : noise) val = dist(gen);

        Ort::Value xs[] = {
            tensor(spec.data(), spec.size(), {1, 513, t}),
            tensor(noise.data(), noise.size(), {1, 192, t}),
            tensor(src.data(), 256, {1, 256, 1}),
            tensor(v->target.data(), 256, {1, 256, 1})
        };
        const char* names[] = {"spec", "noise", "src_se", "tgt_se"};
        auto label = v->converter->GetOutputNameAllocated(0, Ort::AllocatorWithDefaultOptions{});
        const char* name = label.get();
        auto y = v->converter->Run(Ort::RunOptions{nullptr}, names, xs, 4, &name, 1);
        size_t count = y[0].GetTensorTypeAndShapeInfo().GetElementCount();
        if (count > size_t(cap)) return 0;

        const float* p = y[0].GetTensorData<float>();
        float peak = 0.0f;
        for (size_t i = 0; i < count; i++) {
            if (!isfinite(p[i])) return 0;
            peak = max(peak, fabsf(p[i]));
        }
        if (peak < 0.003f) return 0;

        // Soft limiter + clean normalization (keeps speech warm and dynamic)
        float scale = 27500.0f / peak;
        for (size_t i = 0; i < count; i++) {
            float s = p[i] * scale;
            s = max(-32000.0f, min(32000.0f, s));
            out[i] = int16_t(s);
        }
        return int(count);
    } catch (...) {
        return 0;
    }
}

extern "C" int applyVoice(void* ptr, const int16_t* raw, int n, int16_t* out, int cap) {
    return applyVoiceWithParams(ptr, raw, n, 8000, nullptr, 0.22f, out, cap);
}
