import Foundation

public let speakerNames: [String: String] = [
    "clone": "Мой голос",
    "natasha": "Наташа",
    "denis": "Денис",
    "dmitri": "Дмитрий",
]

public let factorySpeakerOrder = ["dmitri", "denis", "natasha"]

public let defaultScenario: [Step] = [
    // Начало — естественное деловое приветствие (без шаблонных слов про ИИ, редактируется пользователем)
    Step(
        id: "hello", title: "Приветствие (Бизнес)", group: "Начало",
        text: "Добрый день! Меня зовут Дмитрий, звоню из компании «НЕВА» по вопросу безопасности. Подскажите, как могу поговорить с руководителем или управляющим? Очень срочный вопрос.",
        emotion: .friendly
    ),
    Step(
        id: "object", title: "Тип объекта", group: "Уточнение",
        text: "Отлично! Подскажите, какой именно объект сейчас нужно защитить — магазин, офис, склад или жильё?",
        emotion: .friendly
    ),
    Step(
        id: "offer", title: "Консультация", group: "Уточнение",
        text: "Что для вас сейчас важнее: охранная сигнализация, тревожная кнопка для персонала, видеонаблюдение или сразу комплекс под ключ?",
        hints: "квартира, дом, офис, магазин, склад, помещение, точка",
        emotion: .confident
    ),

    // Возражения — 1-я ступень
    Step(
        id: "price", title: "Возражение: дорого (1)", group: "Возражение",
        text: "Понимаю вас, лишнего переплачивать никто не хочет. А с чем сейчас сравниваете — с другим ЧОПом или просто прикидываете бюджет? Давайте соберём базовый вариант без навязанных допов.",
        hints: "дорого, цена, сколько стоит, бюджет, дороговато, накладно",
        emotion: .empathetic
    ),
    Step(
        id: "other", title: "Уже есть охрана (1)", group: "Возражение",
        text: "Отлично, что объект уже под присмотром! Скажите честно: по нынешней охране всё устраивает — и цена, и скорость приезда группы, или бывает, что хочется улучшить условия?",
        hints: "уже есть, под охраной, другая компания, другой чоп, стоит сигнализация",
        emotion: .empathetic
    ),
    Step(
        id: "later", title: "Сейчас неудобно (1)", group: "Возражение",
        text: "Понял, не задерживаю! Буквально один короткий вопрос — удобнее, чтобы специалист перезвонил сегодня вечером или завтра в первой половине дня?",
        hints: "занят, неудобно, нет времени, за рулём, некогда, на встрече",
        emotion: .friendly
    ),
    Step(
        id: "retry", title: "Не расслышали", group: "Уточнение",
        text: "Извините, связь чуть прервалась, не расслышал вас. Повторите, пожалуйста — вас интересует тревожная кнопка, сигнализация или расчёт по охране?",
        emotion: .friendly
    ),

    // Итоги
    Step(
        id: "lead", title: "Звонок специалиста", group: "Итог",
        text: "Отлично, всё зафиксировал! Специалист подготовит расчёт и свяжется с вами в ближайшее время. Благодарю за разговор, хорошего дня!",
        hints: "позовите оператора, перезвоните, соедините, давайте специалиста",
        end: "Нужен звонок",
        emotion: .persuasive
    ),
    Step(
        id: "decline", title: "Вежливый отказ (финал)", group: "Итог",
        text: "Хорошо, услышал вас, не смею больше задерживать. Если вопрос безопасности станет актуальным — всегда будем рады помочь. Всего доброго!",
        hints: "нет, не интересно, не нужно, не актуально, отказываюсь",
        end: "Отказ",
        emotion: .calm
    ),
    Step(
        id: "block", title: "Больше не звонить", group: "Итог",
        text: "Понял вас, приношу извинения за беспокойство. Номер убираю из списка, больше звонить не будем. Всего доброго!",
        hints: "не звоните, удалите номер, не оставлял заявку, исключите",
        end: "Не звонить",
        emotion: .calm
    ),
    Step(
        id: "finish", title: "Нет ясного ответа", group: "Итог",
        text: "Похоже, сейчас плохая связь. Я отправлю вам короткую информацию или наберу позже, когда будет удобнее. Хорошего дня!",
        end: "Не уточнено",
        emotion: .calm
    ),

    // Специализированные ответы по услугам и оборудованию
    Step(
        id: "identity", title: "Кто звонит", group: "Ответ",
        text: "Меня зовут Дмитрий, представляю охранный холдинг «НЕВА». Помогаю оперативно подобрать КТС, охранную сигнализацию и сделать точный расчёт под ваш объект.",
        hints: "кто вы, вы робот, что за компания, откуда звоните",
        emotion: .confident
    ),
    Step(
        id: "services", title: "Варианты охраны", group: "Ответ",
        text: "Мы подключаем пультовую охранную сигнализацию, тревожную кнопку КТС, охранно-пожарную сигнализацию, видеонаблюдение, СКУД и физическую охрану на пост.",
        hints: "что предлагаете, чем занимаетесь, какие услуги, варианты",
        emotion: .confident
    ),
    Step(
        id: "panel", title: "Пультовая охрана", group: "Ответ",
        text: "При тревоге датчики за секунду передают сигнал на круглосуточный пульт, и ближайший экипаж ГБР немедленно выезжает на объект по согласованному регламенту.",
        hints: "как работает пульт, сигнализация, что при тревоге, пультовая охрана",
        emotion: .confident
    ),
    Step(
        id: "patrol", title: "Выезд группы (ГБР)", group: "Ответ",
        text: "У нас собственные мобильные экипажи ГБР, среднее время прибытия — от пяти до семи минут в зависимости от района и дорожной обстановки. Точный расчёт по вашему адресу проверит инженер.",
        hints: "сколько едет группа, как быстро приедет охрана, гбр, экипаж, наряд",
        emotion: .confident
    ),
    Step(
        id: "button", title: "Тревожная кнопка (КТС)", group: "Ответ",
        text: "Тревожная кнопка КТС бывает стационарной под кассой и переносной в виде брелока. Персонал нажимает её незаметно — экипаж ГБР выезжает моментально.",
        hints: "тревожная кнопка, кнопка вызова, ктс, тревожка, брелок",
        emotion: .confident
    ),
    Step(
        id: "camera", title: "Видеонаблюдение", group: "Ответ",
        text: "Ставим камеры с онлайн-доступом прямо с телефона и архивом записей в облаке или на регистраторе. Подбираем углы обзора под кассу, вход и торговый зал.",
        hints: "камера, видеонаблюдение, видео, смотреть с телефона",
        emotion: .confident
    ),
    Step(
        id: "post", title: "Пост охраны", group: "Ответ",
        text: "Для физической охраны подбираем лицензированных сотрудников под ваш график — дневной, суточный, контроль пропусков, обход территории и досмотр.",
        hints: "пост охраны, охранник, физическая охрана, на входе, пропуска",
        emotion: .confident
    ),
    Step(
        id: "install", title: "Монтаж и сроки", group: "Ответ",
        text: "Инженер приезжает на объект, намечает точки установки, а монтаж и подключение на пульт обычно занимают всего один день — без пыли и остановки вашей работы.",
        hints: "монтаж, как установить, как подключить, сроки установки",
        emotion: .confident
    ),
    Step(
        id: "kit", title: "Датчики и оборудование", group: "Ответ",
        text: "В базовый комплект входят контрольная панель, датчик открытия на входную дверь и датчики движения внутри. Есть беспроводные варианты — ремонт портить не придётся.",
        hints: "что входит в комплект, датчики, оборудование, беспроводные",
        emotion: .confident
    ),
    Step(
        id: "pets", title: "Животные", group: "Ответ",
        text: "Ставим специальные датчики с защитой от животных до двадцати пяти килограммов — ложных срабатываний на кошек и собак не будет.",
        hints: "кошка, собака, животные, питомец, ложные срабатывания",
        emotion: .friendly
    ),
    Step(
        id: "power", title: "Свет и связь", group: "Ответ",
        text: "Панель оснащена встроенным аккумулятором и двумя каналами связи — интернет плюс две сим-карты. Даже если выключат свет и перережут провод, охрана продолжит работать.",
        hints: "нет интернета, отключили свет, без электричества, аккумулятор",
        emotion: .confident
    ),
    Step(
        id: "agreement", title: "Договор и ответственность", group: "Ответ",
        text: "Работаем официально по договору с чётким временем реагирования и прописанной материальной ответственностью за охраняемое имущество.",
        hints: "договор, ответственность, гарантия, компенсация, ущерб, украдут",
        emotion: .confident
    ),
    Step(
        id: "region", title: "Зона обслуживания", group: "Ответ",
        text: "Мы работаем в Москве и области, Санкт-Петербурге и Южном округе. Проверю ближайший экипаж прямо по вашему адресу.",
        hints: "в каком городе, вы работаете в районе, зона выезда, адрес",
        emotion: .confident
    ),
    Step(
        id: "priceinfo", title: "Из чего складывается цена", group: "Ответ",
        text: "Стоимость делится на две части: оборудование с установкой — его можно взять в рассрочку или аренду — и понятная ежемесячная абонентская плата.",
        emotion: .confident
    ),
    Step(
        id: "existing", title: "Совместимость датчиков", group: "Ответ",
        text: "Если у вас уже стоят датчики и панель, в большинстве случаев мы бесплатно переподключим ваше оборудование на наш пульт за один день — покупать всё заново не нужно.",
        hints: "свое оборудование, можно оставить датчики, переподключить, переключиться",
        emotion: .confident
    ),

    // Уточнения и закрытия
    Step(
        id: "unknown", title: "Уточнить вопрос", group: "Уточнение",
        text: "Хороший вопрос, здесь лучше дать вам точный ответ инженера, чтобы не гадать. Запишу его в расчёт — подскажите, что ещё важно предусмотреть по вашему объекту?",
        emotion: .friendly
    ),
    Step(
        id: "ask", title: "Предложить расчёт", group: "Уточнение",
        text: "Давайте подберём точный вариант под ваш объект — наш специалист подготовит бесплатный расчёт за десять минут и перезвонит. Договорились?",
        emotion: .persuasive
    ),
    Step(
        id: "askmore", title: "Обсудить детали", group: "Уточнение",
        text: "Отлично, закреплю все ваши пожелания в заявке на расчёт и короткий обратный звонок специалиста — удобно?",
        emotion: .persuasive
    ),
    Step(
        id: "think", title: "Нужно подумать (1)", group: "Возражение",
        text: "Конечно, решение важное. Чтобы вам было проще взвесить плюсы, скажите честно — больше смущает цена, сроки монтажа или нужно обсудить с партнёром?",
        hints: "я подумаю, нужно подумать, сомневаюсь, надо обсудить с директором",
        emotion: .empathetic
    ),
    Step(
        id: "line", title: "Проверка линии", group: "Тест",
        text: "Здравствуйте! Это тестовый звонок компании «НЕВА». Если вы слышите меня чётко, связь и звук работают отлично. До свидания!",
        end: "Приветствие передано",
        emotion: .friendly
    ),
    Step(
        id: "retail", title: "Приветствие (Магазин)", group: "Начало",
        text: "Добрый день! Меня зовут Дмитрий, звоню из компании «НЕВА» по вопросу безопасности вашего магазина. Подскажите, как могу поговорить с руководителем или управляющим?",
        emotion: .friendly
    ),
    Step(
        id: "home", title: "Приветствие (Жильё)", group: "Начало",
        text: "Добрый день! Меня зовут Дмитрий, звоню из компании «НЕВА» по вопросу надёжной охраны вашего жилья. Удобно сейчас буквально минуту?",
        emotion: .friendly
    ),
    Step(
        id: "quote", title: "Защита входа", group: "Диалог",
        text: "Для старта лучше всего закрыть входную группу, поставить датчик движения и тревожную кнопку — это перекрывает девяносто процентов рисков. Подготовить такой расчёт с обратным звонком?",
        emotion: .persuasive
    ),
    Step(
        id: "goodbye", title: "Прощание", group: "Диалог",
        text: "Благодарю за уделённое время! Хорошего дня и всего доброго!",
        end: "Завершён клиентом",
        emotion: .calm
    ),
    Step(
        id: "budget", title: "Возражение: расходы (3)", group: "Возражение",
        text: "Давайте разделим установку и ежемесячный платёж — оборудование можно оформить в рассрочку или аренду, чтобы не вынимать сразу крупную сумму. Сделаю для вас такой эконом-расчёт?",
        emotion: .empathetic
    ),
    Step(
        id: "msk", title: "Москва и МО", group: "Ответ",
        text: "В Москве и Московской области пультовая охрана бизнеса стоит от четырёх тысяч пятисот рублей в месяц, включая круглосуточный выезд ГБР.",
        emotion: .confident
    ),
    Step(
        id: "spb", title: "Санкт-Петербург", group: "Ответ",
        text: "В Санкт-Петербурге пультовая охрана бизнеса стоит от трёх тысяч рублей в месяц с оперативным выездом экипажа ГБР.",
        emotion: .confident
    ),
    Step(
        id: "south", title: "Южный округ", group: "Ответ",
        text: "В Южном федеральном округе пультовая охрана бизнеса стоит от трёх тысяч пятисот рублей в месяц с выездом собственной группы реагирования.",
        emotion: .confident
    ),
    Step(
        id: "city", title: "Регион объекта", group: "Уточнение",
        text: "Чтобы назвать точную цену и время приезда группы, подскажите, в каком городе находится ваш объект?",
        emotion: .friendly
    ),
    Step(
        id: "outside", title: "Другой регион", group: "Ответ",
        text: "По этому городу инженер уточнит ближайший экипаж и подготовит индивидуальный тариф — закреплю запрос в расчёте.",
        emotion: .confident
    ),
    Step(
        id: "closing", title: "Заявка на расчёт", group: "Уточнение",
        text: "Отлично, заявку на расчёт и звонок специалиста я отметил! Есть ещё какие-то вопросы по охране, КТС или условиям?",
        emotion: .friendly
    ),
    Step(
        id: "thanks", title: "Завершение заявки", group: "Итог",
        text: "Спасибо большое за разговор! Специалист скоро с вами свяжется. Всего доброго!",
        end: "Нужен звонок",
        emotion: .friendly
    ),
    Step(
        id: "choice", title: "Приоритет", group: "Уточнение",
        text: "Подскажите, что для вас важнее всего при выборе охраны: минимальная цена, быстрый выезд ГБР или гарантия по договору?",
        emotion: .confident
    ),

    // ===== НОВЫЕ РЕПЛИКИ НЕВА 5.0: КТС / ОС / ОПС / СКУД / ЛПР / КП / МНОГОСТУПЕНЧАТОЕ УДЕРЖАНИЕ =====

    Step(
        id: "kts_os", title: "КТС + ОС (комплекс)", group: "Ответ",
        text: "Отлично! Комплекс «КТС плюс охранная сигнализация» — самый надёжный вариант: тревожная кнопка защищает персонал днём, а датчики ОС закрывают объект ночью. Подскажите примерно площадь и в каком вы городе?",
        hints: "ктс ос, ктс и ос, тревожная кнопка и сигнализация, комплекс ктс ос, нужна ктс и охранка",
        emotion: .energetic
    ),
    Step(
        id: "kts_only", title: "КТС (тревожная кнопка)", group: "Ответ",
        text: "Понял, нужна именно КТС — тревожная кнопка. Можем поставить стационарную под кассу или переносной брелок, экипаж ГБР выезжает сразу по нажатию. Уточните ваш город и тип объекта?",
        hints: "ктс, нужна ктс, тревожная кнопка, кнопка ктс, тревожка",
        emotion: .confident
    ),
    Step(
        id: "os_only", title: "ОС (охранная сигнализация)", group: "Ответ",
        text: "Понял, нужна охранная сигнализация ОС. Поставим датчики на вход и внутри помещения с круглосуточным выводом на пульт. Подскажите ваш город и примерную площадь?",
        hints: "ос, нужна ос, охранная сигнализация, охранка, сигналка",
        emotion: .confident
    ),
    Step(
        id: "ops_fire", title: "ОПС (пожарная + охранная)", group: "Ответ",
        text: "Да, охранно-пожарную сигнализацию ОПС мы также проектируем, монтируем и обслуживаем по требованиям МЧС с выводом на пульт. Подскажите площадь и город объекта?",
        hints: "опс, пожарная сигнализация, охранно пожарная, пожарка, мчс, дымовые датчики",
        emotion: .confident
    ),
    Step(
        id: "skud", title: "СКУД (контроль доступа)", group: "Ответ",
        text: "По СКУД подбираем электромагнитные замки, считыватели карт, домофоны и турникеты — всё объединяем с охраной. На сколько дверей нужен контроль доступа?",
        hints: "скуд, контроль доступа, турникет, магнитный замок, домофон, пропускная",
        emotion: .confident
    ),
    Step(
        id: "messenger", title: "КП в WhatsApp / Telegram", group: "Уточнение",
        text: "Конечно! Отправим короткое коммерческое предложение с ценами и схемой защиты прямо в WhatsApp или Telegram на этот номер, без навязчивых звонков. Уточните только город и что именно нужно — КТС, ОС или камеры?",
        hints: "скиньте кп, отправьте на ватсап, в телеграм, на почту, пришлите прайс, коммерческое предложение",
        emotion: .persuasive
    ),
    Step(
        id: "lpr_gatekeeper", title: "Выход на руководителя (ЛПР)", group: "Диалог",
        text: "Вопрос напрямую касается безопасности вашего объекта и выгодных условий подключения КТС и охраны — нужно буквально две минуты с руководителем. Подскажите, как к нему обращаться и когда его лучше застать?",
        hints: "я не руководитель, директора нет, я секретарь, а по какому вопросу, оставьте информацию, я передам",
        emotion: .confident
    ),

    // Удержание клиента при «Нет / не надо / не интересно» (4 ступени)
    Step(
        id: "hold_soft", title: "Удержание 1 · Снятие давления", group: "Удержание",
        text: "Понимаю вас, не хочу навязываться. Скажите буквально в двух словах — вопрос охраны уже полностью закрыт другой компанией, или просто сейчас не хотите тратить время на звонок?",
        emotion: .empathetic
    ),
    Step(
        id: "hold_value", title: "Удержание 2 · Выгода + КП (50/50)", group: "Удержание",
        text: "Слышу вас. Многие владельцы сначала так же говорят, пока не видят цифры: надёжная охрана с КТС выходит дешевле чашки кофе в день, а один инцидент обходится в сотни тысяч. Давайте просто скину расчёт в мессенджер для сравнения — без обязательств?",
        emotion: .persuasive
    ),
    Step(
        id: "hold_audit", title: "Удержание 3 · Бесплатный аудит (Агрессивный)", group: "Удержание",
        text: "Подождите буквально секунду — мы можем сделать для вас бесплатный выезд инженера и проверку уязвимых мест объекта, даже если вы решите остаться у текущей охраны или подключиться позже. Это ни к чему не обязывает. Зафиксировать бесплатный аудит?",
        emotion: .energetic
    ),
    Step(
        id: "hold_last", title: "Удержание 4 · Финальный якорь (Агрессивный)", group: "Удержание",
        text: "Хорошо, не давлю. Условия и задачи у бизнеса меняются каждый месяц — давайте я просто закреплю за вашим номером льготный расчёт на будущее и аккуратно наберу через пару недель. Удобно?",
        emotion: .calm
    ),

    // Усиленная отработка «Дорого»
    Step(
        id: "price_roi", title: "Дорого (2) · Цена риска", group: "Возражение",
        text: "Смотрите, если разбить абонплату по дням, получается всего около ста — ста пятидесяти рублей в сутки. Одна разбитая дверь или кража товара перекрывает годы охраны. Давайте я посчитаю минимальный базовый комплект — сравните цифры?",
        emotion: .energetic
    ),
    Step(
        id: "price_promo", title: "Дорого (4) · Льготный вход", group: "Возражение",
        text: "У нас как раз сейчас можно зайти с бесплатным подключением или рассрочкой на оборудование без переплат — стартовые вложения будут минимальными. Закрепить за вами именно льготный расчёт?",
        emotion: .persuasive
    ),

    // Усиленная отработка «Уже есть охрана»
    Step(
        id: "other_switch", title: "Уже есть охрана (2) · Переключение", group: "Возражение",
        text: "Вам не придётся всё демонтировать и покупать заново — мы бесплатно переподключаем ваши действующие датчики на наш пульт за один день, и часто абонплата выходит ниже текущей. Давайте сверим тарифы — ничем не рискуете?",
        emotion: .persuasive
    ),
    Step(
        id: "other_backup", title: "Уже есть охрана (3) · Запасной расчёт", group: "Возражение",
        text: "Даже если менять прямо сейчас не планируете — давайте скину вам наш альтернативный расчёт как запасной вариант. С ним на руках вы как минимум сможете выбить скидку у своего текущего ЧОПа. Отправить?",
        emotion: .energetic
    ),

    // Усиленная отработка «Подумаю»
    Step(
        id: "think_real", title: "Подумать (2) · Два варианта в цифрах", group: "Возражение",
        text: "Понимаю, на слух решение не принимают. Удобнее думать, когда перед глазами реальные цифры — давайте инженер подготовит два коротких варианта: «Базовый» и «Оптимальный» — и скинет вам?",
        emotion: .persuasive
    ),
    Step(
        id: "think_kp", title: "Подумать (3) · Фиксация слота", group: "Возражение",
        text: "Отлично, тогда я прямо сейчас закреплю расчёт за вашим номером, а специалист перезвонит завтра ровно на две минуты ответить на вопросы. Утром или после обеда удобнее?",
        emotion: .energetic
    ),

    // Усиленная отработка «Занят / нет времени»
    Step(
        id: "later_short", title: "Занят (2) · КП в мессенджер", group: "Возражение",
        text: "Хорошо, не отвлекаю — сделаем проще: я отмечу ваш номер, скинем короткое КП в мессенджер, а вы посмотрите в спокойной обстановке. На этот номер удобно отправить?",
        emotion: .persuasive
    ),
]

