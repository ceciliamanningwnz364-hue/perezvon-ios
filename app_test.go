package main

import (
	"bytes"
	"fmt"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/xuri/excelize/v2"
)

func TestDecision(t *testing.T) {
	for _, tc := range []struct{ word, id string }{
		{"Больше не звоните, да?", "block"}, {"Вы ошиблись номером", "block"}, {"Я не оставляла заявку", "block"},
		{"давайте, но у меня уже стоит сигнализация", "other"}, {"Сколько стоит?", "city"}, {"Нет времени", "later"},
		{"Не надо мне звонить!", "block"}, {"Не хочу", "decline"}, {"дороговато", "price"}, {"Нет, спасибо", "decline"},
		{"Нет", "decline"}, {"Подумаю", "think"}, {"у нас магазин", "offer"}, {"хочу поговорить с человеком", "lead"},
		{"Сейчас неудобно", "later"}, {"дом", "offer"}, {"Просто интересуюсь", "retry"}, {"больше не перезванивайте", "block"},
	} {
		_, s := next(Flow{Last: "hello"}, tc.word, nil)
		if s.ID != tc.id {
			t.Errorf("%q => %s, expected %s", tc.word, s.ID, tc.id)
		}
	}
	f := Flow{}
	for _, pair := range [][2]string{{"", "hello"}, {"да", "object"}, {"квартиру", "offer"}, {"дорого", "price"}, {"", "retry"}, {"да, давайте", "ask"}, {"да", "closing"}} {
		var st Step
		f, st = next(f, pair[0], nil)
		if st.ID != pair[1] {
			t.Fatal(pair, st)
		}
	}
	if f.Object != "Квартира" {
		t.Fatal("lost subject")
	}
	_, s := next(Flow{Last: "price", Repeated: true}, "", nil)
	if s.ID != "finish" {
		t.Fatal("silence loop")
	}
	_, s = next(Flow{Last: "price"}, "не звоните", map[string]string{"lead": "звоните"})
	if s.ID != "block" {
		t.Fatal("must prioritize an opt-out")
	}
}
func TestPhone(t *testing.T) {
	for s, want := range map[string]string{
		"+7 (900) 000–00–00": "79000000000", "8 (900) 000-00-00": "79000000000", "900 000 00 00": "79000000000",
		"74950000000": "74950000000", "112": "", "89000000000\r\nX": "", "89000000000@outside": "", "192.168.3.4": "",
	} {
		if n := phone(s); n != want {
			t.Errorf("%s => %s", s, n)
		}
	}
	c := Config{Login: "sip:tester@example.com", Password: "abc", Prefix: "7", Port: 5060, Timeout: 30}
	if c.validate() != nil || c.Server != "example.com" || c.Login != "tester" {
		t.Fatal("cannot read SIP URI")
	}
	c.Login = "bad\nlogin"
	if c.validate() == nil {
		t.Fatal("unsafe login")
	}
}
func TestBookAndGuard(t *testing.T) {
	t.Chdir(t.TempDir())
	os.Mkdir("data", 0700)
	book, e := readBook()
	if e != nil {
		t.Fatal(e)
	}
	book.Excluded["79000000999"] = true
	f := excelize.NewFile()
	defer f.Close()
	f.SetCellStr("Sheet1", "A1", "Имя")
	f.SetCellStr("Sheet1", "B1", "Телефон")
	for i := range 300 {
		f.SetCellStr("Sheet1", fmt.Sprintf("B%d", i+2), fmt.Sprintf("79000000%03d", i))
	}
	f.SetCellStr("Sheet1", "A2", "=SUM(1,2)")
	f.SetCellStr("Sheet1", "B302", "89000000001")
	f.SetCellStr("Sheet1", "B303", "79000000999")
	f.SetCellStr("Sheet1", "B304", "123")
	buf, _ := f.WriteToBuffer()
	stats, e := book.importExcel(buf)
	if e != nil || stats.Added != 300 || stats.Invalid != 1 || stats.Duplicates != 1 || stats.Blocked != 1 {
		t.Fatal(e, stats)
	}
	app := App{book: book, model: "Готово"}
	p := book.People[0].Phone
	c := command{Action: "call", Phone: p, Config: Config{Login: "line", Server: "127.0.0.1", Password: "sensitive", Port: 5060, Prefix: "7", Timeout: 30}, Basis: "Заявка"}
	if _, e = app.act(c); e == nil {
		t.Fatal("accepted unconfirmed call")
	}
	if _, e = app.act(command{Action: "block", Phone: p}); e != nil {
		t.Fatal(e)
	}
	c.Consent = true
	if _, e = app.act(c); e == nil || !strings.Contains(e.Error(), "стоп-лист") {
		t.Fatal("accepted blocked phone", e)
	}
	export, e := app.book.workbook(false)
	if e != nil {
		t.Fatal(e)
	}
	f2, e := excelize.OpenReader(bytes.NewReader(export))
	if e != nil {
		t.Fatal(e)
	}
	defer f2.Close()
	formula, _ := f2.GetCellFormula("Заявки", "B2")
	if formula != "" {
		t.Fatal("data should be literal, never a formula")
	}
	if _, e = app.act(command{Action: "clear"}); e != nil {
		t.Fatal(e)
	}
	restored, _ := readBook()
	if len(restored.People) != 0 || !restored.Excluded[p] {
		t.Fatal("lost exclusion")
	}
	raw, _ := os.ReadFile("data/book.json")
	if bytes.Contains(raw, []byte(c.Config.Password)) {
		t.Fatal("password on disk")
	}
}
func TestLocalOnly(t *testing.T) {
	a := App{}
	h := a.handler("127.0.0.1:39785", "key")
	for _, test := range []struct {
		origin, host, key string
		status            int
	}{
		{"", "127.0.0.1:39785", "", 403}, {"", "127.0.0.1:39785", "key", 200},
		{"https://example.com", "127.0.0.1:39785", "key", 403}, {"", "example.com", "key", 403},
	} {
		req := httptest.NewRequest("GET", "http://"+test.host+"/state", nil)
		req.Header.Set("X-Local-Key", test.key)
		req.Header.Set("Origin", test.origin)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, req)
		if w.Code != test.status {
			t.Error(test, w.Code)
		}
	}
}

