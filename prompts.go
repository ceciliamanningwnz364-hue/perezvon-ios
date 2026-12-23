package main

import (
	"crypto/sha256"
	"embed"
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"os"

	"path/filepath"
	"strings"

	"unicode"
)

// All factory prompts are ready before the first call. The TTS process only
// runs when an operator changes text, never on a live phone line.
//
//go:embed voices/*/*.pcm
var prompts embed.FS
var speakers = map[string]string{"roman": "Роман", "vera": "Вера", "clone": "Мой голос", "natasha": "Наташа", "denis": "Денис", "dmitri": "Дмитрий"}

func (b *Book) speaker() string {
	if speakers[b.Voice] == "" || b.Voice == "clone" && b.cloneFolder() == "" {
		return "dmitri"
	}
	return b.Voice
}
func (b *Book) script() []Step {
	ss := append([]Step(nil), scenario...)
	for i, s := range ss {
		if b.speaker() != "dmitri" && b.speaker() != "clone" {
			ss[i].Text = strings.ReplaceAll(s.Text, "Я Дмитрий, голосовой ИИ", "Я голосовой помощник")
		}
		if (s.ID == "director" || s.ID == "hello") && b.speaker() != "clone" && b.speaker() != "dmitri" && b.speaker() != "roman" {
			ss[i].Text = strings.ReplaceAll(ss[i].Text, "Меня зовут Дмитрий, я", "Я")
		}
		if s.ID == "partner" && b.speaker() != "clone" && b.speaker() != "dmitri" && b.speaker() != "roman" {
			ss[i].Text = strings.ReplaceAll(ss[i].Text, "Понял.", "Понимаю.")
		}
		if text := b.Texts[s.ID]; text != "" {
			ss[i].Text = text
		}
	}
	return ss
}
func cacheName(speaker, text string) string {
	return fmt.Sprintf("data/say-%s-%x.pcm", speaker, sha256.Sum256([]byte(text)))
}
func (b *Book) clip(id string) ([]byte, error) {
	if step(id).ID == "" {
		return nil, errors.New("Неизвестная реплика.")
	}
	if b.Own[id] {
		return os.ReadFile(pathAudio(id))
	}
	v := b.speaker()
	if v == "clone" {
		data, e := os.ReadFile(filepath.Join(b.cloneFolder(), id+".pcm"))
		if os.IsNotExist(e) && step(id).Group == "Руководитель" {
			return prompts.ReadFile("voices/dmitri/" + id + ".pcm")
		}
		return data, e
	}
	if text := b.Texts[id]; text != "" {
		return os.ReadFile(cacheName(v, text))
	}
	return prompts.ReadFile("voices/" + v + "/" + id + ".pcm")
}
func (b *Book) lengths() map[string]float64 {
	out := map[string]float64{}
	for _, s := range scenario {
		var n int64
		if !b.Own[s.ID] && b.speaker() == "clone" {
			if fi, e := os.Stat(filepath.Join(b.cloneFolder(), s.ID+".pcm")); e == nil {
				n = fi.Size()
			} else if os.IsNotExist(e) && s.Group == "Руководитель" {
				if raw, e := b.clip(s.ID); e == nil {
					n = int64(len(raw))
				}
			}
		} else if b.Own[s.ID] || b.Texts[s.ID] != "" {
			path := pathAudio(s.ID)
			if !b.Own[s.ID] {
				path = cacheName(b.speaker(), b.Texts[s.ID])
			}
			if f, e := os.Stat(path); e == nil {
				n = f.Size()
			}
		} else {
			f, e := prompts.Open("voices/" + b.speaker() + "/" + s.ID + ".pcm")
			if e == nil {
				if info, e := f.Stat(); e == nil {
					n = info.Size()
				}
				f.Close()
			}
		}
		if n >= 4000 && n <= 480000 && n%2 == 0 {
			out[s.ID] = float64(n) / 16000
		}
	}
	return out
}
func (b *Book) changeText(id, text string) error {
	s := step(id)
	if s.ID == "" {
		return errors.New("Укажите реплику.")
	}
	text = strings.Join(strings.Fields(text), " ")
	if len([]rune(text)) > 220 || !strings.ContainsFunc(text, func(r rune) bool { return unicode.Is(unicode.Cyrillic, r) }) {
		return errors.New("Введите текст на русском языке длиной до 220 знаков.")
	}
	if (id == "repeat_call" || id == "director" || id == "hello" || id == "retail" || id == "home") && !strings.Contains(" "+norm(text)+" ", " ии ") && !strings.Contains(norm(text), "искусственный интеллект") && !strings.Contains(norm(text), "помощник") && !strings.Contains(norm(text), "робот") {
		return errors.New("Уточните в приветствии, что звонит робот или голосовой помощник.")
	}
	if text == s.Text {
		text = ""
	}
	if text != "" {
		for _, v := range []string{"natasha", "denis", "dmitri", "roman", "vera"} {
			path := cacheName(v, text)
			if f, e := os.Stat(path); e == nil && f.Size() >= 4000 && f.Size() <= 480000 && f.Size()%2 == 0 {
				continue
			}
			pcm, e := renderSpeech(v, text)
			if e != nil {
				return e
			}
			if saveFile(path, pcm) != nil {
				return errors.New("Не удалось записать звук. Проверьте права на папку data.")
			}
		}
	}
	old, own := b.Texts[id], b.Own[id]
	if old != text && b.cloneFolder() != "" {
		return errors.New("Для изменения текста удалите созданный голос в настройках и создайте его заново после правок.")
	}
	b.Texts[id] = text
	b.Own[id] = false
	if e := b.save(); e != nil {
		b.Texts[id], b.Own[id] = old, own
		return e
	}
	return nil
}
func telephonePCM(src []byte) ([]byte, error) {
	n := len(src) / 2
	if n < 3000 || n > 22050*31 {
		return nil, errors.New("Сократите текст до 30 секунд или уточните произношение.")
	}
	a := make([]float64, n)
	start, end := n, 0
	for i := range a {
		a[i] = float64(int16(binary.LittleEndian.Uint16(src[2*i:])))
		if math.Abs(a[i]) > 300 {
			start = min(start, i)
			end = i
		}
	}
	if end <= start {
		return nil, errors.New("Получилась тишина. Введите другую фразу.")
	}
	a = a[max(0, start-1323):min(n, end+2600)]
	dst := make([]float64, len(a)*8000/22050)
	if len(dst) < 2000 || len(dst) > 240000 {
		return nil, errors.New("Длина фразы должна быть от 0,25 до 30 секунд.")
	}
	peak := 0.0
	const width = 18
	const cut = 2.0 * 3500 / 22050
	for i := range dst {
		x := float64(i) * 22050 / 8000
		for j := max(0, int(x)-width+1); j <= min(len(a)-1, int(x)+width); j++ {
			d := math.Pi * (x - float64(j))
			w := cut
			if d != 0 {
				w = math.Sin(cut*d) / d
			}
			dst[i] += a[j] * w * (0.5 + 0.5*math.Cos(d/width))
		}
		peak = max(peak, math.Abs(dst[i]))
	}
	gain := min(3.0, 27000/max(1.0, peak))
	out := make([]byte, len(dst)*2)
	for i, x := range dst {
		binary.LittleEndian.PutUint16(out[2*i:], uint16(int16(math.Round(x*gain))))
	}
	return out, nil
}