public func findStep(_ id: String) -> Step? {
    defaultScenario.first { $0.id == id }
}

// MARK: - Russian Security ASR Phonetic Normalizer
// Fixes common Vosk / telephone 8kHz phonetic mishearings of security abbreviations (КТС, ОС, ОПС, ГБР, КП, СКУД).

public func normalizeSecurityASR(_ raw: String) -> String {
    var s = " " + norm(raw) + " "
    let replacements: [(String, String)] = [
        // КТС (тревожная кнопка)
        (" ка тэ эс ", " ктс тревожная кнопка "),
        (" кэ тэ эс ", " ктс тревожная кнопка "),
        (" к т с ", " ктс тревожная кнопка "),
        (" катээс ", " ктс тревожная кнопка "),
        (" кэтээс ", " ктс тревожная кнопка "),
        (" катс ", " ктс тревожная кнопка "),
        (" кэтс ", " ктс тревожная кнопка "),
        (" ктс ", " ктс тревожная кнопка "),
        (" тревожк", " ктс тревожк"),
        // ОПС (охранно-пожарная сигнализация)
        (" о пэ эс ", " опс пожарная сигнализация "),
        (" о п с ", " опс пожарная сигнализация "),
        (" опээс ", " опс пожарная сигнализация "),
        (" опс ", " опс пожарная сигнализация "),
        (" пожарк", " опс пожарк"),
        // ОС (охранная сигнализация) — аккуратно, чтобы не трогать обычные слова
        (" ктс тревожная кнопка ос ", " ктс ос "),
        (" ктс тревожная кнопка о эс ", " ктс ос "),
        (" ктс тревожная кнопка о с ", " ктс ос "),
        (" ктс тревожная кнопка оэс ", " ктс ос "),
        (" о эс ", " ос охранная сигнализация "),
        (" оэс ", " ос охранная сигнализация "),
        (" о с ", " ос охранная сигнализация "),
        (" ос ", " ос охранная сигнализация "),
        (" охранк", " ос охранк"),
        (" сигналк", " ос сигналк"),
        // ГБР
        (" гэ бэ эр ", " гбр группа реагирования "),
        (" г б р ", " гбр группа реагирования "),
        (" гэбээр ", " гбр группа реагирования "),
        (" гбр ", " гбр группа реагирования "),
        // СКУД
        (" с к у д ", " скуд контроль доступа "),
        (" с куд ", " скуд контроль доступа "),
        (" скуд ", " скуд контроль доступа "),
        // КП / Мессенджеры
        (" ка пэ ", " кп коммерческое предложение "),
        (" кэ пэ ", " кп коммерческое предложение "),
        (" к п ", " кп коммерческое предложение "),
        (" кп ", " кп коммерческое предложение "),
        (" ватсап", " мессенджер ватсап"),
        (" воцап", " мессенджер ватсап"),
        (" вацап", " мессенджер ватсап"),
        (" вотсап", " мессенджер ватсап"),
        (" whatsapp", " мессенджер ватсап"),
        (" телеграм", " мессенджер телеграм"),
        (" телегу", " мессенджер телеграм"),
        (" тг ", " мессенджер телеграм "),
        (" telegram", " мессенджер телеграм"),
    ]
    for (from, to) in replacements {
        s = s.replacingOccurrences(of: from, with: to)
    }
    return s.trimmingCharacters(in: .whitespaces)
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

public func matchTopic(_ input: String, examples: [String: String], learnedPairs: [LearnedPair] = []) -> String {
    let a = trigramFeatures(input)
    guard a.count >= 3 else { return "" }
    var best = 0.44
    var bestID = ""

    func evaluate(phrase: String, stepID: String) {
        let b = trigramFeatures(phrase)
        guard b.count >= 3 else { return }
        var overlap = 0
        for k in b where a.contains(k) { overlap += 1 }
        let score = Double(overlap) / sqrt(Double(a.count * b.count))
        if score > best {
            best = score
            bestID = stepID
        }
    }

    // Prioritize learned pairs from the user's own uploaded calls
    for pair in learnedPairs where !pair.stepID.isEmpty && !pair.clientPhrase.isEmpty {
        evaluate(phrase: pair.clientPhrase, stepID: pair.stepID)
    }

    for s in defaultScenario where s.group == "Ответ" || s.group == "Возражение" || s.id == "messenger" || s.id == "lpr_gatekeeper" {
        let combined = s.hints + "," + (examples[s.id] ?? "")
        for ex in combined.split(separator: ",") {
            evaluate(phrase: String(ex), stepID: s.id)
        }
    }
    return bestID
}

public func matchService(_ has: ([String]) -> Bool) -> String {
    // Check explicit security systems FIRST (КТС + ОС, ОПС, СКУД, КТС, ОС)
    let wantsKTS = has(["ктс", "тревожная кнопка", "тревожную кнопку", "тревожной кнопк", "тревожк", "кнопку вызова", "кнопк", "вызвать помощь", "подать сигнал"])
    let wantsOS = has(["ос ", "охранная сигнализация", "охранную сигнализацию", "охранной сигнализац", "охранк", "сигналк", "сигнализацию", "сигнализация"]) && !has(["уже", "есть сигнал", "стоит сигнал", "уже подключ"])
    if wantsKTS && wantsOS { return "kts_os" }
    if has(["опс", "пожарн", "пожарк", "мчс", "дымов"]) { return "ops_fire" }
    if has(["скуд", "контроль доступа", "турникет", "магнитный замок", "домофон", "пропускн"]) { return "skud" }
    if has(["ктс", "тревожк"]) { return "kts_only" }
    if has(["ос ", "охранная сигнализация", "охранную сигнализацию", "охранк", "сигналк"]) && !has(["уже", "есть сигнал", "стоит сигнал"]) { return "os_only" }
    if has(["кто вы", "кто это", "кто звон", "вы робот", "ты робот", "что за компан", "вы человек", "вы бот", "автоответчик ли"]) { return "identity" }
    if has(["выезд", "приед", "приез", "прибы", "добере", "реагир", "группа", "экипаж", "гбр", "наряд"]) { return "patrol" }
    if has(["кот ", "кошк", "собак", "животн", "питом", "лабрадор"]) { return "pets" }
    if has(["электр", "свет ", "питани", "связь", "интернет", "аккумулят"]) { return "power" }
    if has(["камер", "видео", "запис", "видеть", "наблюд"]) { return "camera" }
    if wantsKTS { return "button" }
    if has(["охранник", "физическ", "на пост", "пост ", "пропуск", "на входе"]) { return "post" }
    if has(["возмещ", "компенс", "договор", "ответствен", "ущерб", "гарант", "украд"]) { return "agreement" }
    if has(["город", "район", "област", "работаете в", "адрес", "регион"]) { return "region" }
    if has(["свои датч", "свое оборуд", "не менять", "уже есть оборуд", "оставить датч", "переподключ", "переключ"]) { return "existing" }
    if has(["сколько сто", "стоимость", "цена", "цену", "тариф", "в месяц", "прайс"]) { return "priceinfo" }
    if has(["установ", "монтаж", "подключить", "подключение", "поставить"]) { return "install" }
    if has(["датчик", "комплект", "оборудован", "защитить вход", "двер", "окна"]) { return "kit" }
    if has(["пульт", "при тревог", "как работает", "срабаты", "проник", "сигнализац"]) && !has(["уже", "есть сигнал", "стоит сигнал"]) { return "panel" }
    if has(["предлага", "услуги", "занимаетесь", "варианты", "какая охран"]) { return "services" }
    return ""
}

public func canAgree(_ id: String) -> Bool {
    let agreeSteps: Set<String> = [
        "ask", "askmore", "budget", "quote", "messenger",
        "hold_value", "hold_audit", "hold_last",
        "price_roi", "price_promo", "other_switch", "other_backup",
        "think_real", "think_kp", "later_short",
    ]
    return agreeSteps.contains(id)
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
        "hold_soft", "hold_value", "hold_audit", "hold_last",
        "price_roi", "price_promo", "other_switch", "other_backup",
        "think_real", "think_kp", "later_short", "messenger", "lpr_gatekeeper",
    ]
    return allowed.contains(to)
}

