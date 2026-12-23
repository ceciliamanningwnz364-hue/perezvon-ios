package main

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestPCModels(t *testing.T) {
	base := os.Getenv("NEVA_PC_TEST")
	if base == "" {
		t.Skip("requires portable Windows package")
	}
	root = base
	defer stopEngine()
	if err := initModel(); err != nil {
		t.Fatal(err)
	}
	topic, err := requestEngine(map[string]any{"op": "topic", "text": "Слишком долго ждали экипаж", "previous": step("priority").Text, "service": "Тревожная кнопка", "provider": "Есть охрана"}, time.Minute)
	if err != nil || topic.Text == "" {
		t.Fatal("topic", err)
	}
	t.Log("topic", topic.Text)
	rul := Rules{Replies: []Reply{{[]string{"сколько стоит установка сигнализации"}, "Сначала уточним объект."}, {[]string{"как быстро приезжает группа"}, "Срок зависит от адреса."}}}
	if got := rul.match("какая цена монтажа сигнализации"); got != "Сначала уточним объект." {
		t.Fatal("RuBERT match", got)
	}
	if got := rul.match("вы работаете в выходные"); got != "" {
		t.Fatal("Unrelated response", got)
	}
	for _, v := range []string{"dmitri", "denis", "natasha", "roman", "vera"} {
		b, e := renderSpeech(v, "Добрый день! Подскажите, сколько стоит охрана дома?")
		if e != nil {
			t.Fatal(e)
		}
		r, e := requestEngine(map[string]any{"op": "listen", "audio": b}, time.Minute)
		if e != nil || r.Text == "" {
			t.Fatal(v, e)
		}
		t.Log(v, r.Text)
	}
	r, e := requestEngine(map[string]any{"op": "reply", "text": "Что делать, если сработала сигнализация?", "voice": "dmitri"}, time.Minute)
	if e != nil || len(r.Audio) < 6000 || r.Text == "" {
		t.Fatal("LLM", e)
	}
	t.Log(r.Text)
	dir := t.TempDir()
	if e = os.WriteFile(filepath.Join(dir, "ref.raw"), r.Audio, 0600); e != nil {
		t.Fatal(e)
	}
	src, e := prompts.ReadFile("voices/dmitri/hello.pcm")
	if e != nil {
		t.Fatal(e)
	}
	if e = os.WriteFile(filepath.Join(dir, "hello.src"), src, 0600); e != nil {
		t.Fatal(e)
	}
	if e = convertVoice(dir); e != nil {
		t.Fatal(e)
	}
	raw, e := os.ReadFile(filepath.Join(dir, "hello.out"))
	if e != nil {
		t.Fatal(e)
	}
	if _, e = telephonePCM(raw); e != nil {
		t.Fatal(e)
	}
}

func TestPCDialogue(t *testing.T) {
	for input, want := range map[string]string{"нужен скуд": "skud", "ктс и ос": "kts_os", "нужна пожарная сигнализация": "ops_fire"} {
		flow, _ := next(Flow{Last: "hello"}, input, nil)
		if flow.Part != want {
			t.Error(input, flow)
		}
	}
	_, stop := next(Flow{Last: "hello"}, "не звоните мне по поводу ктс", nil)
	if stop.ID != "block" {
		t.Fatal(stop)
	}
}
