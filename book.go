package main

import (
	"encoding/json"
	"errors"
	"fmt"

	"os"
	"path/filepath"

	"sort"

	"strings"
	"time"

	"github.com/xuri/excelize/v2"
)

type Person struct {
	Company, Script, City                            string
	Phone, Name, Basis, Status, Date, Object, Detail string
	Handled                                          bool
	Memo                                             string
}
type Entry struct {
	Person
	Duration int
	Voice    string
	Path     []string
}
type Book struct {
	Delivery Delivery
	Replies  []Reply
	Clone    string
	Settings Settings
	Voice    string
	Own      map[string]bool
	Texts    map[string]string
	Routes   map[string]string
	People   []Person
	Journal  []Entry
	Excluded map[string]bool
	Extra    map[string]string
}

func timestamp() string { return time.Now().Format("02.01.2006 15:04:05") }
func readBook() (Book, error) {
	b := Book{Own: map[string]bool{}, Texts: map[string]string{}, Routes: map[string]string{}, People: []Person{}, Journal: []Entry{}, Excluded: map[string]bool{}, Extra: map[string]string{}}
	raw, err := os.ReadFile("data/book.json")
	if errors.Is(err, os.ErrNotExist) {
		return b, nil
	}
	if err != nil || json.Unmarshal(raw, &b) != nil || b.Excluded == nil || b.Extra == nil {
		return b, errors.New("Не удалось прочитать data/book.json. Проверьте файл перед запуском.")
	}
	if b.Own == nil {
		b.Own = map[string]bool{}
	}
	if b.Texts == nil {
		b.Texts = map[string]string{}
	}
	if b.Routes == nil {
		b.Routes = map[string]string{}
	}
	if b.Voice == "" {
		for _, s := range scenario {
			if _, e := os.Stat(pathAudio(s.ID)); e == nil {
				b.Own[s.ID] = true
			}
		}
	}
	b.Voice = b.speaker()
	for i := range b.People {
		if b.People[i].Status == "Вызов" {
			b.People[i].Status = "Прерван"
		}
	}
	return b, nil
}
func saveFile(name string, data []byte) error {
	tmp, e := os.CreateTemp(filepath.Dir(name), ".write-*")
	if e != nil {
		return e
	}
	defer os.Remove(tmp.Name())
	_, e = tmp.Write(data)
	if e == nil {
		e = tmp.Sync()
	}
	ce := tmp.Close()
	if e != nil {
		return e
	}
	if ce != nil {
		return ce
	}
	return os.Rename(tmp.Name(), name)
}
func (b *Book) save() error {
	data, e := json.Marshal(b)
	if e != nil || saveFile("data/book.json", data) != nil {
		return errors.New("Не удалось сохранить список. Проверьте права на папку data и свободное место.")
	}
	return nil
}
func (b *Book) find(p string) *Person {
	for i := range b.People {
		if b.People[i].Phone == p {
			return &b.People[i]
		}
	}
	return nil
}

func short(s string, n int) string {
	r := []rune(strings.Join(strings.Fields(s), " "))
	return string(r[:min(len(r), n)])
}

type ImportResult struct {
	Added, Duplicates, Blocked, Invalid int
	Lines                               []int
	Errors                              []string
}

func (b *Book) workbook(template bool) ([]byte, error) {
	f := excelize.NewFile()
	defer f.Close()
	f.SetSheetName("Sheet1", "Заявки")
	head, _ := f.NewStyle(&excelize.Style{Font: &excelize.Font{Color: "FFFFFF", Bold: true}, Fill: excelize.Fill{Type: "pattern", Color: []string{"123037"}, Pattern: 1}, Alignment: &excelize.Alignment{Vertical: "center"}})
	txt, _ := f.NewStyle(&excelize.Style{NumFmt: 49})
	for i, s := range []string{"Заявки", "История"} {
		if i == 1 {
			if template {
				break
			}
			f.NewSheet(s)
		}
		headers := []string{"Телефон", "Имя", "Основание", "Статус", "Дата", "Объект", "Примечание", "Время вызова, с", "Голос", "Ход разговора"}
		if template {
			headers = append(headers[:3], "Компания", "Город", "Сценарий")
		} else if i == 0 {
			headers = headers[:7]
		}
		for j, h := range headers {
			col, _ := excelize.ColumnNumberToName(j + 1)
			f.SetColWidth(s, col, col, []float64{19, 23, 42, 26, 23, 18, 44, 22, 24, 90}[j])
			f.SetCellStr(s, col+"1", h)
			f.SetCellStyle(s, col+"1", col+"1", head)
		}
		f.SetRowHeight(s, 1, 25)
		f.SetPanes(s, &excelize.Panes{Freeze: true, YSplit: 1, TopLeftCell: "A2", ActivePane: "bottomLeft"})
		if template {
			f.SetCellStyle(s, "A2", "A301", txt)
			break
		}
		write := func(k int, p Person, sec int) {
			for col, v := range []string{p.Phone, p.Name, p.Basis, p.Status, p.Date, p.Object, p.Detail} {
				addr, _ := excelize.CoordinatesToCellName(col+1, k+2)
				f.SetCellStr(s, addr, v)
			}
			if i == 1 {
				f.SetCellInt(s, fmt.Sprintf("H%d", k+2), int64(sec))
			}
		}
		if i == 0 {
			for k, p := range b.People {
				write(k, p, 0)
			}
		} else {
			for k, p := range b.Journal {
				write(k, p.Person, p.Duration)
				f.SetCellStr(s, fmt.Sprintf("I%d", k+2), p.Voice)
				f.SetCellStr(s, fmt.Sprintf("J%d", k+2), strings.Join(p.Path, " → "))
			}
		}
	}
	if !template {
		b.writeLeads(f, head)
		b.writeSummary(f, head)
	}
	buf, e := f.WriteToBuffer()
	if e != nil {
		return nil, e
	}
	return buf.Bytes(), nil
}

