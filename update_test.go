package main

import (
	"bytes"
	"github.com/xuri/excelize/v2"
	"golang.org/x/text/encoding/charmap"
	"os"
	"strings"
	"testing"
)

func TestImportFormats(t *testing.T) {
	for s, want := range map[string]string{
		"Тел.: +7 (999) 123.45.67 доб. 22": "79991234567", "8 999 123-45-67": "79991234567", "9991234567": "79991234567",
		"7.9991234567E+10": "79991234567", "0044 20 7946 0958": "+442079460958", "+1 (212) 555-0101": "+12125550101",
		"тел: 89991234567": "79991234567", "123": "", "+79991234567@example.org": "", "8 999 123 45 67;drop": ""} {
		if got := phone(s); got != want {
			t.Errorf("%s -> %s", s, got)
		}
	}
	if dialNumber("+442079460958", "8") != "+442079460958" || dialNumber("79991234567", "8") != "89991234567" {
		t.Fatal("dial prefix")
	}
	t.Chdir(t.TempDir())
	os.Mkdir("data", 0700)
	b, _ := readBook()
	f := excelize.NewFile()
	defer f.Close()
	f.SetCellStr("Sheet1", "A1", "Список")
	f.SetCellStr("Sheet1", "D3", "Телефон 1")
	f.SetCellStr("Sheet1", "E3", "Мобильный")
	f.SetCellStr("Sheet1", "D4", "89991234567; +44 20 7946 0958")
	f.SetCellStr("Sheet1", "E4", "79991234567")
	f.SetCellStr("Sheet1", "E5", "79991111111")
	f.SetRowVisible("Sheet1", 5, false)
	f.NewSheet("Клиенты")
	f.SetCellStr("Клиенты", "C3", "9990000000")
	buf, _ := f.WriteToBuffer()
	r, e := b.importExcel(buf)
	if e != nil || r.Added != 3 || r.Duplicates != 1 {
		t.Fatal(r, e)
	}
	csv, _ := charmap.Windows1251.NewEncoder().String("Клиент;Телефон\r\nАнна;+7(912)3456789")
	r, e = b.importContacts(strings.NewReader(csv), importOptions{ext: ".csv"})
	if e != nil || r.Added != 1 || b.People[3].Name != "Анна" {
		t.Fatal(r, e)
	}
}
func TestPrepared(t *testing.T) {
	t.Chdir(t.TempDir())
	os.Mkdir("data", 0700)
	b, _ := readBook()
	const answer = "Стоимость зависит от площади."
	e := b.saveReplies([]Reply{{[]string{"Сколько стоит монтаж?", "не звоните мне", "нет спасибо"}, answer}})
	if e != nil {
		t.Fatal(e)
	}
	b, _ = readBook()
	pcm := make([]byte, 8000)
	os.WriteFile(cacheName("dmitri", answer), pcm, 0600)
	r := b.rules()
	f := Flow{Last: "hello"}
	next, s, a := r.respond(f, "СКОЛЬКО стоит монтаж")
	if next.Last != f.Last || a == nil || s.Text != answer || !bytes.Equal(a.Audio, pcm) {
		t.Fatal(next, s)
	}
	for _, text := range []string{"не звоните мне", "нет спасибо"} {
		_, st, a := r.respond(f, text)
		if a != nil || st.End == "" {
			t.Fatal(st)
		}
	}
	for _, pair := range [][3]string{{"price", "монтаж дорогой", "price_promo"}, {"price", "абонентская плата", "price_roi"}, {"other", "всё устраивает", "finish"}, {"think", "надо согласовать", "think_kp"}} {
		_, s := r.next(Flow{Last: pair[0]}, pair[1])
		if s.ID != pair[2] {
			t.Error(pair, s.ID)
		}
	}
}
func TestDelivery(t *testing.T) {
	for _, voice := range []string{"roman", "vera", "natasha", "denis", "dmitri"} {
		b := Book{Voice: voice}
		raw, e := b.clip("hello")
		if e != nil {
			t.Fatal(e)
		}
		for _, pitch := range []int{-4, 0, 4} {
			p := Delivery{"custom", pitch, 100, 115, 90}
			out := p.apply(raw)
			if len(out) != len(raw)/2*100/90*2 {
				t.Fatal(voice, len(out))
			}
		}
	}
}
