package main

import (
	"encoding/binary"
	"errors"
	"fmt"
	"os"

	"path/filepath"
	"strings"
)

func (b *Book) cloneFolder() string {
	if !strings.HasPrefix(b.Clone, "voice-") || filepath.Base(b.Clone) != b.Clone || strings.ContainsAny(b.Clone, "/:\\") {
		return ""
	}
	return filepath.Join("data", b.Clone)
}
func (b *Book) cloneVoice(raw []byte) error {
	if len(raw) < 22050*2*5 || len(raw) > 22050*2*30 || len(raw)%2 != 0 {
		return errors.New("Нужна запись своего голоса длиной от 5 до 30 секунд.")
	}
	count := 0
	for i := 0; i < len(raw); i += 2 {
		v := int16(binary.LittleEndian.Uint16(raw[i:]))
		if v > 350 || v < -350 {
			count++
		}
	}
	if count < 11025 {
		return errors.New("Слышно слишком мало речи.")
	}
	dir, e := os.MkdirTemp("data", "voice-")
	if e != nil {
		return e
	}
	keep := false
	defer func() {
		if !keep {
			os.RemoveAll(dir)
		}
	}()
	tmp := *b
	tmp.Voice = "dmitri"
	tmp.Own = nil
	if e = os.WriteFile(filepath.Join(dir, "ref.raw"), raw, 0600); e != nil {
		return e
	}
	defer os.Remove(filepath.Join(dir, "ref.raw"))
	for _, s := range scenario {
		data, err := tmp.clip(s.ID)
		if err != nil {
			return err
		}
		path := filepath.Join(dir, s.ID+".src")
		if e = os.WriteFile(path, data, 0600); e != nil {
			return e
		}
		defer os.Remove(path)
	}
	if err := convertVoice(dir); err != nil {
		return err
	}
	for _, s := range scenario {
		path := filepath.Join(dir, s.ID+".out")
		x, e := os.ReadFile(path)
		if e != nil {
			return e
		}
		pcm, e := telephonePCM(x)
		if e != nil {
			return fmt.Errorf("%s — %w", s.Title, e)
		}
		if e = os.WriteFile(filepath.Join(dir, s.ID+".pcm"), pcm, 0600); e != nil {
			return e
		}
		os.Remove(path)
	}
	old, voice := b.cloneFolder(), b.Voice
	prev := b.Clone
	b.Clone = filepath.Base(dir)
	b.Voice = "clone"
	if e = b.save(); e != nil {
		b.Clone = prev
		b.Voice = voice
		return e
	}
	keep = true
	if old != "" && old != dir {
		removeClips(old)
	}
	return nil
}
func removeClips(dir string) {
	for _, s := range scenario {
		os.Remove(filepath.Join(dir, s.ID+".pcm"))
	}
	os.Remove(dir)
}
