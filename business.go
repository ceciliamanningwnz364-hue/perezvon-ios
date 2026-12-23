package main

import (
	"regexp"
	"strings"
	"time"
)

// These are topic matches only. Consent, transfer, refusal and callbacks are
// resolved explicitly in the current turn, never inferred from similarity.
var businessTopics = []struct {
	id       string
	examples []string
}{
	{"slow", []string{"очень долго ждали экипаж", "группа приезжает с опозданием", "охрана медленно реагирует на вызов"}},
	{"false_alarm", []string{"сигнализация срабатывает без причины", "датчики постоянно дают ложную тревогу"}},
	{"cost", []string{"нас не устраивает стоимость услуг", "слишком дорого для нашего бюджета", "у других получается дешевле"}},
	{"devices", []string{"можно оставить старые датчики", "у нас остались датчики от прежних арендаторов"}},
	{"rent", []string{"нужно ли покупать оборудование", "оборудование даете в аренду"}},
	{"dispatch", []string{"через сколько минут приезжает группа", "сколько времени ждать экипаж"}},
	{"liability", []string{"кто возместит ущерб при краже", "какая у вас материальная ответственность"}},
	{"obstacle", []string{"нам надо все обдумать", "пока не готовы принять решение"}},
	{"fire_service", []string{"нужно обслуживать пожарную сигнализацию"}},
	{"compare", []string{"хотим сравнить условия с другой компанией"}},
}

func classifyBusiness(text string, f Flow) string {
	if brain.Load() != 2 || len(strings.Fields(text)) < 3 {
		return ""
	}
	examples := make([][]string, 0, len(businessTopics))
	for _, t := range businessTopics {
		examples = append(examples, t.examples)
	}
	res, e := requestEngine(map[string]any{"op": "match", "questions": examples, "text": short(text, 240)}, 4*time.Second)
	if e == nil && res.Index > 0 && res.Index <= len(businessTopics) {
		return businessTopics[res.Index-1].id
	}
	// A small LLM may choose a topic but cannot set a lead, promise a rate or ignore a refusal.
	choice, err := requestEngine(map[string]any{"op": "topic", "text": short(text, 240), "previous": step(f.Last).Text, "service": f.Service, "provider": f.Provider}, 12*time.Second)
	if err == nil {
		for _, item := range businessTopics {
			if item.id == choice.Text {
				return choice.Text
			}
		}
	}
	return ""
}

var floorSpace = regexp.MustCompile(`\b[0-9]{1,6}\b`)

func (f *Flow) note(v string) {
	for _, s := range f.Topics {
		if s == v {
			return
		}
	}
	if len(f.Topics) < 14 {
		f.Topics = append(append([]string{}, f.Topics...), v)
	}
}