func (b *Book) leadFile() ([]byte, error) {
	f := excelize.NewFile()
	defer f.Close()
	head, _ := f.NewStyle(&excelize.Style{Font: &excelize.Font{Color: "FFFFFF", Bold: true}, Fill: excelize.Fill{Type: "pattern", Color: []string{"123037"}, Pattern: 1}})
	b.writeLeads(f, head)
	f.DeleteSheet("Sheet1")
	f.SetActiveSheet(0)
	buf, e := f.WriteToBuffer()
	if e != nil {
		return nil, e
	}
	return buf.Bytes(), nil
}
func (b *Book) writeLeads(f *excelize.File, head int) {
	const s = "Заинтересованные"
	f.NewSheet(s)
	headings := []string{"Телефон", "Имя", "Дата", "Объект", "Просьба клиента", "В работе", "Комментарий", "Основание"}
	for i, title := range headings {
		col, _ := excelize.ColumnNumberToName(i + 1)
		f.SetColWidth(s, col, col, []float64{19, 23, 24, 20, 34, 19, 56, 46}[i])
		f.SetCellStr(s, col+"1", title)
		f.SetCellStyle(s, col+"1", col+"1", head)
	}
	f.SetRowHeight(s, 1, 25)
	f.SetPanes(s, &excelize.Panes{Freeze: true, YSplit: 1, TopLeftCell: "A2", ActivePane: "bottomLeft"})
	row := 1
	for _, p := range b.People {
		if p.Status != "Нужен звонок" || b.Excluded[p.Phone] {
			continue
		}
		row++
		state := "Новая"
		if p.Handled {
			state = "Обработана"
		}
		note := p.Detail
		if p.Company != "" || p.City != "" {
			note = strings.TrimSpace(p.Company + " " + p.City + " " + note)
		}
		if note == "" {
			note = "Звонок специалиста"
		}
		for i, x := range []string{p.Phone, p.Name, p.Date, p.Object, note, state, p.Memo, p.Basis} {
			addr, _ := excelize.CoordinatesToCellName(i+1, row)
			f.SetCellStr(s, addr, x)
		}
	}
	if row > 1 {
		f.AutoFilter(s, fmt.Sprintf("A1:H%d", row), nil)
	}
}
func (b *Book) writeSummary(f *excelize.File, head int) {
	const s = "Сводка"
	f.NewSheet(s)
	f.SetColWidth(s, "A", "A", 44)
	f.SetColWidth(s, "B", "B", 19)
	row := 0
	add := func(k string, n int) {
		row++
		a := fmt.Sprintf("A%d", row)
		z := fmt.Sprintf("B%d", row)
		f.SetCellStr(s, a, k)
		if n < 0 {
			f.SetCellStyle(s, a, z, head)
			f.SetRowHeight(s, row, 24)
		} else {
			f.SetCellInt(s, z, int64(n))
		}
	}
	pending, handled, duration := 0, 0, 0
	for _, p := range b.People {
		if p.Status == "Нужен звонок" && !b.Excluded[p.Phone] {
			if p.Handled {
				handled++
			} else {
				pending++
			}
		}
	}
	counts := map[string]int{}
	reasons := map[string]int{}
	for _, e := range b.Journal {
		counts[e.Status]++
		duration += e.Duration
		seen := map[string]bool{}
		for _, title := range e.Path {
			if !seen[title] {
				reasons[title]++
				seen[title] = true
			}
		}
	}
	add("Заявки и вызовы", -1)
	add("Заявок в списке", len(b.People))
	add("Всего вызовов", len(b.Journal))
	add("Общее время вызовов, сек.", duration)
	add("Заинтересованы, ждут звонка", pending)
	add("Обработано специалистом", handled)
	add("Результаты вызовов", -1)
	var keys []string
	for k := range counts {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		add(k, counts[k])
	}
	add("В скольких вызовах прозвучала реплика", -1)
	for _, s := range scenario {
		add(s.Title, reasons[s.Title])
	}
}