public struct Rules: Sendable {
    public var words: [String: String]
    public var routes: [String: String]
    public var learnedPairs: [LearnedPair]
    public var delay: Int
    public var city: String
    public var script: String
    public var style: Int // 0 = Мягкий, 1 = Баланс 50/50, 2 = Агрессивный дожим

    public init(
        words: [String: String] = [:],
        routes: [String: String] = [:],
        learnedPairs: [LearnedPair] = [],
        delay: Int = 350,
        city: String = "",
        script: String = "hello",
        style: Int = 1
    ) {
        self.words = words
        self.routes = routes
        self.learnedPairs = learnedPairs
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
            if src == "lpr_gatekeeper" { return "ask" }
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

    /// Retention ladder for "нет / не надо / не интересно" according to sales mode:
    /// - Style 0 (Мягкий): 1 hold attempt (hold_soft) -> then decline
    /// - Style 1 (Баланс 50/50): 2 hold attempts (hold_soft -> hold_value) -> then decline
    /// - Style 2 (Агрессивный): 4 hold attempts (hold_soft -> hold_value -> hold_audit -> hold_last) -> then decline
    private func nextRetentionStep(for flow: inout Flow) -> String {
        flow.declineCount += 1
        let maxAttempts = (style == 0) ? 1 : (style == 1 ? 2 : 4)
        if flow.declineCount > maxAttempts {
            return "decline"
        }
        switch flow.declineCount {
        case 1: return "hold_soft"
        case 2: return "hold_value"
        case 3: return "hold_audit"
        default: return "hold_last"
        }
    }

    public func next(
        flow inputFlow: Flow,
        input: String,
        semanticMatch: ((String, [String: String]) -> String)? = nil
    ) -> (Flow, Step) {
        var f = inputFlow
        let extra = words
        let normalizedInput = normalizeSecurityASR(input)
        let text = " " + normalizedInput + " "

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

            // 1. Explicit stop-list / opt-out ALWAYS takes immediate priority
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

            // 2. If already agreed and client says goodbye/thanks/no more questions -> warm finish as lead
            if f.agreed && has(["до свид", "до встреч", "пока ", "спасибо", "всего добр", "нет ", "все ", "хватит", "больше нет", "до связи"]) {
                return "thanks"
            }

            // 3. Extract object & region early so context is never lost
            if has(["квартир", "апартамент", "студи"]) {
                f.object = "Квартира"
            } else if has(["магазин", "склад", "офис", "бизнес", "кафе", "салон", "торгов", "ресторан", "аптек", "павильон", "цех", "барбер"]) {
                f.object = "Бизнес"
            } else if has(["дом ", "дома ", "доме ", "коттедж", "дач", "таунхаус"]) {
                f.object = "Дом"
            }
            let reg = regionOf(normalizedInput)
            if !reg.isEmpty {
                f.region = reg
            }

            if f.turns >= 34 {
                return f.agreed ? "thanks" : "finish"
            }

            // 4. Request to send КП / WhatsApp / Telegram / Email -> positive progression!
            if has(["мессенджер", "ватсап", "телеграм", "коммерческое предложение", "скиньте кп", "пришлите кп", "отправьте кп", "на почту", "пришлите прайс", "скиньте прайс", "скиньте расч", "напишите в"]) {
                f.kpRequested = true
                if !f.topics.contains("КП в мессенджер") && f.topics.count < 8 {
                    f.topics.append("КП в мессенджер")
                }
                if !f.object.isEmpty && !f.region.isEmpty {
                    f.agreed = true
                    return "closing"
                }
                return "messenger"
            }

            // 5. Explicit product requests (КТС, ОС, ОПС, СКУД) — MUST be checked BEFORE generic declines!
            let directProduct = matchService(has)
            if directProduct == "kts_os" || directProduct == "kts_only" || directProduct == "os_only" || directProduct == "ops_fire" || directProduct == "skud" {
                if let title = findStep(directProduct)?.title {
                    f.serviceRequested = title
                    if !f.topics.contains(title) && f.topics.count < 8 {
                        f.topics.append(title)
                    }
                }
                if f.agreed {
                    f.part = directProduct
                    return "closing"
                }
                return directProduct
            }

            // 6. Gatekeeper / Secretary handling ("а по какому вопросу / директора нет / я секретарь")
            if !f.lprPassed && has(["я не руковод", "не директор", "директора нет", "руководителя нет", "управляющего нет", "он занят", "она занята", "на совещан", "я секретарь", "я администратор", "а по какому вопросу", "что ему передать", "что передать", "можете сказать мне"]) {
                f.lprPassed = true
                return "lpr_gatekeeper"
            }
            if has(["я руководитель", "я директор", "я управляющ", "я собственник", "я владелец", "слушаю вас", "говорите мне", "это я"]) && prev == "hello" {
                f.lprPassed = true
                return "object"
            }

            // 7. Direct callback request or specific callback time
            if has(["перезвоните", "позвоните завтра", "позвоните в ", "позвоните после", "пусть позвон", "пусть перезвон", "свяжите", "позовите", "соедините", "хочу поговорить с", "дайте оператора", "жду звонка"])
                || ((prev == "later" || prev == "later_short" || prev == "think_kp" || prev == "lpr_gatekeeper")
                    && has(["завтра", "вечером", "утром", "днем", "после ", "через ", "сегодня", "понедельник", "вторник", "среду", "четверг", "пятницу"]))
                || exact("lead")
            {
                if has(["сегодня", "завтра", "утром", "днем", "вечер", "после ", "через ", "позже", "в ", "понедельник", "вторник", "среду", "четверг", "пятницу"]) {
                    f.when = short(norm(input), 100)
                }
                f.later = f.later || !f.when.isEmpty || has(["позже", "завтра", "потом"])
                return "lead"
            }

            // 8. "Уже есть охрана" — Multi-stage escalation
            if has(["уже стоит", "стоит сигнализ", "уже подключ", "уже есть охран", "уже охран", "есть охран", "под охран", "другая компан", "другой чоп", "другая фирм", "уже польз", "уже работаем", "есть сигнализ", "уже заключ", "уже есть"]) || exact("other") {
                f.otherCount += 1
                if !f.topics.contains("Уже есть охрана") && f.topics.count < 8 {
                    f.topics.append("Уже есть охрана")
                }
                if f.otherCount == 1 { return "other" }
                if f.otherCount == 2 || style < 2 { return "other_switch" }
                return "other_backup"
            }

            // 9. "Подумаю / надо посоветоваться" — Multi-stage escalation
            if has(["подума", "сомнева", "надо подум", "посовету", "с директор", "с партнер", "с женой", "с мужем"]) || exact("think") {
                f.thinkCount += 1
                if !f.topics.contains("Нужно подумать") && f.topics.count < 8 {
                    f.topics.append("Нужно подумать")
                }
                if f.thinkCount == 1 { return "think" }
                if f.thinkCount == 2 || style < 2 { return "think_real" }
                return "think_kp"
            }

            // 10. "Дорого / нет бюджета" — Multi-stage escalation (price -> price_roi -> budget -> price_promo)
            if has(["дорог", "не потян", "не по карман", "дороже", "дешев", "бюджет", "денег", "накладно", "нет денег"]) && !has(["сколько стоит"]) {
                f.priceCount += 1
                if !f.topics.contains("Вопрос о цене") && f.topics.count < 8 {
                    f.topics.append("Вопрос о цене")
                }
                if style == 2 && f.priceCount == 1 { return "price_roi" }
                switch f.priceCount {
                case 1: return "price"
                case 2: return "price_roi"
                case 3: return "budget"
                default: return "price_promo"
                }
            }

            // 11. Client says goodbye before agreeing -> in Aggressive mode, 1 quick hook if no retention yet!
            if has(["до свид", "всего добр", "до встреч", "пока ", "прощай", "всего хорош", "заканчива", "до связи"]) {
                if style == 2 && f.declineCount == 0 && prev != "hold_last" {
                    return nextRetentionStep(for: &f)
                }
                return "goodbye"
            }

            // 12. Service & Pricing questions + Trigram/Learned/RuBERT matching
            if !has(["неудоб", "нет времен", "не могу", "не сейчас", "занят", "за рул", "не удоб", "перезвон", "соедините", "оператор", "позовите", "нет спасибо", "не уверен", "не надо", "не нужно", "не интерес"]) {
                var x = directProduct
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
                    x = matchTopic(normalizedInput, examples: extra, learnedPairs: learnedPairs)
                    if x.isEmpty, let matcher = semanticMatch {
                        x = matcher(text, extra)
                    }
                    switch x {
                    case "kts_os", "kts_only", "os_only", "ops_fire", "skud", "messenger", "lpr_gatekeeper":
                        return x
                    case "think":
                        f.thinkCount += 1
                        return f.thinkCount == 1 ? "think" : "think_real"
                    case "price":
                        f.priceCount += 1
                        return f.priceCount == 1 ? "price" : "price_roi"
                    case "later":
                        f.laterCount += 1
                        return f.laterCount == 1 ? "later" : "later_short"
                    case "other":
                        f.otherCount += 1
                        return f.otherCount == 1 ? "other" : "other_switch"
                    default:
                        break
                    }
                }
                if !x.isEmpty {
                    f.part = x
                    if f.topics.count < 8, let st = findStep(x), !f.topics.contains(st.title) {
                        f.topics.append(st.title)
                    }
                    if f.agreed { return "closing" }
                    if f.object.isEmpty && prev != "object" { return "object" }
                    if prev == "ask" { return "askmore" }
                    return "ask"
                }
            }

            // 13. "Нет времени / занят / неудобно" — Multi-stage escalation
            if has(["неудоб", "не удоб", "нет времен", "занят", "за рул", "не могу", "не сейчас", "позвоните позже", "звоните позже", "в другой раз", "некогда", "не вовремя"]) || exact("later") {
                f.later = true
                f.laterCount += 1
                if f.laterCount == 1 { return "later" }
                return "later_short"
            }

            // 14. SOFT / HARD REFUSALS ("нет / не надо / не интересно / не нужно") -> RETENTION ENGINE (удержание!)
            if (has([
                "не интерес", "неинтерес", "не нуж", "не над", "не хоч", "не буду",
                "не акту", "неакту", "отказ", "не устраив", "не звонок", "не соглас",
                "не планир", "не готов", "не рассматри", "нет спасибо", "нет не", "спасибо не",
            ]) && !has(["нет не удоб"])) || has(["нет "]) || text.trimmingCharacters(in: .whitespaces) == "не" || exact("decline") {
                return nextRetentionStep(for: &f)
            }

            // 15. General pricing words
            if has(["стоим", "цен", "сколько", "стоит", "рубл", "почем", "прайс", "тариф", "платить", "расцен"]) || exact("price") {
                f.priceCount += 1
                return f.priceCount == 1 ? "price" : "price_roi"
            }

            // 16. Open questions
            if has(["как ", "почему ", "когда ", "можно ли", "зачем ", "что ", "где ", "какие ", "а если", "сколько времени"]) {
                return "unknown"
            }

            // 17. Unclear / low confidence
            if input.contains("[unk]") || has(["может быть", "не уверен", "пока думаю", "что значит"]) {
                return "retry"
            }

            // 18. Object named without other trigger
            if !f.object.isEmpty && (prev == "hello" || prev == "object" || prev == "kts_os" || prev == "kts_only" || prev == "os_only" || prev == "ops_fire" || prev == "skud" || prev == "messenger" || prev == "hold_soft") {
                if !f.serviceRequested.isEmpty || f.kpRequested {
                    return "ask"
                }
                return "offer"
            }
            if exact("offer") {
                f.object = "Другое"
                return "offer"
            }

            // 19. Positive agreement ("да / конечно / давайте / хорошо / удобно / слушаю")
            if has(["да ", "ага ", "угу ", "конечно", "давай", "хорошо", "удобно", "можно", "хочу", "интересно", "соглас", "ладно", "готов", "верно", "слушаю", "говорите", "нормально", "окей", "ок ", "отправляйте", "скидывайте", "присылайте"]) {
                if prev != "hello" && prev != "object" && prev != "lpr_gatekeeper" {
                    if has(["да ", "ага ", "угу ", "конечно", "давай", "хорошо", "хочу", "соглас", "ладно", "готов", "окей", "ок ", "можно ", "отправляйте", "скидывайте", "присылайте"]) {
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
            // Even on repeated silence, only finish — never silently drop real product answers
            id = "finish"
        }
        if f.agreed && id == "finish" { id = "thanks" }
        f.turns += 1
        if id == "retry" {
            f.repeated = true
        } else {
            f.last = id
            f.repeated = false
        }
        if id == "later" || id == "later_short" { f.later = true }
        return (f, findStep(id) ?? defaultScenario[0])
    }
}
