package main

import (
	"strings"
	"testing"
)

func TestBusinessConversations(t *testing.T) {
	for name, dialogue := range map[string]string{
		"night":   "=repeat_call|да удобно=continuation|пока выбираем=uncovered|ночью=night|есть старые датчики=devices|модель не знаю=hardware|сорок квадратов=place|Москва=quote_ok|да=channel|в телеграм=messenger_ok|на этот номер=agreed",
		"fees":    "=director|Я руководитель=security|нет=uncovered|сколько стоит сигнализация=cost|это разово или ежемесячно=split_fee|оборудование в аренду=rent|нет=site|магазин=area|40=place|Казань=quote_ok|нет=decline",
		"speed":   "=director|слушаю=security|работаем с другой компанией=partner|и то и другое=priority|группа долго едет=slow|ждали полчаса=dispatch|центр=quote_ok|перезвоните через два дня=callback",
		"price":   "=director|я учредитель=security|да=partner|только кнопка=priority|не устраивает цена=compare_cost|платим пять тысяч=site",
		"manager": "=director|по какому вопросу=who|сейчас дам трубку=hold|еще секундочку=hold|алло=handoff|я управляющая=authority|решает учредитель=security|нет пока ни с кем=uncovered|пришлите на почту=proposal|только кнопку=contact|пример собака тест точка ру=confirm_address|мы сами перезвоним=inbound",
		"busy":    "=director|директор занят=absent|завтра утром=callback",
		"stop":    "=director|я руководитель=security|да=partner|меня все устраивает=satisfied",
		"block":   "=director|я директор=security|не звоните мне больше=block",
		"panic":   "=director|я руководитель=security|нет=uncovered|защитить сотрудников=panic|за кассой=fixed|кафе=area",
		"test":    "=director|говорите=security|уже работаем=partner|можно нажать кнопку для проверки=verify|нет=decline",
		"cancel":  "=director|я директор=security|нет=uncovered|и то и другое=bundle|кафе 60 метров=place|Москва=quote_ok|да=channel|не интересно=decline",
	} {
		t.Run(name, func(t *testing.T) {
			r := Rules{Script: scriptID(strings.Split(strings.Split(dialogue, "|")[0], "=")[1])}
			var f Flow
			for _, turn := range strings.Split(dialogue, "|") {
				input, want, _ := strings.Cut(turn, "=")
				next, st, _ := r.respond(f, input)
				if st.ID != want || st.Text == "" {
					t.Fatalf("%s + %q got %s want %s", f.Last, input, st.ID, want)
				}
				f = next
			}
			if name == "manager" && (f.Channel != "Почта" || f.Role != "Управляющий" || f.Service != "Тревожная кнопка" || f.Provider != "Нет охраны") {
				t.Fatal(f)
			}
			if name == "speed" && (!f.Later || !strings.Contains(f.summary(), "через два дня")) {
				t.Fatal(f)
			}
			if name == "cancel" && f.Agreed {
				t.Fatal(f)
			}
		})
	}
}
