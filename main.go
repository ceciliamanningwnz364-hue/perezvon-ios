package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"embed"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"path/filepath"

	"strconv"
	"strings"
	"sync"
	"time"
)

//go:embed ui/*
var ui embed.FS

type Activity struct {
	Active                      bool
	Kind, Number, Phase, Result string
	Trace                       []string
	Seconds                     int
	Started                     time.Time
}
type App struct {
	warm  *link
	until time.Time
	sync.Mutex
	book Book

	model    string
	activity Activity
	cancel   context.CancelFunc
	exit     chan struct{}
}
type command struct {
	Delivery                                      Delivery
	Replies                                       []Reply
	Settings                                      Settings
	Action, Phone, Basis, ID, Words, Text, Target string
	Handled, IntroOnly                            bool
	Consent                                       bool
	Config                                        Config
	Flow                                          Flow
}

func pathAudio(id string) string { return "data/" + id + ".pcm" }
func main()                      { desktop() }

var root string
var ready = make(chan string, 1)

// Caller has exclusive access to App or holds its lock.
func (a *App) loadModel() {
	if a.model == "Загрузка" || (a.model == "Готово" && brain.Load() == 2) {
		return
	}
	a.model = "Загрузка"
	go func() {
		e := initModel()
		a.Lock()
		defer a.Unlock()
		a.model = "Готово"
		if e != nil {
			a.model = e.Error()
		}
	}()
}

func (a *App) checkModel() error {
	if a.model == "Готово" {
		return nil
	}
	if a.model == "Загрузка" {
		return errors.New("Дождитесь загрузки распознавания речи.")
	}
	return errors.New("Распознавание речи недоступно. Откройте раздел «Телефония» и нажмите «Повторить загрузку».")
}

func run() error {
	if err := os.MkdirAll("data", 0700); err != nil {
		return err
	}
	slog.SetDefault(slog.New(slog.NewTextHandler(io.Discard, nil)))
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return errors.New("Нет доступа к локальному порту.")
	}
	defer ln.Close()
	book, err := readBook()
	if err != nil {
		return err
	}
	app := &App{book: book, exit: make(chan struct{}, 1)}
	app.model = "Режим сценария. Для распознавания речи и свободных ответов включите ИИ."
	key := make([]byte, 24)
	rand.Read(key)
	token := hex.EncodeToString(key)
	addr := ln.Addr().String()
	link := "http://" + addr + "/#" + token
	server := http.Server{Handler: app.handler(addr, token), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 45 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 8192}
	go func() { <-app.exit; server.Shutdown(context.Background()) }()
	ready <- link
	if err = server.Serve(ln); err != http.ErrServerClosed {
		return err
	}
	return nil
}

