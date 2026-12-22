import Foundation

public let speakerNames: [String: String] = [
    "clone": "Мой голос",
    "natasha": "Наташа",
    "denis": "Денис",
    "dmitri": "Дмитрий",
]

public let factorySpeakerOrder = ["dmitri", "denis", "natasha"]

public let defaultScenario: [Step] = [
    Step(id: "hello", title: "Приветствие", group: "Начало", text: "Добрый день! Я Дмитрий, голосовой ИИ компании Нева. Звоню по вашей заявке на охрану бизнеса. Удобно сейчас?"),
    Step(id: "object", title: "Тип объекта", group: "Уточнение", text: "Подскажите, какой объект вы хотите защитить?"),
    Step(id: "offer", title: "Консультация", group: "Уточнение", text: "Что для вас сейчас важнее? Защитить вход, видеть происходящее или вызвать помощь в случае угрозы?", hints: "квартира, дом, офис, магазин, склад"),
    Step(id: "price", title: "Вопрос о цене", group: "Возражение", text: "Понимаю. Чтобы не переплачивать, давайте начнём с самого важного. Что нужно защитить в первую очередь?", hints: "дорого, цена, сколько стоит, бюджет"),
    Step(id: "other", title: "Уже есть охрана", group: "Возражение", text: "Тогда менять всё сразу нет смысла. Что бы вы хотели улучшить в нынешней охране?", hints: "уже есть, под охраной, другая компания"),
    Step(id: "later", title: "Сейчас неудобно", group: "Возражение", text: "Понял. Давайте выберем удобное время. Когда вам перезвонить?", hints: "занят, неудобно, нет времени, за рулём"),
    Step(id: "retry", title: "Не расслышали", group: "Уточнение", text: "Извините, вас плохо слышно. Повторите, пожалуйста."),
    Step(id: "lead", title: "Звонок специалиста", group: "Итог", text: "Хорошо, я отметил вашу просьбу. Благодарю за разговор, хорошего дня!", hints: "позовите оператора, перезвоните", end: "Нужен звонок"),
    Step(id: "decline", title: "Отказ", group: "Итог", text: "Хорошо, спасибо за ответ. До свидания!", hints: "нет, не интересно, не нужно", end: "Отказ"),
    Step(id: "block", title: "Больше не звонить", group: "Итог", text: "Понятно. Больше не будем вам звонить. До свидания!", hints: "не звоните, удалите номер, не оставлял заявку", end: "Не звонить"),
    Step(id: "finish", title: "Нет ясного ответа", group: "Итог", text: "Спасибо за ваше время. До свидания!", end: "Не уточнено"),
    Step(id: "identity", title: "Кто звонит", group: "Ответ", text: "Я голосовой помощник компании «НЕВА». Звоню по заявке на охрану.", hints: "кто вы, вы робот, что за компания"),
    Step(id: "services", title: "Варианты охраны", group: "Ответ", text: "Можно поставить сигнализацию с выводом на пульт или обсудить охрану с сотрудником на объекте.", hints: "что предлагаете, чем занимаетесь, какие услуги"),
    Step(id: "panel", title: "Пультовая охрана", group: "Ответ", text: "При тревоге датчик передаёт сигнал на пульт. Дальше оператор действует по плану, который согласовали с владельцем.", hints: "как работает пульт, сигнализация, что при тревоге"),
    Step(id: "patrol", title: "Выезд группы", group: "Ответ", text: "Время прибытия зависит от адреса и дорожной обстановки. Точный порядок выезда нужно проверить для вашего объекта.", hints: "сколько едет группа, как быстро приедет охрана"),
    Step(id: "button", title: "Тревожная кнопка", group: "Ответ", text: "Кнопка позволяет вручную подать сигнал тревоги. Её можно разместить, например, рядом с кассой.", hints: "тревожная кнопка, кнопка вызова"),
    Step(id: "camera", title: "Видеонаблюдение", group: "Ответ", text: "Камеры помогают увидеть, что происходит, и сохранить запись. Для подбора важно понять, какие зоны нужно видеть.", hints: "камера, видеонаблюдение, видео"),
    Step(id: "post", title: "Пост охраны", group: "Ответ", text: "Для поста охраны важно уточнить график, число входов и задачи сотрудника. Например, нужен ли контроль пропусков.", hints: "пост охраны, охранник, физическая охрана"),
    Step(id: "install", title: "Монтаж", group: "Ответ", text: "Сначала подбирают места для датчиков, затем устанавливают оборудование и проверяют связь с пультом.", hints: "монтаж, как установить, как подключить"),
    Step(id: "kit", title: "Датчики и оборудование", group: "Ответ", text: "Обычно на вход ставят датчик открытия, а внутри помещения — датчик движения. Состав комплекта зависит от планировки.", hints: "что входит в комплект, датчики, оборудование"),
    Step(id: "pets", title: "Животные", group: "Ответ", text: "Если дома есть животные, при выборе датчика движения учитывают их размер и то, куда они могут забраться.", hints: "кошка, собака, животные"),
    Step(id: "power", title: "Свет и связь", group: "Ответ", text: "При отключении света помогает резервный аккумулятор. Если пропадает интернет, можно предусмотреть запасной канал связи.", hints: "нет интернета, отключили свет, без электричества"),
    Step(id: "agreement", title: "Договор и ответственность", group: "Ответ", text: "В договоре стоит проверить, как реагируют на тревогу, за что отвечает охрана и в каких случаях предусмотрено возмещение.", hints: "договор, ответственность, гарантия, компенсация"),
    Step(id: "region", title: "Зона обслуживания", group: "Ответ", text: "Возможность подключения и выезда группы проверяют по конкретному адресу.", hints: "в каком городе, вы работаете в районе, зона выезда"),
    Step(id: "priceinfo", title: "Из чего складывается цена", group: "Ответ", text: "При расчёте отдельно учитывают оборудование с монтажом и ежемесячную плату за охрану."),
    Step(id: "existing", title: "Совместимость", group: "Ответ", text: "Если сигнализация уже установлена, сначала стоит проверить, можно ли подключить ваш комплект без замены.", hints: "свое оборудование, можно оставить датчики"),
    Step(id: "unknown", title: "Уточнить вопрос", group: "Уточнение", text: "Тут нужно уточнение. Запишу вопрос для расчёта. Что ещё для вас важно?"),
    Step(id: "ask", title: "Предложить расчёт", group: "Уточнение", text: "Давайте подберём вариант под ваш объект. Подготовить для вас расчёт с обратным звонком?"),
    Step(id: "askmore", title: "Обсудить детали", group: "Уточнение", text: "Закрепим это в заявке на расчёт и обратный звонок?"),
    Step(id: "think", title: "Нужно подумать", group: "Уточнение", text: "Конечно. Чтобы было проще сравнить варианты, скажите, что вас больше смущает? Цена или сама система?", hints: "я подумаю, нужно подумать, сомневаюсь"),
    Step(id: "line", title: "Проверка линии", group: "Тест", text: "Здравствуйте! Это тестовый звонок голосового помощника компании «НЕВА». Если вы слышите меня, звук проходит. До свидания!", end: "Приветствие передано"),
    Step(id: "retail", title: "Магазин", group: "Начало", text: "Добрый день! Я Дмитрий, голосовой ИИ компании Нева. По вашей заявке на охрану магазина. Удобно говорить?"),
    Step(id: "home", title: "Жильё", group: "Начало", text: "Добрый день! Я Дмитрий, голосовой ИИ компании Нева. Звоню по вашей заявке на охрану жилья. Удобно говорить?"),
    Step(id: "quote", title: "Защита входа", group: "Диалог", text: "Я бы начал с защиты входа и проверки сигнала тревоги. Оформим заявку на расчёт с обратным звонком?"),
    Step(id: "goodbye", title: "Прощание", group: "Диалог", text: "До свидания! Хорошего дня.", end: "Завершён клиентом"),
    Step(id: "budget", title: "Расходы", group: "Диалог", text: "Давайте разделим расходы на установку и ежемесячный платёж. Так проще сравнить предложения. Подготовить расчёт с обратным звонком?"),
    Step(id: "msk", title: "Москва и МО", group: "Ответ", text: "В Москве и Московской области пультовая охрана бизнеса стоит от четырёх тысяч пятисот рублей в месяц."),
    Step(id: "spb", title: "Санкт-Петербург", group: "Ответ", text: "В Санкт-Петербурге пультовая охрана бизнеса стоит от трёх тысяч рублей в месяц."),
    Step(id: "south", title: "Южный округ", group: "Ответ", text: "В Южном федеральном округе пультовая охрана бизнеса стоит от трёх тысяч пятисот рублей в месяц."),
    Step(id: "city", title: "Регион объекта", group: "Уточнение", text: "Для расчёта пультовой охраны бизнеса подскажите, в каком городе находится объект?"),
    Step(id: "outside", title: "Другой регион", group: "Ответ", text: "Для этого города у меня пока нет подтверждённого тарифа."),
    Step(id: "closing", title: "Заявка на расчёт", group: "Уточнение", text: "Отлично, заявку на расчёт отметил. Есть ещё вопросы по охране?"),
    Step(id: "thanks", title: "Завершение заявки", group: "Уточнение", text: "Спасибо за разговор! Всего доброго.", end: "Нужен звонок"),
    Step(id: "choice", title: "Приоритет", group: "Уточнение", text: "Что для вас важнее при выборе охраны?"),
]

