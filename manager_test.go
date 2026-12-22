package main

import (
	"github.com/xuri/excelize/v2"
	"os"
	"testing"
)

func TestRegionsAndDialogue(t *testing.T) {
	for query, want := range map[string]string{
		"сколько стоит бизнес в москве": "msk", "сколько стоит в Петербурге": "spb", "сколько стоит в юфо": "south", "Как быстро приедет группа": "patrol", "У меня есть кошка": "pets", "будет работать без электричества": "power"} {
		f, _ := next(Flow{Last: "hello"}, query, nil)
		if f.Part != want {
			t.Error(query, f)
		}
	}
	f := Flow{}
	for _, v := range [][2]string{{"", "hello"}, {"да", "object"}, {"офис", "offer"}, {"сколько стоит", "city"}, {"в Москве", "ask"}, {"да", "closing"}, {"до свидания", "thanks"}} {
		var st Step
		f, st = next(f, v[0], nil)
		if st.ID != v[1] {
			t.Fatal(v, st.ID)
		}
	}
	for _, v := range [][2]string{{"у нас уже есть охрана", "other"}, {"до свидания", "goodbye"}, {"не звоните мне", "block"}, {"сейчас занят", "later"}, {"я подумаю", "think"}, {"не надо", "decline"}} {
		_, st := next(Flow{Last: "offer"}, v[0], nil)
		if st.ID != v[1] {
			t.Fatal(v, st.ID)
		}
	}
}
func TestOrganizations(t *testing.T) {
	t.Chdir(t.TempDir())
	os.Mkdir("data", 0700)
	b, _ := readBook()
	x := excelize.NewFile()
	defer x.Close()
	for i, r := range [][]string{{"Телефон", "Компания", "Сценарий", "Город"}, {"8 900 000 00 01", "ООО «Мой магазин»", "Магазин", "Москва"}, {"+79000000001", "Ещё один", "", ""}, {"79000000002", "МОЙ-МАГАЗИН", "", ""}, {"79000000003", "", "Жильё", ""}, {"79000000004", "", "", ""}} {
		a, _ := excelize.CoordinatesToCellName(1, i+1)
		x.SetSheetRow("Sheet1", a, &r)
	}
	buf, _ := x.WriteToBuffer()
	st, e := b.importExcel(buf)
	if e != nil || st.Added != 3 || st.Duplicates != 2 || b.People[0].Script != "retail" || b.People[1].Script != "home" {
		t.Fatal(e, st, b.People)
	}
}