func (a *App) handler(addr, token string) http.Handler {
	files, _ := ui.ReadDir("ui")
	assets := map[string]bool{}
	for _, f := range files {
		assets["/"+f.Name()] = true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; media-src 'self' blob:; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
		w.Header().Set("Referrer-Policy", "no-referrer")
		if r.Host != addr || r.Header.Get("Origin") != "" && r.Header.Get("Origin") != "http://"+addr {
			http.Error(w, "Forbidden", 403)
			return
		}
		p := r.URL.Path
		if p == "/" {
			p = "/index.html"
		}
		if assets[p] && r.Method == "GET" {
			b, _ := ui.ReadFile("ui" + p)
			mime := map[string]string{".ttf": "font/ttf", ".js": "application/javascript", ".html": "text/html; charset=utf-8", ".css": "text/css", ".svg": "image/svg+xml"}[filepath.Ext(p)]
			w.Header().Set("Content-Type", mime)
			w.Write(b)
			return
		}
		if subtle.ConstantTimeCompare([]byte(r.Header.Get("X-Local-Key")), []byte(token)) != 1 {
			http.Error(w, "Откройте ссылку из окна программы.", 403)
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, fileLimit)
		a.Lock()
		defer a.Unlock()
		value, e := a.api(w, r)
		if e != nil {
			http.Error(w, e.Error(), 400)
			return
		}
		if value != nil {
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(value)
		}
	})
}
func (a *App) api(w http.ResponseWriter, r *http.Request) (any, error) {
	id := r.URL.Query().Get("id")
	active := a.activity.Active
	switch r.Method + " " + r.URL.Path {
	case "GET /state":
		if a.model == "Готово" && brain.Load() < 0 {
			a.model = "Модуль ИИ остановлен."
		}
		return map[string]any{"Delivery": a.book.delivery(), "Replies": a.book.Replies, "Brain": brain.Load(), "Cloned": a.book.cloneFolder() != "", "Settings": a.book.settings(), "Steps": a.book.script(), "Defaults": scenario, "Voice": a.book.speaker(), "Own": a.book.Own, "Branches": a.book.rules().branches(), "People": a.book.People, "Journal": a.book.Journal, "Extra": a.book.Extra, "Blocked": len(a.book.Excluded), "Sizes": a.book.lengths(), "Model": a.model, "Activity": a.status()}, nil
	case "GET /activity":
		return a.status(), nil
	case "GET /template", "GET /report", "GET /leads":
		var b []byte
		var e error
		if r.URL.Path == "/leads" {
			b, e = a.book.leadFile()
		} else {
			b, e = a.book.workbook(r.URL.Path == "/template")
		}
		if e != nil {
			return nil, errors.New("Не удалось создать файл Excel.")
		}
		w.Header().Set("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
		w.Write(b)
		return nil, nil
	case "GET /audio", "POST /preview":
		delivery := a.book.delivery()
		if r.Method == "POST" {
			if json.NewDecoder(r.Body).Decode(&delivery) != nil || !delivery.valid() {
				return nil, errors.New("Проверьте настройки голоса.")
			}
		}
		if step(id).ID != "" {
			data, e := a.book.clip(id)
			if e == nil {
				w.Header().Set("Content-Type", "application/octet-stream")
				w.Write(delivery.apply(data))
				return nil, nil
			}
		}
		return nil, errors.New("Запись не найдена.")
	case "POST /say":
		if active {
			return nil, busy
		}
		var text string
		if json.NewDecoder(r.Body).Decode(&text) != nil || len([]rune(text)) > 400 || norm(text) == "" {
			return nil, errors.New("Введите ответ до 400 знаков.")
		}
		pcm, e := approvedAudio(a.book.speaker(), text)
		if e != nil {
			return nil, e
		}
		w.Header().Set("Content-Type", "application/octet-stream")
		w.Write(a.book.delivery().apply(pcm))
		return nil, nil
	case "POST /clone":
		if active {
			return nil, busy
		}
		if r.URL.Query().Get("own") != "yes" {
			return nil, errors.New("Подтвердите права на запись.")
		}
		raw, e := io.ReadAll(r.Body)
		if e != nil {
			return nil, e
		}
		return true, a.book.cloneVoice(raw)
	case "POST /excel":
		if active {
			return nil, busy
		}
		q := r.URL.Query()
		col, _ := strconv.Atoi(q.Get("col"))
		return a.book.importContacts(r.Body, importOptions{strings.ToLower(q.Get("ext")), col, q.Get("repeat") == "1"})
	case "POST /audio", "POST /listen", "POST /analyze":
		if active {
			return nil, busy
		}
		raw, e := io.ReadAll(r.Body)
		if e != nil || len(raw) < 4000 || len(raw) > 30*16000 || len(raw)%2 != 0 {
			return nil, errors.New("Длина записи от 0,25 до 30 секунд.")
		}
		pcm := make([]int16, len(raw)/2)
		audible := 0
		for i := range pcm {
			x := int16(binary.LittleEndian.Uint16(raw[i*2:]))
			pcm[i] = x
			if x > 250 || x < -250 {
				audible++
			}
		}
		if audible < 100 {
			return nil, errors.New("Слышна только тишина. Проверьте микрофон.")
		}
		if r.URL.Path == "/listen" || r.URL.Path == "/analyze" {
			if e := a.checkModel(); e != nil {
				return nil, e
			}
			d, e := openDecoder()
			if e != nil {
				return nil, e
			}
			defer d.close()
			var words []string
			for len(pcm) > 0 {
				n := min(len(pcm), 800)
				s, e := d.feed(pcm[:n])
				if e != nil {
					return nil, e
				}
				if s != "" {
					words = append(words, s)
				}
				pcm = pcm[n:]
			}
			if s := d.finish(); s != "" {
				words = append(words, s)
			}
			if d.err != nil {
				return nil, d.err
			}
			txt := strings.Join(words, " ")
			_, st := a.book.rules().next(Flow{Last: "hello"}, txt)
			return map[string]string{"Text": txt, "Topic": st.Title}, nil
		}
		if step(id).ID == "" || saveFile(pathAudio(id), raw) != nil {
			return nil, errors.New("Не удалось сохранить реплику.")
		}
		a.book.Own[id] = true
		return true, a.book.save()
	case "POST /action":
		var cmd command
		if json.NewDecoder(io.LimitReader(r.Body, 2<<20)).Decode(&cmd) != nil {
			return nil, errors.New("Некорректная команда.")
		}
		return a.act(cmd)
	}
	return nil, errors.New("Неизвестный запрос.")
}

var busy = errors.New("Сначала завершите текущую операцию.")

func (a *App) status() Activity {
	s := a.activity
	if s.Active {
		s.Seconds = int(time.Since(s.Started).Seconds())
	}
	return s
}
func (a *App) act(c command) (any, error) {
	if c.Action == "stop" {
		if a.cancel != nil && a.activity.Active {
			a.activity.Phase = "Завершение"
			a.cancel()
		}
		return true, nil
	}
	if a.activity.Active {
		return nil, busy
	}
	n := phone(c.Phone)
	person := a.book.find(n)
	switch c.Action {
	case "getAccount":
		return savedAccount(), nil
	case "saveAccount":
		if e := c.Config.validate(); e != nil {
			return nil, e
		}
		return true, storeAccount(c.Config)
	case "forgetAccount":
		if e := os.Remove(accountPath); e != nil && !os.IsNotExist(e) {
			return nil, e
		}
		return true, nil
	case "tryReply":
		r := a.book.rules()
		_, step := r.next(Flow{Last: "hello"}, c.Text)
		if step.End != "" || step.ID == "later" || step.ID == "closing" {
			return "Сценарий · " + step.Title, nil
		}
		return r.match(c.Text), nil
	case "replies":
		return true, a.book.saveReplies(c.Replies)
	case "delivery":
		if !c.Delivery.valid() {
			return nil, errors.New("Недопустимые параметры голоса.")
		}
		old, settings := a.book.Delivery, a.book.Settings
		a.book.Delivery = c.Delivery
		a.book.Settings = a.book.settings()
		a.book.Settings.Speed = c.Delivery.Speed
		if e := a.book.save(); e != nil {
			a.book.Delivery = old
			a.book.Settings = settings
			return nil, e
		}
		return true, nil
	case "settings":
		x := c.Settings
		if x.Speed < 85 || x.Speed > 120 || x.Delay < 150 || x.Delay > 3000 || x.Next < 0 || x.Next > 300 || x.Limit < 1 || x.Limit > 50000 || x.Style < 0 || x.Style > 2 {
			return nil, errors.New("Проверьте значения настроек.")
		}
		old := a.book.Settings
		a.book.Settings = x
		if err := a.book.save(); err != nil {
			a.book.Settings = old
			return nil, err
		}
		return true, nil
	case "retryModel":
		a.loadModel()
		return true, nil
	case "exit":
		if a.warm != nil {
			a.warm.close()
			a.warm = nil
		}
		time.AfterFunc(300*time.Millisecond, func() {
			select {
			case a.exit <- struct{}{}:
			default:
			}
		})
		return true, nil
	case "deleteClone":
		dir := a.book.cloneFolder()
		if dir != "" {
			old := a.book.Clone
			v := a.book.Voice
			a.book.Clone = ""
			if v == "clone" {
				a.book.Voice = "dmitri"
			}
			if e := a.book.save(); e != nil {
				a.book.Clone = old
				a.book.Voice = v
				return nil, e
			}
			removeClips(dir)
		}
		return true, nil
	case "voice":
		if c.ID == "clone" && a.book.cloneFolder() == "" {
			return nil, errors.New("Сначала создайте голос.")
		}
		if speakers[c.ID] == "" {
			return nil, errors.New("Выберите голос из списка.")
		}
		if c.ID != "clone" {
			for _, text := range a.book.Texts {
				if text != "" {
					if _, e := approvedAudio(c.ID, text); e != nil {
						return nil, e
					}
				}
			}
		}
		old := a.book.Voice
		a.book.Voice = c.ID
		if e := a.book.save(); e != nil {
			a.book.Voice = old
			return nil, e
		}
		return true, nil
	case "text":
		return true, a.book.changeText(c.ID, c.Text)
	case "route":
		return true, a.book.route(c.ID, c.Words, c.Target)
	case "manage":
		if person == nil || person.Status != "Нужен звонок" || a.book.Excluded[n] {
			return nil, errors.New("Клиент не найден в списке заинтересованных.")
		}
		original := *person
		person.Handled = c.Handled
		person.Memo = short(c.Text, 320)
		if e := a.book.save(); e != nil {
			*person = original
			return nil, e
		}
		return true, nil
	case "rules":
		if s := step(c.ID); s.Hints == "" || len([]rune(c.Words)) > 240 {
			return nil, errors.New("Проверьте фразы (до 240 символов).")
		}
		a.book.Extra[c.ID] = strings.TrimSpace(c.Words)
		return true, a.book.save()
	case "simulate":
		rules := a.book.rules()
		rules.Script = scriptID(c.ID)
		f, s, live := rules.respond(c.Flow, c.Text)
		if live != nil {
			return map[string]any{"Flow": f, "Step": s, "Live": live}, nil
		}
		for _, v := range a.book.script() {
			if v.ID == s.ID {
				s = v
			}
		}
		if f.Part != "" {
			for _, v := range a.book.script() {
				if v.ID == f.Part {
					s.Text = v.Text + " " + s.Text
				}
			}
		}
		return map[string]any{"Flow": f, "Step": s, "Live": live}, nil
	case "clear":
		prior, history := a.book.People, a.book.Journal
		a.book.People = []Person{}
		a.book.Journal = []Entry{}
		if e := a.book.save(); e != nil {
			a.book.People = prior
			a.book.Journal = history
			return nil, e
		}
		a.activity = Activity{}
		return true, nil
	case "block":
		if person == nil {
			return nil, errors.New("Заявка не найдена.")
		}
		a.book.Excluded[n] = true
		person.Status = "Не звонить"
		return true, a.book.save()
	case "check", "test", "call":
		if e := c.Config.validate(); e != nil {
			return nil, e
		}
		if c.Action != "check" {
			if n == "" || !c.Consent || a.book.Excluded[n] {
				return nil, errors.New("Недопустимый номер, нет подтверждения или номер в стоп-листе.")
			}
			if c.Action != "test" || !c.IntroOnly {
				if e := a.checkModel(); e != nil {
					return nil, e
				}
			}
			if c.Action == "call" {
				if person == nil || person.Status == "Отказ" || person.Status == "Нужен звонок" || person.Status == "Не звонить" || len([]rune(strings.TrimSpace(c.Basis))) < 4 {
					return nil, errors.New("Выберите доступную заявку и укажите источник согласия.")
				}
			} else if person != nil {
				return nil, errors.New("Для теста используйте свой номер вне базы заявок.")
			}
		}
		clips := map[string][]byte{}
		if c.Action == "test" && c.IntroOnly {
			// Dedicated line test has no ASR or external file dependencies.
			clip, e := a.book.clip("line")
			if e != nil {
				return nil, errors.New("Нет звука для проверки линии.")
			}
			clips["hello"] = a.book.delivery().apply(clip)
		} else if c.Action != "check" {
			for _, s := range scenario {
				if s.ID == "line" {
					continue
				}
				b, e := a.book.clip(s.ID)
				if e != nil || len(b) < 4000 || len(b) > 480000 || len(b)%2 != 0 {

					return nil, fmt.Errorf("Откройте «%s» и восстановите исходную озвучку.", s.Title)
				}
				clips[s.ID] = a.book.delivery().apply(b)
			}
		}
		if c.Action == "call" {
			prev := *person
			person.Script = scriptID(c.ID)
			person.City = short(c.Text, 80)
			person.Basis = short(c.Basis, 250)
			person.Status = "Вызов"
			person.Date = timestamp()
			person.Detail = ""
			person.Object = ""
			if e := a.book.save(); e != nil {
				*person = prev
				return nil, e
			}
		}
		if len(clips) > 1 {
			clips["hello"] = clips[scriptID(c.ID)]
		}
		ctx, cancel := context.WithCancel(context.Background())
		a.cancel = cancel
		a.activity = Activity{Active: true, Kind: c.Action, Number: n, Started: time.Now(), Phase: "Регистрация SIP", Trace: []string{}}
		go a.worker(ctx, c, n, clips)
		return true, nil
	}
	return nil, errors.New("Неизвестная команда.")
}
func (a *App) worker(ctx context.Context, c command, n string, clips map[string][]byte) {
	var result outcome
	var path []string
	log := func(phase, line string) {
		a.Lock()
		defer a.Unlock()
		a.activity.Phase = phase
		if phase == "Говорит бот" {
			path = append(path, line)
		}
		if line != "" {
			t := int(time.Since(a.activity.Started).Seconds())
			a.activity.Trace = append(a.activity.Trace, fmt.Sprintf("%02d:%02d  %s · %s", t/60, t%60, phase, line))
		}
		// An opt-out takes effect before the farewell, even if the remote end hangs up.
		if c.Action == "call" && phase == "Говорит бот" && line == step("block").Title {
			a.book.Excluded[n] = true
			a.book.find(n).Status = "Не звонить"
			if e := a.book.save(); e != nil {
				a.activity.Trace = append(a.activity.Trace, e.Error())
			}
		}
	}
	a.Lock()
	l := a.warm
	a.warm = nil
	valid := l != nil && time.Now().Before(a.until) && l.cfg == c.Config
	a.Unlock()
	var e error
	if !valid {
		if l != nil {
			l.close()
		}
		l, e = connect(ctx, c.Config)
	} else {
		log("Быстрый старт", "Используется действующая регистрация SIP")
	}
	if e != nil {
		result = outcome{Status: "Ошибка", Detail: e.Error()}
	} else {
		if !valid {
			log("Регистрация", "REGISTER · SIP 200 · линия принята")
		}
		if c.Action == "check" {
			log("Проверка", "Номер не набирался. Для пробного звонка укажите свой телефон в разделе «Телефония».")
			result.Status = "Регистрация успешна"
		} else if ctx.Err() == nil {
			rules := a.book.rules()
			rules.City = c.Text
			rules.Script = scriptID(c.ID)
			result = l.call(ctx, n, clips, rules, log)
		}
		log("Завершение", "")
		if ctx.Err() == nil && !valid && time.Since(a.activity.Started) < 45*time.Second && (c.Action == "check" || result.Status == "Приветствие передано" || result.Status == "Нужен звонок" || result.Status == "Отказ" || result.Status == "Завершён клиентом") {
			a.Lock()
			a.warm = l
			a.until = time.Now().Add(45 * time.Second)
			a.Unlock()
			time.AfterFunc(45*time.Second, func() {
				a.Lock()
				if a.warm == l {
					a.warm = nil
					a.Unlock()
					l.close()
					return
				}
				a.Unlock()
			})
		} else {
			l.close()
		}
	}
	a.Lock()
	defer a.Unlock()
	if ctx.Err() != nil && result.Status != "Не звонить" && result.Status != "Нужен звонок" && result.Status != "Отказ" {
		result = outcome{Status: "Остановлен"}
	}
	a.cancel()
	a.cancel = nil
	s := a.status()
	s.Active = false
	s.Phase = "Завершено"
	s.Result = result.Status
	if result.Detail != "" {
		s.Result += " · " + result.Detail
	}
	if c.Action == "call" {
		p := a.book.find(n)
		p.Status = result.Status
		p.Object = result.Object
		p.Detail = result.Detail
		if a.book.Excluded[n] {
			p.Status = "Не звонить"
		}
		label := speakers[a.book.speaker()]
		for _, st := range scenario {
			if a.book.Own[st.ID] {
				label += " + запись"
				break
			}
		}
		a.book.Journal = append(a.book.Journal, Entry{Person: *p, Duration: s.Seconds, Path: path, Voice: label})
		if e := a.book.save(); e != nil {
			s.Result += " · " + e.Error()
		}
	}
	a.activity = s
}