func TestFactoryVoices(t *testing.T) {
	t.Chdir(t.TempDir())
	b, err := readBook()
	if err != nil || b.speaker() != "dmitri" {
		t.Fatal(err)
	}
	seen := make(map[string]bool)
	for name := range speakers {
		if name == "clone" {
			continue
		}
		b.Voice = name
		if len(b.lengths()) != len(scenario) {
			t.Fatalf("%s: incomplete factory audio", name)
		}
		for _, s := range b.script() {
			raw, e := b.clip(s.ID)
			if e != nil || len(raw) < 16000 || len(raw)%2 != 0 || seen[string(raw)] {
				t.Fatal(name, s.ID, e)
			}
			seen[string(raw)] = true
			var count int
			for i := 1; i < len(raw); i += 2 {
				if int8(raw[i]) > 2 || int8(raw[i]) < -2 {
					count++
				}
			}
			if count < len(raw)/50 {
				t.Fatal("quiet audio", name, s.ID)
			}
		}
	}
	if len(seen) != (len(speakers)-1)*len(scenario) {
		t.Fatal("expected different prompts for all steps and voices")
	}
	if _, e := b.clip("../x"); e == nil {
		t.Fatal("unsafe name")
	}
}
func TestBranchesAndReports(t *testing.T) {
	t.Chdir(t.TempDir())
	os.Mkdir("data", 0700)
	b, e := readBook()
	if e != nil {
		t.Fatal(e)
	}
	if e = b.route("hello", "yes", "offer"); e != nil {
		t.Fatal(e)
	}
	if b.route("hello", "yes", "lead") == nil || b.route("decline", "yes", "offer") == nil || b.route("hello", "decline", "price") == nil {
		t.Fatal("invalid transition accepted")
	}
	b, e = readBook()
	if e != nil {
		t.Fatal(e)
	}
	for text, want := range map[string]string{"да": "offer", "нет": "decline", "не звоните": "block", "дорого": "price", "мне неудобно": "later"} {
		_, got := b.rules().next(Flow{Last: "hello"}, text)
		if got.ID != want {
			t.Fatal(want, got)
		}
	}
	p := Person{Phone: "79000000000", Status: "Нужен звонок", Name: "Тест"}
	b.People = []Person{p}
	b.Journal = []Entry{{Person: p, Duration: 20, Path: []string{"Приветствие", "Вопрос о цене", "Звонок специалиста"}, Voice: "Наташа"}}
	a := App{book: b}
	if _, e = a.act(command{Action: "manage", Phone: p.Phone, Text: "=1+1", Handled: true}); e != nil {
		t.Fatal(e)
	}
	raw, e := a.book.workbook(false)
	if e != nil {
		t.Fatal(e)
	}
	f, e := excelize.OpenReader(bytes.NewReader(raw))
	if e != nil {
		t.Fatal(e)
	}
	defer f.Close()
	if len(f.GetSheetList()) != 4 {
		t.Fatal(f.GetSheetList())
	}
	v, _ := f.GetCellValue("Заинтересованные", "F2")
	if v != "Обработана" {
		t.Fatal(v)
	}
	v, _ = f.GetCellFormula("Заинтересованные", "G2")
	if v != "" {
		t.Fatal(v)
	}
	v, _ = f.GetCellValue("История", "J2")
	if !strings.Contains(v, "Вопрос о цене") {
		t.Fatal(v)
	}
	a.act(command{Action: "block", Phone: p.Phone})
	raw, e = a.book.leadFile()
	if e != nil {
		t.Fatal(e)
	}
	g, e := excelize.OpenReader(bytes.NewReader(raw))
	if e != nil {
		t.Fatal(e)
	}
	defer g.Close()
	v, _ = g.GetCellValue("Заинтересованные", "A2")
	if v != "" {
		t.Fatal("excluded number in leads", v)
	}
}
