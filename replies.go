package main

import (
	"errors"
	"os"
	"strings"
	"time"
)

type Reply struct {
	Questions []string
	Answer    string
}

func (b *Book) saveReplies(list []Reply) error {
	if len(list) > 150 {
		return errors.New("Максимум 150 ответов.")
	}
	seen := map[string]bool{}
	for i, r := range list {
		r.Answer = strings.TrimSpace(r.Answer)
		if len(r.Questions) < 1 || len(r.Questions) > 10 || len([]rune(r.Answer)) > 400 || norm(r.Answer) == "" {
			return errors.New("Для каждого ответа укажите 1–10 вопросов и текст до 400 знаков.")
		}
		for _, q := range r.Questions {
			n := norm(q)
			if seen[n] || n == "" || len([]rune(q)) > 200 {
				return errors.New("Проверьте повторяющиеся или пустые вопросы и лимит 200 знаков.")
			}
			seen[n] = true
		}
		list[i] = r
	}
	old := b.Replies
	b.Replies = list
	if err := b.save(); err != nil {
		b.Replies = old
		return err
	}
	return nil
}
func (r Rules) match(text string) string {
	n := norm(text)
	if n == "" || len(r.Replies) == 0 {
		return ""
	}
	var prompts [][]string
	for _, row := range r.Replies {
		for _, q := range row.Questions {
			if norm(q) == n {
				return row.Answer
			}
		}
		prompts = append(prompts, row.Questions)
	}
	if len(strings.Fields(n)) < 2 || brain.Load() != 2 {
		return ""
	}
	found, e := requestEngine(map[string]any{"op": "match", "questions": prompts, "text": short(n, 300)}, 30*time.Second)
	if e == nil && found.Index > 0 && found.Index <= len(r.Replies) {
		return r.Replies[found.Index-1].Answer
	}
	return ""
}
func (r Rules) respond(f Flow, text string) (Flow, Step, *result) {
	if r.Script == "repeat_call" || r.Script == "director" || f.Business {
		return r.business(f, text)
	}
	next, s := r.next(f, text)
	if text == "" || s.End != "" || s.ID == "later" || s.ID == "closing" || f.Last == "" {
		return next, s, nil
	}
	if answer := r.match(text); answer != "" {
		pcm, _ := approvedAudio(r.Voice, answer)
		f.Turns++
		f.Part = ""
		f.Repeated = false
		return f, Step{ID: "prepared", Title: "Ваш ответ", Text: answer}, &result{Text: answer, Audio: r.Delivery.apply(pcm)}
	}
	live := liveReply(text, s, next, r.Voice)
	if live != nil {
		live.Audio = r.Delivery.apply(live.Audio)
		s.Text = live.Text
		s.Title = "Ответ ИИ"
	}
	return next, s, live
}

// Cache the exact submitted text so subsequent calls do not wait for synthesis.
func approvedAudio(v, answer string) ([]byte, error) {
	if v == "clone" {
		v = "dmitri"
	}
	path := cacheName(v, answer)
	if pcm, e := os.ReadFile(path); e == nil && len(pcm) > 0 {
		return pcm, nil
	}
	var audio []byte
	for len(answer) > 0 {
		words := []rune(answer)
		cut := min(180, len(words))
		if cut < len(words) {
			for i := cut - 1; i > 75; i-- {
				if strings.ContainsRune(".!?;", words[i]) {
					cut = i + 1
					break
				}
			}
			if cut == 180 {
				for i := cut - 1; i > 0; i-- {
					if words[i] == ' ' {
						cut = i + 1
						break
					}
				}
			}
		}
		chunk := strings.TrimSpace(string(words[:cut]))
		answer = string(words[cut:])
		if chunk == "" {
			continue
		}
		pcm, e := renderSpeech(v, chunk)
		if e != nil {
			return nil, e
		}
		if len(audio) > 0 {
			audio = append(audio, make([]byte, 1920)...)
		}
		audio = append(audio, pcm...)
	}
	if len(audio) == 0 {
		return nil, errors.New("Укажите текст ответа.")
	}
	_ = saveFile(path, audio)
	return audio, nil
}