func (r Rules) business(f Flow, input string) (Flow, Step, *result) {
	t := norm(input)
	text := " " + t + " "
	has := func(words ...string) bool {
		for _, w := range words {
			if strings.Contains(text, " "+w) {
				return true
			}
		}
		return false
	}
	last := f.Last
	f.Business = true
	f.Part = ""
	f.Turns++
	say := func(id string) (Flow, Step, *result) {
		if id == "block" || id == "decline" || id == "inbound" {
			f.Agreed = false
		}
		if id == "quote_ok" && f.Agreed {
			id = "agreed"
		}
		if id == last && id != "hold" {
			if f.Repeated {
				id = "finish"
			} else {
				id = "retry"
			}
		}
		if id == "retry" {
			if f.Repeated {
				id = "finish"
			}
			f.Repeated = true
		} else {
			f.Last = id
			f.Repeated = false
		}
		return f, step(id), nil
	}
	if last == "" {
		if r.Script == "repeat_call" {
			return say("repeat_call")
		}
		return say("director")
	}
	// Share the existing stop list and custom opt-out vocabulary.
	_, base := r.next(f, input)
	if base.ID == "block" || has("не набирайте", "не звонить", "уберите номер", "перестаньте названивать") {
		return say("block")
	}
	if has("до свид", "до связи", "всего добр", "заканчива", "прощай") {
		if f.Agreed {
			return say("thanks")
		}
		return say("goodbye")
	}
	if has("не интерес", "не звонок", "отказ ", "не рассматриваю", "не предлагайте", "не надоедайте", "неинтерес", "не нуж", "не надо", "не хочу", "не хотим", "не предлаг", "нет спасибо", "не акту", "неакту", "отказыва", "не согласен", "не будем", "не рассматриваем") {
		return say("decline")
	}
	if f.Turns > 30 {
		return say("finish")
	}
	if last == "hold" && t == "" {
		return say("absent")
	}
	if t == "" || has("не расслыш", "повторите") {
		return say("retry")
	}
	if has("сам перезвон", "сами перезвон", "сама перезвон", "я вам позвон", "мы вам позвон", "я вам перезвон", "мы вам перезвон", "сам набер", "сама набер") {
		return say("inbound")
	}
	when := has("завтра", "послезавтра", "после ", "через ", "сегодня", "утром", "вечером", "днем", "в понед", "во втор", "в среду", "в четвер", "в пятниц", "на следующ", "через недел", "в обед", "в первой полов", "во второй полов", "в 1", "в 2", "в 9", "в 8")
	if has("подожд", "передам труб", "дам труб", "сейчас дам", "соединяю", "секунд", "минутку", "позову", "переключаю", "сейчас передам") && !has("за сколько", "сколько секунд") {
		f.Role = "Соединяют"
		return say("hold")
	}
	if has("перезвоните", "позвоните позже", "наберите позже", "позвоните завтра", "позвоните после", "свяжитесь", "наберите через", "позвоните через") || last == "absent" || last == "later" || last == "schedule" || last == "followup" {
		if when || (last == "later" || last == "absent" || last == "followup" || last == "schedule") && floorSpace.MatchString(t) {
			f.Later = true
			f.When = short(input, 100)
			return say("callback")
		}
		if has("перезвоните", "наберите позже", "позвоните позже") {
			return say("later")
		}
	}
	if has("руководитель занят", "директор занят", "директор будет", "руководитель будет") {
		return say("absent")
	}
	if has("сейчас занят", "я занят", "занят ", "занята ", "позже ", "мне неудоб", "за рулем", "некогда", "неудобно", "не удобно", "не могу говорить", "нет времени", "за рулем") {
		return say("later")
	}
	if has("я секретарь", "руководителя нет", "директора нет", "его нет", "ее нет", "отсутствует", "не на месте", "я не руковод", "нет руковод", "нет директор", "не я решаю") || last == "director" && t == "нет" {
		f.Role = "Сотрудник"
		return say("absent")
	}
	if has("вы голосовой помощник", "вы бот", "вы человек", "кто вы", "как вас зовут", "вы робот", "кто это", "кто звон", "по какому вопрос", "что за компания", "откуда звон", "зачем звон", "кто говорит") {
		return say("who")
	}
	if last == "hold" && has("алло", "слушаю", "здравств", "добрый", "говорите") && !has("директор", "руковод", "управляющ", "учредител") {
		return say("handoff")
	}
	if !has("я учредител") && has("учредител", "собственник решает", "решает директор", "надо согласовать", "надо обсудить", "посоветоваться") {
		f.note("Решение после согласования")
		if last == "authority" {
			return say("security")
		}
		if when {
			f.note(short(input, 90))
			return say("discuss")
		}
		return say("followup")
	}

	if (t == "нет" || t == "не надо" || t == "неа") && (last == "clarify" || last == "schedule" || last == "obstacle" || last == "repeat_call" || last == "channel" || last == "quote_ok" || last == "confirm_address" || last == "liability" || last == "verify" || last == "followup" || last == "later") {
		return say("decline")
	}
	if answer := r.match(t); answer != "" {
		pcm, _ := approvedAudio(r.Voice, answer)
		f.note("Свой ответ · " + short(input, 70))
		return f, Step{ID: "prepared", Title: "Ваш ответ", Text: answer}, &result{Text: answer, Audio: r.Delivery.apply(pcm)}
	}
	yes := has("да ", "ага ", "конечно", "хорошо", "давайте", "можно ", "согласен", "согласна", "устраивает", "верно", "подходит", "интересно", "на этот", "этот же", "все правильно") && !has("не ", "нет ")
	no := has("нет ", "не работаем", "не работаю", "не пользуемся", "не подключ", "не было", "не подключили", "пока выбираем", "еще выбира", "не пользуем", "ни с кем", "еще не", "пока без", "пока ник", "никого", "ни с кем", "ничего нет", "охраны нет", "без охраны", "не стоит", "еще нет")
	if f.Object == "" {
		for _, o := range []string{"магазин", "кафе", "офис", "склад", "салон", "аптек", "пекарн", "ресторан", "павильон", "помещен", "дом ", "квартир", "продуктов", "автосервис"} {
			if has(o) {
				f.Object = short(input, 75)
				break
			}
		}
	}
	if has("квадрат", "кв м", "метров", "м2 ") || last == "area" && floorSpace.MatchString(t) {
		f.Area = short(input, 65)
	}
	if reg := region(t); reg != "" {
		f.Region = reg
		f.note("Регион · " + short(input, 70))
	}
	location := func() string {
		if f.Region == "" && r.City == "" {
			return "place"
		}
		return "quote_ok"
	}
	site := func() string {
		if f.Object == "" {
			return "site"
		}
		if f.Area == "" {
			return "area"
		}
		return location()
	}
	wantMail := has("на почту", "по почте", "почтой", "на электрон", "на мейл")
	messenger := has("телеграм", "ватсап", "вотсап", "ватцап", "вацап", "макс ", "whatsapp", "telegram", "в мессенджер")
	if wantMail || messenger || has("коммерческ", "скиньте", "пришлите", "отправьте", "кп ") {
		if wantMail {
			f.Channel = "Почта"
		} else if messenger {
			f.Channel = short(input, 70)
		}
		f.note("Запрос предложения")
		if f.Service == "" {
			return say("proposal")
		}
		if wantMail {
			return say("contact")
		}
		if messenger {
			return say("messenger_ok")
		}
		return say("channel")
	}
	if last == "channel" && has("по телефону", "перезвон", "звонком", "позвон") {
		return say("schedule")
	}
	if last == "contact" && (t == "нет" || t == "не скажу") {
		return say("decline")
	}
	if last == "contact" && t == "да" {
		return say("retry")
	}
	if last == "contact" && !has("сколько", "цена ", "цену ", "цены ", "цене ", "ценник", "дорог", "зачем") {
		f.note("Контакт со слов клиента · " + short(input, 100))
		return say("confirm_address")
	}
	consent := yes && !has("но ", "сколько", "почему", "дорого", "цена", "какая", "зачем", "подума", "если ", "ли ") && !strings.Contains(input, "?")
	if consent && (last == "messenger_ok" || last == "confirm_address" || last == "liability" || last == "verify" || last == "clarify") {
		f.Agreed = true
		return say("agreed")
	}
	if last == "messenger_ok" && no {
		return say("contact")
	}
	if last == "repeat_call" && yes && !has("уже", "работаем", "подключили") {
		return say("continuation")
	}
	if last == "quote_ok" && consent {
		f.Agreed = true
		return say("channel")
	}
	if has("с человеком", "живого оператора", "с менеджером", "дайте специалиста", "свяжите меня") {
		return say("lead")
	}
	if has("управляющ", "администратор", "заместител") {
		f.Role = "Управляющий"
		return say("authority")
	}
	owner := has("я учредител", "я руковод", "я директор", "это я ", "я и есть", "я владел", "я собственник", "решаю сам", "сам решаю", "сама решаю", "я принимаю", "я отвечаю", "я решаю", "со мной", "у телефона")
	if owner {
		f.Role = "Руководитель"
	}
	if last == "authority" && has("решение принимаю я", "решаю я") {
		return say("security")
	}
	if last == "authority" && no {
		f.note("Решение после согласования")
		return say("security")
	}
	if last == "handoff" && no {
		return say("absent")
	}
	if has("все устраива", "довольны", "полностью доволен", "менять не планир", "менять не хот", "все хорошо", "все отлично") && !has("не устраив", "но ", "кроме", "не все") {
		return say("satisfied")
	}
	existing := has("у нас есть охран", "у нас есть договор", "уже подключили", "договор есть", "уже есть охран", "уже стоит охран", "есть охран", "под охран", "работаем с", "работаю с", "с дельт", "дельта", "росгвард", "есть договор", "уже работаем", "уже охран", "заключен договор")
	if last == "continuation" || last == "security" || existing || has("охраны нет", "без охраны") {
		if no {
			f.Provider = "Нет охраны"
		} else if yes || existing || has("работаем", "работаю", "есть ", "стоит ") {
			f.Provider = "Есть охрана"
			if len(t) > 7 {
				f.note(short(input, 75))
			}
		}
	}
	btn := has("кноп", "ктс ", "тревожн", "дебош", "нападен", "сотрудник", "днем ")
	alarm := has("сигнализац", "ночью", "ночь ", "после закрыт", "проникнов", "взлом", "ос ")
	both := has("оба ", "обе ", "и то и друг", "все вместе", "комплекс", "и та и другая", "то и то")
	switch {
	case has("пожар", "опс "):
		f.Service = "Пожарная сигнализация"
	case both || btn && alarm:
		f.Service = "Сигнализация и кнопка"
	case btn:
		f.Service = "Тревожная кнопка"
	case alarm:
		f.Service = "Охранная сигнализация"
	}
	pain := func(id string) (Flow, Step, *result) {
		f.note(step(id).Title + " · " + short(input, 85))
		return say(id)
	}
	switch {
	case has("разов", "монтаж", "установк") && has("ежемесяч", "в месяц", "абонент"):
		return say("split_fee")
	case has("расскаж", "что предлага", "какие услуги", "чем занима", "в чем суть"):
		return say("explain")
	case btn && last != "panic" && last != "button_types" && has("какая", "какие", "стационарн", "беспроводн", "виды", "тип "):
		return say("button_types")
	case has("проверить реагир", "проверить кнопку", "нажать кнопку", "тестовый выезд", "ложный вызов"):
		return pain("verify")
	case has("ложн", "без причин", "сама срабатыв"):
		return pain("false_alarm")
	case has("ответствен", "возмещ", "ущерб", "компенсац", "украд"):
		return pain("liability")
	case has("долго едет", "долго ех", "долго жда", "долго еду", "долго приез", "не приех", "медленно", "опаздыв", "задержк", "поздно прие", "плохо реагир") && last != "slow":
		return pain("slow")
	case has("за сколько", "как быстро", "время прибыт", "время выезд", "сколько минут", "время реагир", "через сколько", "сколько ехать", "когда приед", "скорость реагир") || last == "slow" && !has("нет ", "не было", "не провер"):
		return pain("dispatch")
	case last == "slow" && no:
		return say("check_service")
	case has("платим", "обходится", "тысяч", "рублей") && (last == "compare_cost" || last == "compare" || last == "priority"):
		f.note("Текущая стоимость · " + short(input, 90))
		return say(site())
	case has("не устраивает цена", "не устраивает стоимость", "дорог", "дороже", "дешев", "бюджет", "переплач", "не по карман", "накладно", "платим", "высокая цен", "цена высок", "слишком много платим", "платим слишком много") && last != "cost" && last != "compare":
		if f.Provider == "Есть охрана" && f.Service == "" {
			return pain("compare")
		}
		if f.Provider == "Есть охрана" {
			return pain("compare_cost")
		}
		return pain("cost")
	case has("аренд", "покупать оборуд", "чье оборуд", "в собствен", "выкупать", "платить за оборуд"):
		return pain("rent")
	case has("датчик", "оборудование осталось", "есть оборуд", "уже установлен") && !no && last != "devices":
		return pain("devices")
	case has("беспроводн", "перемеща", "хожу", "по залу", "мобильн"):
		return say("portable")
	case has("стационарн", "на месте", "за касс", "на касс"):
		return say("fixed")
	case has("в месяц", "ежемесяч", "абонент", "абонплат", "разово или"):
		if f.Service != "" {
			f.note("Уточнить абонентскую плату")
			return say(location())
		}
		return say("monthly")
	case has("монтаж", "установк", "разов", "единоразов"):
		if f.Area != "" {
			return say(location())
		}
		return say("once")
	case has("сколько стоит", "цена ", "цену ", "цены ", "цене ", "ценник", "стоимост", "почем", "какой тариф", "сколько будет", "по деньгам"):
		return say("cost")
	case last == "obstacle" && has("подума", "не знаю"):
		return say("wish")
	case has("подума", "сомнева", "не уверен"):
		return pain("obstacle")
	case has("сравни", "условия конкурен"):
		return pain("compare")
	case has("пожар", "опс "):
		return say("fire_service")
	}
	if last == "compare" && f.Service != "" {
		return say("compare_cost")
	}
	if last == "check_service" {
		return say("verify")
	}
	if last == "devices" && f.Area == "" {
		f.note(short(input, 90))
		return say("hardware")
	}
	if last == "button_types" {
		return say(site())
	}

	if last == "discuss" {
		f.note(short(input, 90))
		return say("followup")
	}
	if last == "proposal" || last == "monthly" || last == "compare" {
		if f.Service == "" {
			f.note("Уточнить услуги · " + short(input, 75))
		}
		if last == "proposal" && f.Channel == "" && f.Object == "" {
			return say("send_details")
		}
		if last == "proposal" && f.Channel == "Почта" {
			return say("contact")
		}
		if last == "proposal" && f.Channel != "" {
			return say("messenger_ok")
		}
		return say(site())
	}
	if last == "place" || last == "dispatch" {
		f.note("Расположение · " + short(input, 90))
		return say("quote_ok")
	}
	if last == "hardware" || last == "area" || last == "once" {
		f.Area = short(input, 75)
		return say(location())
	}
	if last == "send_details" || last == "site" || last == "bundle" || last == "fixed" || last == "portable" {
		if f.Object == "" {
			f.Object = short(input, 75)
		}
		return say(site())
	}
	if last == "devices" || last == "false_alarm" || last == "fire_service" {
		f.note(short(input, 90))
		return say(site())
	}
	if last == "night" || last == "rent" {
		if yes || has("есть ") {
			return say("devices")
		}
		return say(site())
	}
	if last == "panic" {
		return say(site())
	}

	if last == "partner" || last == "recheck" {
		if no {
			return say("uncovered")
		}
		return say("priority")
	}
	if last == "priority" && no {
		return say("satisfied")
	}
	if btn || alarm || both {
		if f.Provider == "Есть охрана" && last != "priority" {
			return say("priority")
		}
		if both || btn && alarm {
			return say("bundle")
		}
		if btn {
			return say("panic")
		}
		return say("night")
	}
	if existing || (last == "security" || last == "continuation") && f.Provider != "" || has("охраны нет", "без охраны") {
		if f.Provider == "Нет охраны" {
			return say("uncovered")
		}
		return say("partner")
	}
	if owner || last == "authority" && yes || last == "handoff" && yes || (last == "director" || last == "who" || last == "hold") && (yes || has("слушаю", "говорите", "я ", "руководитель", "директор")) {
		if f.Role == "" || f.Role == "Соединяют" {
			f.Role = "Ответственный"
		}
		return say("security")
	}
	if last == "director" || last == "who" || last == "hold" {
		return say("who")
	}
	if id := classifyBusiness(t, f); id != "" {
		return pain(id)
	}
	if has("нет ", "не надо", "не хочу") {
		return say("decline")
	}
	if last == "priority" || last == "uncovered" && has("не знаю", "трудно", "не уверен") {
		f.note(short(input, 90))
		return say("wish")
	}
	if last == "wish" || last == "uncovered" || last == "obstacle" || last == "cost" {
		f.note(short(input, 90))
		return say(site())
	}
	if last == "clarify" {
		return say("finish")
	}
	if len(strings.Fields(t)) < 2 {
		return say("retry")
	}
	f.note("Вопрос · " + short(input, 100))
	return say("clarify")
}

func (f Flow) summary() string {
	var notes []string
	for _, kv := range [][2]string{{"Роль", f.Role}, {"Охрана", f.Provider}, {"Задача", f.Service}, {"Площадь", f.Area}, {"Канал", f.Channel}, {"Связаться", f.When}} {
		if kv[1] != "" {
			notes = append(notes, kv[0]+" · "+kv[1])
		}
	}
	return strings.Join(append(notes, f.Topics...), " · ")
}
