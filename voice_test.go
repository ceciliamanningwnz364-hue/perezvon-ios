package main

import (
	"bytes"
	"encoding/binary"
	"os"
	"path/filepath"
	"testing"
)

func TestVoiceFiles(t *testing.T) {
	files, _ := filepath.Glob(os.Getenv("VOICE_SAMPLES") + "/*.wav")
	if len(files) == 0 || os.Getenv("VOICE_SAMPLES") == "" {
		t.Skip("Set VOICE_SAMPLES to folder with 8 kHz 16-bit mono WAV files")
	}
	for _, p := range files {
		d, e := newDecoder(nil)
		if e != nil {
			t.Fatal(e)
		}
		b, _ := os.ReadFile(p)
		j := bytes.Index(b, []byte("data")) + 8
		x := make([]int16, (len(b)-j)/2)
		binary.Read(bytes.NewReader(b[j:]), binary.LittleEndian, x)
		s := ""
		for len(x) > 0 {
			n := min(len(x), 800)
			y, e := d.feed(x[:n])
			if e != nil {
				t.Fatal(e)
			}
			s += y
			x = x[n:]
		}
		s += d.finish()
		d.close()
		_, st := next(Flow{Last: "hello"}, s, nil)
		t.Log(p, s, st.ID)
	}
}
