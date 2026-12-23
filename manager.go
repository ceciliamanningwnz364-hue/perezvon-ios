package main

import (
	"math"
	"strings"
)

// A small nearest-neighbour intent classifier, personalised with the operator's
// examples. Reject weak matches. Never infer permission, an order or refusal.
func features(s string) map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(norm(s)) {
		r := []rune(w)
		if len(r) < 4 {
			continue
		}
		for i := 0; i+3 <= len(r); i++ {
			m[string(r[i:i+3])] = true
		}
	}
	return m
}
func topic(input string, examples map[string]string) string {
	a := features(input)
	if len(a) < 3 {
		return ""
	}
	best := .48
	id := ""
	for _, s := range scenario {
		if s.Group != "Ответ" {
			continue
		}
		for _, ex := range strings.Split(s.Hints+","+examples[s.ID], ",") {
			b := features(ex)
			if len(b) < 3 {
				continue
			}
			n := 0
			for k := range b {
				if a[k] {
					n++
				}
			}
			score := float64(n) / math.Sqrt(float64(len(a)*len(b)))
			if score > best {
				best = score
				id = s.ID
			}
		}
	}
	return id
}

func service(has func(...string) bool) string {
	switch {
	case has("ктс и ос", "ктс ос", "кнопка и сигнализация", "сигнализация и кнопка"):
		return "kts_os"
	case has("ктс", "тревожная кнопка", "тревожку"):
		return "kts_only"
	case has("пожарн", "опс ", "дымов"):
		return "ops_fire"
	case has("скуд", "контроль доступа", "турникет", "домофон"):
		return "skud"
	case has("охранная сигнализация", "охранную сигнализацию", " ос "):
		return "os_only"
	case has("кто вы", "кто это", "кто звон", "вы робот", "ты робот", "что за компан", "вы человек"):
		return "identity"
	case has("выезд", "приед", "приез", "прибы", "добере", "реагир", "группа", "экипаж"):
		return "patrol"
	case has("кот ", "кошк", "собак", "животн", "питом", "лабрадор"):
		return "pets"
	case has("электр", "свет ", "питани", "связь", "интернет", "аккумулят"):
		return "power"
	case has("камер", "видео", "запис", "видеть", "наблюд"):
		return "camera"
	case has("кнопк", "вызвать помощь", "подать сигнал"):
		return "button"
	case has("охранник", "физическ", "на пост", "пост ", "пропуск", "на входе"):
		return "post"
	case has("возмещ", "компенс", "договор", "ответствен", "ущерб", "гарант", "украд"):
		return "agreement"
	case has("город", "район", "област", "работаете в", "адрес", "регион"):
		return "region"
	case has("свои датч", "свое оборуд", "не менять", "уже есть оборуд", "оставить датч"):
		return "existing"
	case has("сколько сто", "стоимость", "цена", "цену", "тариф", "в месяц"):
		return "priceinfo"
	case has("установ", "монтаж", "подключить", "подключение"):
		return "install"
	case has("датчик", "комплект", "оборудован", "защитить вход", "двер", "окна"):
		return "kit"
	case has("пульт", "при тревог", "как работает", "срабаты", "проник", "сигнализац") && !has("уже", "есть сигнал", "стоит сигнал"):
		return "panel"
	case has("предлага", "услуги", "занимаетесь", "варианты", "какая охран"):
		return "services"
	}
	return ""
}
func canAgree(id string) bool {
	return id == "ask" || id == "askmore" || id == "budget" || id == "quote"
}

func region(t string) string {
	t = " " + norm(t) + " "
	for _, p := range []struct {
		id    string
		words []string
	}{
		{"msk", []string{" моск", " подмоск", " мск ", " мо "}},
		{"spb", []string{" петербург", " санкт петербург", " спб ", " питер"}},
		{"south", []string{" юфо ", " южн", " краснодар", " ростов на дону", " сочи ", " волгоград", " астрахан", " ростове "}},
	} {
		for _, w := range p.words {
			if strings.Contains(t, w) {
				return p.id
			}
		}
	}
	return ""
}
func company(s string) string {
	w := strings.Fields(norm(s))
	for len(w) > 0 && (w[0] == "ооо" || w[0] == "ип" || w[0] == "ао" || w[0] == "пао" || w[0] == "зао" || w[0] == "оао") {
		w = w[1:]
	}
	return strings.Join(w, "")
}
func scriptID(s string) string {
	switch norm(s) {
	case "repeat call", "повторный", "повторный звонок":
		return "repeat_call"
	case "director", "руководитель", "лпр", "бизнес", "бизнес лпр":
		return "director"
	case "магазин", "retail":
		return "retail"
	case "жилье", "дом", "квартира", "home":
		return "home"
	}
	return "hello"
}

type Settings struct{ Delay, Next, Limit, Style, Speed int }

func (b *Book) settings() Settings {
	if b.Settings.Delay == 0 {
		return Settings{350, 10, 5000, 1, 100}
	}
	return b.Settings
}
