package main

import (
	"context"
	"os"
	"path/filepath"
	"testing"
)

func TestMain(m *testing.M) { root = os.Getenv("NEVA_MODELS"); os.Exit(m.Run()) }
func TestSemantic(t *testing.T) {
	if root == "" {
		t.Skip("set NEVA_MODELS")
	}
	startBrain(context.Background())
	if brain.Load() != 2 {
		t.Fatal("RuBERT")
	}
	for q, expected := range map[string]string{"мы столько не потянем": "price", "надо посоветоваться с директором": "think", "а если что нибудь украдут": "agreement"} {
		if x := matchQuestion(q, nil); x != expected {
			t.Error(q, x)
		}
	}
}
func TestTimbre(t *testing.T) {
	if root == "" {
		t.Skip("set NEVA_MODELS")
	}
	dir := t.TempDir()
	r, _ := prompts.ReadFile("voices/natasha/hello.pcm")
	ref := make([]byte, len(r)/2*22050/8000*2)
	for i := 0; i < len(ref)/2; i++ {
		j := i * 8000 / 22050
		copy(ref[2*i:2*i+2], r[2*j:2*j+2])
	}
	if e := os.WriteFile(filepath.Join(dir, "ref.raw"), ref, 0600); e != nil {
		t.Fatal(e)
	}

	for _, s := range scenario {
		a, _ := prompts.ReadFile("voices/dmitri/" + s.ID + ".pcm")
		if e := os.WriteFile(filepath.Join(dir, s.ID+".src"), a, 0600); e != nil {
			t.Fatal(e)
		}
	}
	if err := convertVoice(dir); err != nil {
		t.Fatal(err)
	}
	for _, s := range scenario {
		if stat, e := os.Stat(filepath.Join(dir, s.ID+".out")); e != nil || stat.Size() < 4000 {
			t.Fatal(s.ID, e)
		}
	}
}
