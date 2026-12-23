package main

import (
	"bytes"
	"context"
	"encoding/csv"
	"encoding/json"
	"errors"
	"github.com/xuri/excelize/v2"
	"golang.org/x/text/encoding/charmap"
	u16 "golang.org/x/text/encoding/unicode"
	"io"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const fileLimit = 32 << 20

var numberLabel = regexp.MustCompile(`(?i)^['’=\s]*(?:(?:тел(?:ефон)?|моб(?:ильный)?|phone|tel|whatsapp)\.?\s*[:=]?\s*)?`)
var extension = regexp.MustCompile(`(?i)\s*(?:доб(?:авочный)?\.?|ext\.?|x|#)\s*[:.]?\s*[0-9]+\s*$`)
var decimal = regexp.MustCompile(`^[0-9]+(?:[.,][0-9]+)?(?:[Ee][+]?[0-9]{1,2})?$`)
var containsDigit = regexp.MustCompile(`[0-9]{3}`)
var separators = regexp.MustCompile(`[;|/\r\n,]+`)

func phone(raw string) string {
	raw = extension.ReplaceAllString(numberLabel.ReplaceAllString(strings.TrimSpace(raw), ""), "")
	if decimal.MatchString(raw) && strings.ContainsAny(raw, "eE.,") {
		x, e := strconv.ParseFloat(strings.ReplaceAll(raw, ",", "."), 64)
		if e != nil || x > 999999999999999 || x != float64(int64(x)) {
			return ""
		}
		raw = strconv.FormatInt(int64(x), 10)
	}
	p := strings.Map(func(c rune) rune {
		if unicode.IsSpace(c) || strings.ContainsRune("()-.–—‑−\u200b\u200e", c) {
			return -1
		}
		if c >= '０' && c <= '９' {
			return c - '０' + '0'
		}
		if c == '＋' {
			return '+'
		}
		return c
	}, raw)
	intl := strings.HasPrefix(p, "+") || strings.HasPrefix(p, "00")
	if strings.HasPrefix(p, "+") {
		p = p[1:]
	} else if strings.HasPrefix(p, "00") {
		p = p[2:]
	}
	for _, c := range p {
		if c < '0' || c > '9' {
			return ""
		}
	}
	if len(p) < 8 || len(p) > 15 || p[0] == '0' {
		return ""
	}
	if !intl && len(p) == 10 && strings.Contains("3489", p[:1]) {
		return "7" + p
	}
	if len(p) == 11 && (p[0] == '7' || !intl && p[0] == '8') {
		return "7" + p[1:]
	}
	if p[0] == '7' || (!intl && len(p) < 11) {
		return ""
	}
	return "+" + p
}
func dialNumber(n, prefix string) string {
	if strings.HasPrefix(n, "+") {
		return n
	}
	if len(n) != 11 || n[0] != '7' {
		return ""
	}
	return prefix + n[1:]
}

type importRow struct {
	sheet string
	line  int
	cells []string
}

func readRows(input io.Reader, ext string, emit func(importRow) error) error {
	data, e := io.ReadAll(io.LimitReader(input, fileLimit+1))
	if e != nil || len(data) > fileLimit {
		return errors.New("Файл больше 32 МБ или недоступен.")
	}
	switch ext {
	case ".csv", ".tsv", ".txt":
		if bytes.HasPrefix(data, []byte{255, 254}) || bytes.HasPrefix(data, []byte{254, 255}) {
			data, e = u16.UTF16(u16.LittleEndian, u16.ExpectBOM).NewDecoder().Bytes(data)
		} else if !utf8.Valid(data) {
			data, e = charmap.Windows1251.NewDecoder().Bytes(data)
		}
		if e != nil {
			return errors.New("Не удалось определить кодировку.")
		}
		data = bytes.TrimPrefix(data, []byte{239, 187, 191})
		c := csv.NewReader(bytes.NewReader(data))
		c.FieldsPerRecord = -1
		c.LazyQuotes = true
		sample := strings.Join(strings.SplitN(string(data), "\n", 12)[:min(10, bytes.Count(data, []byte("\n"))+1)], "\n")
		if strings.Contains(sample, "\t") {
			c.Comma = '\t'
		} else if strings.Contains(sample, ";") {
			c.Comma = ';'
		}
		for {
			row, e := c.Read()
			if e == io.EOF {
				return nil
			}
			if e != nil {
				return e
			}
			n, _ := c.FieldPos(0)
			if e = emit(importRow{"CSV", n, row}); e != nil {
				return e
			}
		}
	case ".xls", ".xlsb", ".ods":
		ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, filepath.Join(root, "runtime", "python.exe"), filepath.Join(root, "sheets.py"))
		cmd.Stdin = bytes.NewReader(data)
		pipe, e := cmd.StdoutPipe()
		if e != nil {
			return e
		}
		if e = cmd.Start(); e != nil {
			return errors.New("Распакуйте архив программы полностью.")
		}
		dec := json.NewDecoder(pipe)
		for {
			var r importRow
			row := []any{&r.sheet, &r.line, &r.cells}
			e = dec.Decode(&row)
			if e == io.EOF {
				break
			}
			if e == nil {
				e = emit(r)
			}
			if e != nil {
				cancel()
				cmd.Wait()
				return e
			}
		}
		if cmd.Wait() != nil {
			return errors.New("Книга защищена, повреждена или слишком велика. Попробуйте сохранить её в XLSX.")
		}
		return nil
	}
	f, e := excelize.OpenReader(bytes.NewReader(data), excelize.Options{RawCellValue: true, UnzipSizeLimit: 128 << 20, UnzipXMLSizeLimit: 8 << 20})
	if e != nil {
		return errors.New("Не удалось открыть Excel. Проверьте формат и снимите пароль.")
	}
	defer f.Close()
	for _, sheet := range f.GetSheetList() {
		if ok, _ := f.GetSheetVisible(sheet); !ok {
			continue
		}
		rows, e := f.Rows(sheet)
		if e != nil {
			continue
		}
		for n := 1; rows.Next(); n++ {
			vals, er := rows.Columns(excelize.Options{RawCellValue: true})
			if er != nil {
				rows.Close()
				return er
			}
			if rows.GetRowOpts().Hidden {
				continue
			}
			if er = emit(importRow{sheet, n, vals}); er != nil {
				rows.Close()
				return er
			}
		}
		rows.Close()
		if rows.Error() != nil {
			return rows.Error()
		}
	}
	return nil
}

