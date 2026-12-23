package main

import (
	"bufio"
	"context"
	_ "embed"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const accountPath = "data/sip.bin"

func desktop() {
	release, e := lockDesktop()
	if e != nil {
		fmt.Println("НЕВА уже открыта или недоступна:", e)
		time.Sleep(5 * time.Second)
		return
	}
	defer release()
	path, err := os.Executable()
	if err != nil {
		panic(err)
	}
	root = filepath.Dir(path)
	home, err := os.UserConfigDir()
	if err != nil {
		panic(err)
	}
	home = filepath.Join(home, "NEVA-PC")
	if err = os.MkdirAll(home, 0700); err != nil {
		panic(err)
	}
	if err = os.Chdir(home); err != nil {
		panic(err)
	}
	defer stopEngine()
	go func() {
		url := <-ready
		fmt.Println("НЕВА 6.0  •  Windows\nОткройте в браузере на этом компьютере:", url, "\nНе закрывайте это окно до выхода из программы.")
		if runtime.GOOS == "windows" {
			exec.Command("rundll32.exe", "url.dll,FileProtocolHandler", url).Run()
		}
	}()
	if e := run(); e != nil {
		fmt.Println(e)
		time.Sleep(10 * time.Second)
	}
}

var brain atomic.Int32
var engine struct {
	sync.Mutex
	cmd    *exec.Cmd
	input  io.WriteCloser
	output *bufio.Reader
}

type result struct {
	Index int
	Text  string
	Audio []byte
	Error string
}

func stopEngine() { engine.Lock(); defer engine.Unlock(); resetEngine() }
func resetEngine() {
	if engine.cmd != nil {
		engine.input.Close()
		engine.cmd.Process.Kill()
		engine.cmd.Wait()
		engine.cmd = nil
	}
	brain.Store(-1)
}
func requestEngine(q map[string]any, timeout time.Duration) (result, error) {
	engine.Lock()
	defer engine.Unlock()
	var r result
	if engine.cmd == nil {
		cmd := exec.Command(filepath.Join(root, "runtime", "python.exe"), "-u", filepath.Join(root, "engine.py"))
		cmd.Dir = root
		cmd.Stderr = os.Stderr
		in, e := cmd.StdinPipe()
		if e != nil {
			return r, e
		}
		out, e := cmd.StdoutPipe()
		if e != nil {
			in.Close()
			return r, e
		}
		if e = cmd.Start(); e != nil {
			in.Close()
			out.Close()
			return r, errors.New("Распакуйте весь архив НЕВА вместе с папкой runtime.")
		}
		engine.cmd = cmd
		engine.input = in
		engine.output = bufio.NewReader(out)
	}
	proc := engine.cmd.Process
	timer := time.AfterFunc(timeout, func() { proc.Kill() })
	defer timer.Stop()
	e := json.NewEncoder(engine.input).Encode(q)
	if e == nil {
		var line []byte
		line, e = engine.output.ReadBytes('\n')
		if e == nil {
			e = json.Unmarshal(line, &r)
		}
	}
	if e != nil {
		resetEngine()
		return r, errors.New("Модуль ИИ остановлен. Включите его повторно и проверьте свободную память.")
	}
	if r.Error != "" {
		return r, errors.New(r.Error)
	}
	return r, nil
}
func initModel() error {
	brain.Store(1)
	_, e := requestEngine(map[string]any{"op": "load"}, 2*time.Minute)
	if e != nil {
		brain.Store(-1)
		return e
	}
	brain.Store(2)
	return nil
}
func startBrain(ctx context.Context) {
	if ctx.Err() == nil {
		initModel()
	}
}

//go:embed examples.json
var examples []byte
var training = func() map[string]string {
	raw := map[string]string{}
	if err := json.Unmarshal(examples, &raw); err != nil {
		panic(err)
	}
	for k, t := range raw {
		raw[k] = strings.ReplaceAll(t, "|", ",")
	}
	return raw
}()

func matchQuestion(t string, extra map[string]string) string {
	if brain.Load() != 2 {
		return ""
	}
	return topic(t, training)
}
func convertVoice(dir string) error {
	p, e := filepath.Abs(dir)
	if e != nil {
		return e
	}
	_, e = requestEngine(map[string]any{"op": "clone", "dir": p}, 15*time.Minute)
	return e
}
func renderSpeech(v, t string) ([]byte, error) {
	r, e := requestEngine(map[string]any{"op": "say", "voice": v, "text": t}, time.Minute)
	if e != nil {
		return nil, e
	}
	return telephonePCM(r.Audio)
}
func liveReply(text string, s Step, f Flow, v string) *result {
	if brain.Load() != 2 || f.Part != "" || s.End != "" || (s.ID != "unknown" && s.ID != "retry") || len(strings.Fields(text)) < 2 {
		return nil
	}
	r, e := requestEngine(map[string]any{"op": "reply", "text": short(text, 250), "voice": v, "object": f.Object}, 18*time.Second)
	if e != nil || r.Text == "" {
		return nil
	}
	r.Audio, e = telephonePCM(r.Audio)
	if e != nil {
		return nil
	}
	return &r
}

type decoder struct {
	raw []byte
	err error
}

func newDecoder(_ map[string]string) (*decoder, error) { return openDecoder() }
func openDecoder() (*decoder, error) {
	if brain.Load() != 2 {
		return nil, errors.New("Сначала включите ИИ.")
	}
	return &decoder{}, nil
}
func (d *decoder) close() { d.raw = nil }
func (d *decoder) feed(pcm []int16) (string, error) {
	for _, x := range pcm {
		d.raw = binary.LittleEndian.AppendUint16(d.raw, uint16(x))
	}
	return "", nil
}
func (d *decoder) finish() string {
	if len(d.raw) < 640 {
		return ""
	}
	r, e := requestEngine(map[string]any{"op": "listen", "audio": d.raw}, 30*time.Second)
	d.raw = nil
	d.err = e
	return r.Text
}