public func findStep(_ id: String) -> Step? {
    defaultScenario.first { $0.id == id }
}

// MARK: - Trigram Intent Classifier & Service Keywords (manager.go)

public func trigramFeatures(_ s: String) -> Set<String> {
    var result = Set<String>()
    for word in norm(s).split(separator: " ") {
        let chars = Array(word)
        guard chars.count >= 4 else { continue }
        for i in 0...(chars.count - 3) {
            result.insert(String(chars[i..<(i + 3)]))
        }
    }
    return result
}

public func matchTopic(_ input: String, examples: [String: String]) -> String {
    let a = trigramFeatures(input)
    guard a.count >= 3 else { return "" }
    var best = 0.48
    var bestID = ""
    for s in defaultScenario where s.group == "Ответ" {
        let combined = s.hints + "," + (examples[s.id] ?? "")
        for ex in combined.split(separator: ",") {
            let b = trigramFeatures(String(ex))
            guard b.count >= 3 else { continue }
            var overlap = 0
            for k in b where a.contains(k) {
                overlap += 1
            }
            let score = Double(overlap) / sqrt(Double(a.count * b.count))
            if score > best {
                best = score
                bestID = s.id
            }
        }
    }
    return bestID
}

public func matchService(_ has: ([String]) -> Bool) -> String {
    if has(["кто вы", "кто это", "кто звон", "вы робот", "ты робот", "что за компан", "вы человек"]) { return "identity" }
    if has(["выезд", "приед", "приез", "прибы", "добере", "реагир", "группа", "экипаж"]) { return "patrol" }
    if has(["кот ", "кошк", "собак", "животн", "питом", "лабрадор"]) { return "pets" }
    if has(["электр", "свет ", "питани", "связь", "интернет", "аккумулят"]) { return "power" }
    if has(["камер", "видео", "запис", "видеть", "наблюд"]) { return "camera" }
    if has(["кнопк", "вызвать помощь", "подать сигнал"]) { return "button" }
    if has(["охранник", "физическ", "на пост", "пост ", "пропуск", "на входе"]) { return "post" }
    if has(["возмещ", "компенс", "договор", "ответствен", "ущерб", "гарант", "украд"]) { return "agreement" }
    if has(["город", "район", "област", "работаете в", "адрес", "регион"]) { return "region" }
    if has(["свои датч", "свое оборуд", "не менять", "уже есть оборуд", "оставить датч"]) { return "existing" }
    if has(["сколько сто", "стоимость", "цена", "цену", "тариф", "в месяц"]) { return "priceinfo" }
    if has(["установ", "монтаж", "подключить", "подключение"]) { return "install" }
    if has(["датчик", "комплект", "оборудован", "защитить вход", "двер", "окна"]) { return "kit" }
    if has(["пульт", "при тревог", "как работает", "срабаты", "проник", "сигнализац"]) && !has(["уже", "есть сигнал", "стоит сигнал"]) { return "panel" }
    if has(["предлага", "услуги", "занимаетесь", "варианты", "какая охран"]) { return "services" }
    return ""
}