type importOptions struct {
	ext           string
	col           int
	repeatCompany bool
}

func (b *Book) importExcel(src io.Reader) (ImportResult, error) {
	return b.importContacts(src, importOptions{})
}
func (b *Book) importContacts(src io.Reader, opt importOptions) (res ImportResult, err error) {
	companies, seen := map[string]bool{}, map[string]bool{}
	for _, p := range b.People {
		seen[p.Phone] = true
		if k := company(p.Company); k != "" {
			companies[k] = true
		}
	}
	var add []Person
	var sheet string
	var cols map[string]int
	var tels []int
	total := 0
	err = readRows(src, opt.ext, func(row importRow) error {
		total++
		if total > 50000 {
			return errors.New("В книге больше 50 000 строк. Разделите файл.")
		}
		if row.sheet != sheet {
			sheet = row.sheet
			cols = map[string]int{}
			tels = nil
		}
		var found []int
		hdr := map[string]int{}
		for i, val := range row.cells {
			s := norm(val)
			switch {
			case strings.Contains(s, "телефон") || strings.Contains(s, "phone") || strings.HasPrefix(s, "моб") || strings.HasPrefix(s, "тел ") || s == "tel" || s == "связь" || s == "номер" || s == "тел" || s == "mobile" || s == "whatsapp" || s == "сотовый" || s == "тел 1" || s == "тел 2":
				if !containsDigit.MatchString(s) && len(s) < 60 {
					found = append(found, i)
				}
			case s == "организация" || s == "company" || strings.Contains(s, "компания") || s == "название компании":
				hdr["org"] = i
			case s == "город" || s == "регион" || s == "city":
				hdr["city"] = i
			case s == "сценарий" || s == "скрипт":
				hdr["script"] = i
			case s == "имя" || s == "фио" || s == "клиент" || s == "name" || s == "контакт" || s == "контактное лицо":
				hdr["name"] = i
			case s == "основание" || strings.HasPrefix(s, "источник") || s == "согласие" || s == "заявка":
				hdr["basis"] = i
			}
		}
		if len(found) > 0 {
			cols = hdr
			tels = found
			return nil
		}
		field := func(i int) string {
			if i < 0 || i >= len(row.cells) {
				return ""
			}
			return strings.TrimSpace(row.cells[i])
		}
		get := func(key string, n int) string {
			i, ok := cols[key]
			if !ok {
				return ""
			}
			return short(field(i), n)
		}
		indices := tels
		if opt.col > 0 {
			indices = []int{opt.col - 1}
		} else if len(indices) == 0 {
			for i, v := range row.cells {
				if phone(v) != "" || strings.ContainsAny(v, ";|/\n") && phone(separators.Split(v, 2)[0]) != "" {
					indices = append(indices, i)
				}
			}
		}
		org := get("org", 100)
		k := company(org)
		dupOrg := !opt.repeatCompany && companies[k]
		for _, i := range indices {
			v := field(i)
			if v == "" {
				continue
			}
			parts := []string{v}
			if phone(v) == "" {
				parts = separators.Split(v, -1)
			}
			for _, part := range parts {
				if strings.TrimSpace(part) == "" {
					continue
				}
				n := phone(part)
				switch {
				case n == "":
					res.Invalid++
					if len(res.Lines) < 12 {
						res.Lines = append(res.Lines, row.line)
						res.Errors = append(res.Errors, short(sheet, 40)+" · "+strconv.Itoa(row.line))
					}
				case b.Excluded[n]:
					res.Blocked++
				case seen[n] || dupOrg:
					res.Duplicates++
				default:
					if len(b.People)+len(add) >= b.settings().Limit {
						return errors.New("Превышен лимит контактов. Измените его в разделе «Телефония».")
					}
					seen[n] = true
					if k != "" {
						companies[k] = true
					}
					add = append(add, Person{Company: org, City: get("city", 80), Script: scriptID(get("script", 40)), Phone: n, Name: get("name", 100), Basis: get("basis", 250), Status: "Новая"})
				}
			}
		}
		return nil
	})
	if err != nil {
		return ImportResult{}, err
	}
	res.Added = len(add)
	if res.Added == 0 && res.Invalid+res.Duplicates+res.Blocked == 0 {
		return res, errors.New("Номера не найдены. Укажите номер столбца вручную.")
	}
	old := b.People
	b.People = append(b.People, add...)
	if err = b.save(); err != nil {
		b.People = old
	}
	return res, err
}
