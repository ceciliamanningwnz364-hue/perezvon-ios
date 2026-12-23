//go:build ios

package main

/*
#include <stdlib.h>
#include <stdint.h>
int loadBrain(char*);
int embedPhrase(int64_t*,int,float*);
void* newVoice(char*,int16_t*,int);
void freeVoice(void*);
int applyVoice(void*,int16_t*,int,int16_t*,int);
*/
import "C"
import (
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"math"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"unsafe"
)

var brain atomic.Int32

//go:embed examples.json
var examples []byte
var vocab = map[string]int64{}

type embedding [312]float32

var base = map[string][]embedding{}
var lock sync.Mutex
var custom = map[string]embedding{}

func vector(t string) (v embedding) {
	ids := []int64{2}
	for _, w := range strings.Fields(norm(t)) {
		a := []rune(w)
		for i := 0; i < len(a); {
			j := len(a)
			id := int64(1)
			for ; j > i; j-- {
				key := string(a[i:j])
				if i > 0 {
					key = "##" + key
				}
				if x, ok := vocab[key]; ok {
					id = x
					break
				}
			}
			ids = append(ids, id)
			if j == i {
				break
			}
			i = j
		}
		if len(ids) >= 48 {
			break
		}
	}
	ids = append(ids[:min(len(ids), 48)], 3)
	if C.embedPhrase((*C.int64_t)(unsafe.Pointer(&ids[0])), C.int(len(ids)), (*C.float)(unsafe.Pointer(&v[0]))) == 0 {
		return
	}
	n := 0.
	for _, x := range v {
		n += float64(x * x)
	}
	if n > 0 {
		for i := range v {
			v[i] /= float32(math.Sqrt(n))
		}
	}
	return
}
func startBrain(ctx context.Context) {
	brain.Store(1)
	path := C.CString(root)
	defer C.free(unsafe.Pointer(path))
	b, e := os.ReadFile(filepath.Join(root, "vocab.txt"))
	if e != nil || C.loadBrain(path) == 0 {
		brain.Store(-1)
		return
	}
	for i, s := range strings.Split(string(b), "\n") {
		vocab[strings.TrimSpace(s)] = int64(i)
	}
	data := map[string]string{}
	if json.Unmarshal(examples, &data) != nil {
		brain.Store(-1)
		return
	}
	for id, s := range data {
		for _, w := range strings.Split(s, "|") {
			if ctx.Err() != nil {
				return
			}
			base[id] = append(base[id], vector(w))
		}
	}
	brain.Store(2)
}
func matchQuestion(t string, extra map[string]string) string {
	if brain.Load() != 2 || len(strings.Fields(t)) < 2 {
		return ""
	}
	lock.Lock()
	defer lock.Unlock()
	q := vector(short(t, 250))
	scores := map[string]float32{}
	rank := func(k string, v embedding) {
		var d float32
		for i, x := range q {
			d += x * v[i]
		}
		scores[k] = max(scores[k], d)
	}
	for k, vs := range base {
		for _, v := range vs {
			rank(k, v)
		}
	}
	for k, words := range extra {
		if step(k).Group != "Ответ" || step(k).Hints == "" {
			continue
		}
		for _, w := range strings.Split(words, ",") {
			if len([]rune(strings.TrimSpace(w))) < 4 {
				continue
			}
			v, ok := custom[w]
			if !ok {
				v = vector(w)
				if len(custom) > 256 {
					clear(custom)
				}
				custom[w] = v
			}
			rank(k, v)
		}
	}
	var best, second float32
	var result string
	for k, x := range scores {
		if x > best {
			second = best
			best = x
			result = k
		} else if x > second {
			second = x
		}
	}
	if best > .67 && best-second > .035 {
		return result
	}
	return ""
}
func pcmPtr(x []byte) *C.int16_t { return (*C.int16_t)(unsafe.Pointer(&x[0])) }
func convertVoice(dir string) error {
	path := C.CString(root)
	defer C.free(unsafe.Pointer(path))
	ref, e := os.ReadFile(filepath.Join(dir, "ref.raw"))
	if e != nil || len(ref) < 220500 {
		return errors.New("Нужен образец голоса.")
	}
	handle := C.newVoice(path, pcmPtr(ref), C.int(len(ref)/2))
	if handle == nil {
		return errors.New("Не удалось открыть OpenVoice. Проверьте память iPhone.")
	}
	defer C.freeVoice(handle)
	buf := make([]byte, 22050*2*31)
	for _, s := range scenario {
		data, e := os.ReadFile(filepath.Join(dir, s.ID+".src"))
		if e != nil || len(data) < 4000 || len(data) > 480000 {
			return errors.New("Проверьте аудио реплик.")
		}
		n := int(C.applyVoice(handle, pcmPtr(data), C.int(len(data)/2), pcmPtr(buf), C.int(len(buf)/2)))
		if n == 0 {
			return errors.New("Не удалось перенести голос на реплику «" + s.Title + "».")
		}
		if e = os.WriteFile(filepath.Join(dir, s.ID+".out"), buf[:n*2], 0600); e != nil {
			return e
		}
	}
	return nil
}