public func canAgree(_ id: String) -> Bool {
    id == "ask" || id == "askmore" || id == "budget" || id == "quote"
}

// MARK: - Branching Rules & Dialog State Machine

public let editableIntents = ["yes", "offer", "price", "other", "later"]

public let intentTitles: [(key: String, title: String)] = [
    ("yes", "Да, согласен"),
    ("offer", "Назвал объект"),
    ("price", "Спросил о цене"),
    ("other", "Уже есть охрана"),
    ("later", "Сейчас неудобно"),
]

public func isEditableStep(_ id: String) -> Bool {
    guard let s = findStep(id) else { return false }
    return s.end.isEmpty && s.group != "Ответ" && id != "retry" && id != "home" && id != "retail"
}

public func isEditableIntent(_ id: String) -> Bool {
    editableIntents.contains(id)
}

public func isValidTarget(src: String, kind: String, to: String) -> Bool {
    guard isEditableStep(src), isEditableIntent(kind), src != to else { return false }
    if to == "lead" {
        return kind == "yes" && canAgree(src)
    }
    let allowed: Set<String> = [
        "choice", "object", "offer", "price", "other", "later",
        "finish", "ask", "askmore", "quote", "budget", "think", "unknown",
    ]
    return allowed.contains(to)
}

public struct Rules: Sendable {
    public var words: [String: String]
    public var routes: [String: String]
    public var delay: Int
    public var city: String
    public var script: String
    public var style: Int

    public init(
        words: [String: String] = [:],
        routes: [String: String] = [:],
        delay: Int = 350,
        city: String = "",
        script: String = "hello",
        style: Int = 1
    ) {
        self.words = words
        self.routes = routes
        self.delay = delay
        self.city = city
        self.script = script
        self.style = style
    }

    public func target(src: String, kind: String) -> String {
        if let v = routes["\(src)/\(kind)"], isValidTarget(src: src, kind: kind, to: v) {
            return v
        }
        if kind == "yes" {
            if src == "hello" { return "object" }
            if src == "object" { return "offer" }
            if canAgree(src) { return "lead" }
            return "ask"
        }
        if kind == src { return "ask" }
        return kind
    }

    public func branches() -> [String: [String: String]] {
        var result: [String: [String: String]] = [:]
        for s in defaultScenario where isEditableStep(s.id) {
            var row: [String: String] = [:]
            for intent in editableIntents {
                row[intent] = target(src: s.id, kind: intent)
            }
            result[s.id] = row
        }
        return result
    }

    public func next(
        flow inputFlow: Flow,
        input: String,
        semanticMatch: ((String, [String: String]) -> String)? = nil
    ) -> (Flow, Step) {
        var f = inputFlow
        let extra = words
        let text = " " + norm(input) + " "
        func has(_ patterns: [String]) -> Bool {
            for p in patterns {
                if text.contains(" " + p) { return true }
            }
            return false
        }
        func exact(_ id: String) -> Bool {
            guard let raw = extra[id] else { return false }
            for w in raw.split(separator: ",") {
                let n = norm(String(w))
                if !n.isEmpty && text.contains(" " + n + " ") { return true }
            }
            return false
        }

        let prev = f.last
        f.part = ""

        func pick() -> String {
            if prev.isEmpty { return "hello" }
            if (has(["не хочу", "не надо", "не нужно"]) && has(["звон", "перезвон"]))
                || has([
                    "откуда у вас", "никакой заяв", "перестаньте звон", "не звон", "не назван",
                    "не перезв", "не надо звон", "не нужно звон", "не беспоко", "больше не зв",
                    "не надо мне зв", "удали", "уберите", "исключите", "отзываю", "не оставля",
                    "не делал заяв", "не звонил", "не обращал", "не подавал", "ошиблись",
                    "не заказывал", "чужой номер", "не давал согла", "какая заявка", "прекратите",
                    "хватит звон", "не хочу чтобы вы звон", "не связывайтесь", "никогда не набирайте",
                    "не нужно мне перезванивать", "не надо мне перезванивать",
                ])
                || exact("block")
            {
                return "block"
            }
            if f.agreed && has(["до свид", "до встреч", "пока ", "спасибо", "всего добр", "нет ", "все ", "хватит", "больше нет", "до связи"]) {
                return "thanks"
            }
            if has(["до свид", "всего добр", "до встреч", "пока ", "прощай", "всего хорош", "заканчива", "до связи"]) {
                return "goodbye"
            }
            if (has([
                "не интерес", "неинтерес", "не нуж", "не над", "не хоч", "не буду",
                "не акту", "неакту", "отказ", "не устраив", "не звонок", "не соглас",
                "не планир", "не готов", "до свидан", "не рассматри", "нет спасибо", "нет не",
            ]) && !has(["нет не удоб"])) || exact("decline") {
                return "decline"
            }
            if has(["квартир"]) {
                f.object = "Квартира"
            } else if has(["магазин", "склад", "офис", "бизнес", "кафе", "салон"]) {
                f.object = "Бизнес"
            } else if has(["дом ", "коттедж", "дач"]) {
                f.object = "Дом"
            }
            let reg = regionOf(input)
            if !reg.isEmpty {
                f.region = reg
            }
            if f.turns >= 28 {
                return "finish"
            }
            if has(["перезвоните", "позвоните завтра", "позвоните в ", "позвоните после"])
                || (prev == "later" && has(["завтра", "вечером", "утром", "днем", "после ", "через ", "сегодня"]))
            {
                if has(["сегодня", "завтра", "утром", "днем", "вечер", "после ", "через ", "позже", "в "]) {
                    f.when = short(norm(input), 100)
                }
                f.later = !f.when.isEmpty
                return "lead"
            }
            if has(["уже стоит", "стоит сигнализ", "уже подключ", "уже есть охран", "уже охран", "есть охран", "под охран", "другая компан", "другой чоп"]) {
                return "other"
            }
            if has(["подума", "сомнева", "надо подум"]) || exact("think") {
                return "think"
            }
            if has(["дорог", "бюджет", "дешев", "не потян", "не по карман"]) && prev == "price" {
                return "budget"
            }
            if !has(["неудоб", "нет времен", "не могу", "не сейчас", "занят", "за рул", "не удоб", "перезвон", "соедините", "оператор", "позовите", "нет спасибо", "не уверен"]) {
                var x = matchService(has)
                if (prev == "city" && x.isEmpty) || (!reg.isEmpty && (x.isEmpty || x == "region")) || x == "priceinfo" {
                    if f.object == "Квартира" || f.object == "Дом" {
                        x = "priceinfo"
                    } else if !f.region.isEmpty {
                        x = f.region
                    } else if prev == "city" {
                        x = "outside"
                    } else {
                        return "city"
                    }
                }
                if x.isEmpty && !has(["нет ", "да ", "уже ", "перезвон", "соглас", "хочу ", "позвон", "давайте", "до свид", "дорог", "бюджет", "квартир", "магазин", "дом ", "офис", "склад"]) {
                    x = matchTopic(input, examples: extra)
                    if x.isEmpty, let matcher = semanticMatch {
                        x = matcher(text, extra)
                    }
                    if x == "think" || x == "price" || x == "later" || x == "other" {
                        return x
                    }
                }
                if !x.isEmpty {
                    f.part = x
                    if f.topics.count < 8, let st = findStep(x) {
                        f.topics.append(st.title)
                    }
                    if f.agreed { return "closing" }
                    if f.object.isEmpty && prev != "object" { return "object" }
                    if prev == "ask" { return "askmore" }
                    return "ask"
                }
            }
            if has(["неудоб", "не удоб", "нет времен", "занят", "за рул", "не могу", "не сейчас", "позвоните позже", "звоните позже", "в другой раз", "некогда", "не вовремя"]) || exact("later") {
                return "later"
            }
            if has(["нет "]) || text.trimmingCharacters(in: .whitespaces) == "не" {
                return "decline"
            }
            if has(["как ", "почему ", "когда ", "можно ли", "зачем ", "что ", "где ", "какие ", "а если", "сколько времени"]) {
                return "unknown"
            }
            if input.contains("[unk]") || has(["может быть", "не уверен", "я подумаю", "пока думаю", "сомнева", "что значит", "кто вы"]) {
                return "retry"
            }
            if has(["перезвоните", "пусть позвон", "пусть перезвон", "свяжите", "позовите", "соедините", "хочу поговорить с", "дайте оператора", "жду звонка"]) || exact("lead") {
                f.later = f.later || has(["позже", "завтра", "потом"])
                return "lead"
            }
            if has(["уже стоит", "стоит сигнализ", "уже подключ", "уже есть охран", "уже охран", "есть охран", "под охран", "другая компан", "другой чоп"]) {
                return "other"
            }
            if has(["дорог", "не потян", "не по карман", "стоим", "цен", "сколько", "стоит", "дороже", "дешев", "бюджет", "денег", "рубл", "почем", "прайс", "тариф", "платить", "расцен", "накладно"]) || exact("price") {
                return "price"
            }
            if has(["уже есть", "уже охран", "уже подключ", "есть охран", "под охран", "другая компан", "другая фирм", "уже стоит", "стоит сигнализ", "уже польз", "уже работаем", "другой чоп", "есть сигнализ", "уже заключ"]) || exact("other") {
                return "other"
            }
            if has(["квартир", "апартамент", "студи"]) {
                f.object = "Квартира"
                return "offer"
            }
            if has(["дом ", "дома ", "доме ", "коттедж", "дач", "таунхаус"]) {
                f.object = "Дом"
                return "offer"
            }
            if has(["офис", "магазин", "склад", "коммерч", "бизнес", "павильон", "предприяти", "кафе", "помещен", "салон", "ресторан"]) {
                f.object = "Бизнес"
                return "offer"
            }
            if exact("offer") {
                f.object = "Другое"
                return "offer"
            }
            if has(["да ", "ага ", "конечно", "давай", "хорошо", "удобно", "можно", "хочу", "интересно", "соглас", "ладно", "готов", "верно", "слушаю", "говорите", "нормально", "окей"]) {
                if prev != "hello" && prev != "object" {
                    if has(["да ", "ага ", "конечно", "давай", "хорошо", "хочу", "соглас", "ладно", "готов", "окей", "можно "]) {
                        return "yes"
                    }
                    return "retry"
                }
                return "yes"
            }
            return "retry"
        }

        let intent = pick()
        var id = intent
        if isEditableStep(prev) && isEditableIntent(intent) {
            id = target(src: prev, kind: intent)
        }
        if intent == "later" { f.later = true }
        if id == "lead" && intent == "yes" {
            f.agreed = true
            id = "closing"
        }
        if prev == "closing" && intent == "yes" { id = "choice" }
        if id == "ask" && style == 0 && prev != "choice" && f.turns < 5 { id = "choice" }
        if id == "offer" && style == 2 && !f.agreed { id = "quote" }
        if id == "yes" { id = "ask" }
        if id == prev && id == "unknown" { id = "ask" }
        if (id == "retry" && f.repeated) || (id == prev && id != "hello" && f.part.isEmpty) {
            id = "finish"
        }
        if f.agreed && id == "finish" { id = "thanks" }
        f.turns += 1
        if id == "retry" {
            f.repeated = true
        } else {
            f.last = id
        }
        if id == "later" { f.later = true }
        return (f, findStep(id) ?? defaultScenario[0])
    }
}
