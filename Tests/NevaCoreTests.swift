import Foundation

func expect(_ condition: Bool, _ msg: String = "", file: String = #file, line: Int = #line) {
    if !condition {
        fputs("FAIL \(file):\(line): \(msg)\n", stderr)
        exit(1)
    }
}

final class NoopSpeechPair: SpeechRecognizerPair {
    func feedExact(_ samples: [Int16]) throws -> String { "" }
    func feedFree(_ samples: [Int16]) throws -> String { "" }
    func finishExact() -> String { "" }
    func finishFree() -> String { "" }
}

func testDecisionsAndRegions() {
    let rules = Rules(style: 1) // Default: Баланс 50/50
    let cases: [(String, String)] = [
        // Immediate opt-out ALWAYS goes to block
        ("Больше не звоните, да?", "block"),
        ("Вы ошиблись номером", "block"),
        ("Я не оставляла заявку", "block"),
        ("Не надо мне звонить!", "block"),
        ("больше не перезванивайте", "block"),
        // Security products & ASR phonetic variants NEVER drop to finish/decline
        ("Мне нужно КТС ОС", "kts_os"),
        ("мне нужно ка тэ эс о эс", "kts_os"),
        ("нужна тревожка и охранка", "kts_os"),
        ("Мне нужна КТС", "kts_only"),
        ("Нужна охранная сигнализация ОС", "os_only"),
        ("Нужна ОПС по требованиям МЧС", "ops_fire"),
        ("Нужен СКУД на две двери", "skud"),
        ("Скиньте КП в ватсап", "messenger"),
        ("Директора нет, я секретарь", "lpr_gatekeeper"),
        ("Да, я руководитель", "object"),
        // Soft refusals trigger Retention (hold_soft), NOT immediate decline
        ("Не хочу", "hold_soft"),
        ("Нет, спасибо", "hold_soft"),
        ("Нет, не надо", "hold_soft"),
        ("Мне не интересно", "hold_soft"),
        // Standard objections & intents
        ("давайте, но у меня уже стоит сигнализация", "other"),
        ("Сколько стоит?", "city"),
        ("Нет времени", "later"),
        ("дороговато", "price"),
        ("Подумаю", "think"),
        ("у нас магазин", "offer"),
        ("хочу поговорить с человеком", "lead"),
        ("Сейчас неудобно", "later"),
        ("дом", "offer"),
        ("Просто интересуюсь", "retry"),
    ]
    for (word, want) in cases {
        let (_, s) = rules.next(flow: Flow(last: "hello"), input: word)
        expect(s.id == want, "'\(word)' => \(s.id), expected \(want)")
    }

    // 3-Mode Retention Engine ("Нет / не надо / не интересно")
    // Soft mode (style 0): 1 hold attempt -> decline
    do {
        let softRules = Rules(style: 0)
        var f = Flow(last: "hello")
        var s: Step
        (f, s) = softRules.next(flow: f, input: "Нет, не надо")
        expect(s.id == "hold_soft", "soft 1st refusal => \(s.id)")
        (f, s) = softRules.next(flow: f, input: "Нет, не интересно")
        expect(s.id == "decline", "soft 2nd refusal => \(s.id)")
    }

    // 50/50 mode (style 1): 2 hold attempts -> decline
    do {
        let midRules = Rules(style: 1)
        var f = Flow(last: "hello")
        var s: Step
        (f, s) = midRules.next(flow: f, input: "Нет, не надо")
        expect(s.id == "hold_soft", "50/50 1st refusal => \(s.id)")
        (f, s) = midRules.next(flow: f, input: "Не нужно")
        expect(s.id == "hold_value", "50/50 2nd refusal => \(s.id)")
        // If client agrees on 2nd hold -> converts into lead (closing)!
        let (fYes, sYes) = midRules.next(flow: f, input: "Да, давайте скиньте")
        expect(sYes.id == "closing" && fYes.agreed, "50/50 conversion from hold_value => \(sYes.id)")
        // If client refuses a 3rd time -> polite decline
        (f, s) = midRules.next(flow: f, input: "Нет, спасибо")
        expect(s.id == "decline", "50/50 3rd refusal => \(s.id)")
    }

    // Aggressive mode (style 2): 4 hold attempts -> decline
    do {
        let aggRules = Rules(style: 2)
        var f = Flow(last: "hello")
        for want in ["hold_soft", "hold_value", "hold_audit", "hold_last", "decline"] {
            let s: Step
            (f, s) = aggRules.next(flow: f, input: "Нет, не надо")
            expect(s.id == want, "aggressive hold chain => \(s.id), expected \(want)")
        }
    }

    // Multi-stage objections: дорого / уже есть охрана / подумаю / занят
    do {
        let mid = Rules(style: 1)
        var fp = Flow(last: "offer")
        for want in ["price", "price_roi", "budget", "price_promo"] {
            let s: Step
            (fp, s) = mid.next(flow: fp, input: "Это слишком дорого")
            expect(s.id == want, "price ladder => \(s.id), expected \(want)")
        }

        let agg = Rules(style: 2)
        var fo = Flow(last: "hello")
        for want in ["other", "other_switch", "other_backup"] {
            let s: Step
            (fo, s) = agg.next(flow: fo, input: "У нас уже есть охрана")
            expect(s.id == want, "other ladder => \(s.id), expected \(want)")
        }

        var ft = Flow(last: "ask")
        for want in ["think", "think_real", "think_kp"] {
            let s: Step
            (ft, s) = agg.next(flow: ft, input: "Я подумаю")
            expect(s.id == want, "think ladder => \(s.id), expected \(want)")
        }

        var fl = Flow(last: "hello")
        for want in ["later", "later_short"] {
            let s: Step
            (fl, s) = agg.next(flow: fl, input: "Сейчас занят")
            expect(s.id == want, "later ladder => \(s.id), expected \(want)")
        }
    }

    // Full KТС + ОС dialog flow -> Moscow pricing -> lead
    do {
        var f = Flow()
        for (input, want) in [
            ("", "hello"),
            ("Мне нужно КТС ОС", "kts_os"),
            ("Москва, магазин", "ask"),
            ("Да, давайте расчёт", "closing"),
            ("Спасибо, до свидания", "thanks"),
        ] {
            let st: Step
            (f, st) = rules.next(flow: f, input: input)
            expect(st.id == want, "kts_os chain '\(input)' => \(st.id), expected \(want)")
        }
        expect(f.object == "Бизнес" && f.region == "msk" && f.agreed, "kts_os context lost")
    }

    var f = Flow()
    for (input, want) in [("", "hello"), ("да", "object"), ("квартиру", "offer"), ("дорого", "price"), ("", "retry"), ("да, давайте", "ask"), ("да", "closing")] {
        let st: Step
        (f, st) = rules.next(flow: f, input: input)
        expect(st.id == want, "chain '\(input)' => \(st.id), expected \(want)")
    }
    expect(f.object == "Квартира", "lost object")

    let (_, sRetry) = rules.next(flow: Flow(last: "price", repeated: true), input: "")
    expect(sRetry.id == "finish", "silence loop")

    let optRules = Rules(words: ["lead": "звоните"])
    let (_, sOpt) = optRules.next(flow: Flow(last: "price"), input: "не звоните")
    expect(sOpt.id == "block", "opt-out priority")

    // Regions & service questions
    for (query, wantPart) in [
        ("сколько стоит бизнес в москве", "msk"),
        ("сколько стоит в Петербурге", "spb"),
        ("сколько стоит в юфо", "south"),
        ("Как быстро приедет группа", "patrol"),
        ("У меня есть кошка", "pets"),
        ("будет работать без электричества", "power"),
    ] {
        let (rf, _) = rules.next(flow: Flow(last: "hello"), input: query)
        expect(rf.part == wantPart, "query '\(query)' part=\(rf.part) expected \(wantPart)")
    }

    var f2 = Flow()
    for (input, want) in [("", "hello"), ("да", "object"), ("офис", "offer"), ("сколько стоит", "city"), ("в Москве", "ask"), ("да", "closing"), ("до свидания", "thanks")] {
        let st: Step
        (f2, st) = rules.next(flow: f2, input: input)
        expect(st.id == want, "region flow '\(input)' => \(st.id), expected \(want)")
    }
    print("✓ testDecisionsAndRegions passed (62 steps, КТС/ОС, 3-mode retention, multi-stage objections)")
}

func testPhoneAndSIPConfig() {
    let phoneCases: [String: String] = [
        "+7 (900) 000–00–00": "79000000000",
        "8 (900) 000-00-00": "79000000000",
        "900 000 00 00": "79000000000",
        "74950000000": "74950000000",
        "112": "",
        "89000000000\r\nX": "",
        "89000000000@outside": "",
        "192.168.3.4": "",
    ]
    for (raw, want) in phoneCases {
        let got = normalizePhone(raw)
        expect(got == want, "phone '\(raw)' => '\(got)', expected '\(want)'")
    }

    var c = SIPConfig(server: "", login: "sip:tester@example.com", password: "abc", prefix: "7", port: 5060, timeout: 30)
    do {
        try c.validate()
        expect(c.server == "example.com" && c.login == "tester", "SIP URI extraction failed")
    } catch {
        expect(false, "valid SIP config rejected: \(error)")
    }

    c.login = "bad\nlogin"
    var failed = false
    do { try c.validate() } catch { failed = true }
    expect(failed, "unsafe login accepted")
    print("✓ testPhoneAndSIPConfig passed")
}

func testBookXLSXBranchesLearningAndVoices() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("neva-test-\(UUID().uuidString)", isDirectory: true)
    let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
    let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let store = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    expect(store.speaker() == "dmitri", "default speaker should be dmitri")
    expect(defaultScenario.count == 62, "expected 62 scenario steps, got \(defaultScenario.count)")
    expect(!defaultScenario[0].text.lowercased().contains("робот") && !defaultScenario[0].text.lowercased().contains("помощник"),
           "opening greeting must not mention AI/assistant")

    // Check unrestricted custom starting speech editing (no forced "робот"/"ИИ" words!)
    var synthetic22k = Data(count: 22050 * 2 * 2) // 2s sine tone at 22050 Hz
    synthetic22k.withUnsafeMutableBytes { raw in
        let ptr = raw.bindMemory(to: Int16.self)
        for i in 0..<(22050 * 2) {
            let v = sin(Double(i) * 2.0 * Double.pi * 440.0 / 22050.0) * 18000.0
            ptr[i] = Int16(v).littleEndian
        }
    }
    let customIntro = "Добрый день! Меня зовут Алексей, звоню по срочному вопросу безопасности. Соедините с директором?"
    try store.changeText(id: "hello", text: customIntro) { _, _, _ in synthetic22k }
    expect(store.script()[0].text == customIntro, "custom starting speech not saved")
    // Revert back to default so voice checks inspect factory clips
    try store.changeText(id: "hello", text: defaultScenario[0].text) { _, _, _ in synthetic22k }

    // Check Call Learning persistence & automatic RuBERT/Vosk vocabulary enrichment
    let pair = LearnedPair(
        clientPhrase: "нужна пожарка с сертификатом для проверки",
        managerReply: "Да, делаем полный пакет ОПС с актами для МЧС.",
        stepID: "ops_fire"
    )
    let learnedCall = LearnedCall(
        fileName: "call_001.mp3",
        durationSec: 95,
        wordsPerMin: 150,
        recommendedSpeed: 103,
        detectedStyle: 2,
        turns: [
            LearnedTurn(role: "Менеджер", text: "Добрый день", startSec: 0, endSec: 2),
            LearnedTurn(role: "Клиент", text: pair.clientPhrase, startSec: 2.5, endSec: 5.5),
        ],
        extractedPairsCount: 1
    )
    try store.addLearnedCall(learnedCall, newPairs: [pair])
    expect(store.book.learnedCalls.count == 1 && store.book.learnedPairs.count == 1, "call learning save failed")
    expect(store.book.extra["ops_fire"]?.contains("сертификатом") == true, "extra vocab not enriched from learned pair")
    let (_, learnedStep) = store.rules().next(flow: Flow(last: "hello"), input: "нам нужен сертификат для проверки")
    expect(learnedStep.id == "ops_fire", "learned pair did not route to ops_fire, got \(learnedStep.id)")

    // Check all factory voices exist and are valid (62 steps x 3 voices = 186 clips)
    var uniqueClips = Set<Data>()
    for v in factorySpeakerOrder {
        try store.setVoice(v)
        let lens = store.lengths()
        expect(lens.count == defaultScenario.count, "\(v): expected \(defaultScenario.count) factory clips, got \(lens.count)")
        for s in defaultScenario {
            let raw = try store.clip(id: s.id)
            expect(raw.count >= 16000 && raw.count % 2 == 0, "bad clip \(v)/\(s.id)")
            uniqueClips.insert(raw)
        }
    }
    expect(uniqueClips.count == factorySpeakerOrder.count * defaultScenario.count, "expected distinct clips across voices")
    try store.setVoice("dmitri")

    // If voices_hd is present in build environment, verify all 186 HD M4A masters exist
    let hdRoot = repoRoot.appendingPathComponent("voices_hd")
    if FileManager.default.fileExists(atPath: hdRoot.path) {
        for v in factorySpeakerOrder {
            for s in defaultScenario {
                expect(store.hdFactoryURL(voice: v, id: s.id) != nil, "missing HD voice master voices_hd/\(v)/\(s.id).m4a")
            }
        }
        print("✓ verified all \(factorySpeakerOrder.count * defaultScenario.count) wideband 22.05 kHz HD voice masters")
    }

    // Excel import + dedup + stop-list + formula literal check
    store.book.excluded["79000000999"] = true
    var rows: [[(XLSXCellValue, Int)]] = [
        [(.string("Имя"), 1), (.string("Телефон"), 1)],
    ]
    for i in 0..<300 {
        let name = (i == 0) ? "=SUM(1,2)" : "Клиент \(i)"
        rows.append([(.string(name), 0), (.string(String(format: "79000000%03d", i)), 0)])
    }
    rows.append([(.string("Дубль"), 0), (.string("89000000001"), 0)])
    rows.append([(.string("Стоп"), 0), (.string("79000000999"), 0)])
    rows.append([(.string("Плохой"), 0), (.string("123"), 0)])
    let xlsxData = XLSXCodec.writeWorkbook(sheets: [XLSXSheetSpec(name: "Sheet1", colWidths: [20, 20], rows: rows)])
    let res = try store.importExcel(data: xlsxData)
    expect(res.added == 300 && res.duplicates == 1 && res.blocked == 1 && res.invalid == 1, "bad import stats: \(res)")

    // Company deduplication & script parsing
    let orgRows: [[(XLSXCellValue, Int)]] = [
        [(.string("Телефон"), 1), (.string("Компания"), 1), (.string("Сценарий"), 1), (.string("Город"), 1)],
        [(.string("8 901 000 00 01"), 0), (.string("ООО «Мой магазин»"), 0), (.string("Магазин"), 0), (.string("Москва"), 0)],
        [(.string("+79010000001"), 0), (.string("Ещё один"), 0), (.string(""), 0), (.string(""), 0)],
        [(.string("79010000002"), 0), (.string("МОЙ-МАГАЗИН"), 0), (.string(""), 0), (.string(""), 0)],
        [(.string("79010000003"), 0), (.string(""), 0), (.string("Жильё"), 0), (.string(""), 0)],
    ]
    let orgXLSX = XLSXCodec.writeWorkbook(sheets: [XLSXSheetSpec(name: "Sheet1", colWidths: [20, 20, 20, 20], rows: orgRows)])
    let orgRes = try store.importExcel(data: orgXLSX)
    expect(orgRes.added == 2 && orgRes.duplicates == 2, "org dedup failed: \(orgRes)")
    expect(store.book.people[300].script == "retail" && store.book.people[301].script == "home", "script parse failed")

    // Branches + persistence
    try store.route(src: "hello", kind: "yes", to: "offer")
    var badRoute = false
    do { try store.route(src: "hello", kind: "yes", to: "lead") } catch { badRoute = true }
    expect(badRoute, "invalid route accepted")

    // Export 4-sheet workbook & verify
    store.book.people[0].status = "Нужен звонок"
    try store.manageLead(phone: store.book.people[0].phone, memo: "=1+1", handled: true)
    store.book.journal.append(Entry(person: store.book.people[0], duration: 20, voice: "Наташа", path: ["Приветствие (Бизнес)", "Возражение: дорого (1)", "Звонок специалиста"]))
    let reportData = store.workbook(template: false)
    let parsedSheets = try XLSXCodec.readAllSheets(data: reportData)
    expect(parsedSheets.count == 4, "expected 4 sheets in report, got \(parsedSheets.count)")
    expect(parsedSheets["Заинтересованные"]?[1][5] == "Обработана", "lead status mismatch")
    expect(parsedSheets["История"]?[1][9].contains("Возражение: дорого") == true, "journal path missing")

    // Block & verify lead excluded from leadFile
    try store.blockPerson(phone: store.book.people[0].phone)
    let leadsOnly = try XLSXCodec.readAllSheets(data: store.leadFile())
    expect((leadsOnly["Заинтересованные"]?.count ?? 0) == 1, "blocked phone leaked into leads")

    // Clear & verify excluded and learned calls kept
    try store.clearPeopleAndJournal()
    let reloaded = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    expect(reloaded.book.people.isEmpty && reloaded.book.excluded["79000000000"] == true, "lost exclusion after reload")
    expect(reloaded.book.learnedCalls.count == 1, "lost learned calls after reload")
    print("✓ testBookXLSXBranchesLearningAndVoices passed")
}

func testLocalSIP() throws {
    for mode in ["busy", "forbidden", "cancel", "early"] {
        let srv = try UDPSocket(bindIP: "127.0.0.1", port: 0)
        let audioSrv = try UDPSocket(bindIP: "127.0.0.1", port: 0)
        defer { srv.close(); audioSrv.close() }

        let cfg = SIPConfig(server: "127.0.0.1", login: "neva", password: "local-test", prefix: "7", port: srv.localPort, timeout: 10)
        let cancel = CancelToken()
        let doneSem = DispatchSemaphore(value: 0)
        var outcome = CallOutcome()

        DispatchQueue.global().async {
            do {
                let conn = try SIPConnection(config: cfg, cancel: cancel)
                var clips: [String: Data] = [:]
                var pattern = Data()
                for _ in 0..<2400 { pattern.append(contentsOf: [0x41, 0x04]) }
                for s in defaultScenario { clips[s.id] = pattern }
                outcome = conn.call(
                    number: "79000000000",
                    clips: clips,
                    rules: Rules(),
                    cancel: cancel,
                    decoderFactory: { _ in NoopSpeechPair() },
                    event: { phase, _ in
                        if mode == "cancel" && phase == "Ожидание ответа" { cancel.cancel() }
                        if mode == "early" && phase == "Слушает клиента" { cancel.cancel() }
                    }
                )
                conn.close()
            } catch {
                outcome = CallOutcome(status: "Ошибка", detail: error.localizedDescription)
            }
            doneSem.signal()
        }

        var registered = false, unreg = false, answered = false, acked = false, byed = false, canceled = false, gotRTP = false
        var peerRTP: (String, Int)?
        var lastInvite: SIPMessage?
        var clientAddr: (String, Int)?
        let challenge = #"Digest realm="local", nonce="check", algorithm=MD5, qop="auth""#

        func reply(_ req: SIPMessage, _ code: Int, _ body: Data? = nil) {
            guard let (ip, port) = clientAddr else { return }
            var hdrs: [(String, String)] = []
            for v in req.allHeaders("Via") { hdrs.append(("Via", v)) }
            if let f = req.header("From") { hdrs.append(("From", f)) }
            if let t = req.header("To") {
                hdrs.append(("To", t.contains("tag=") ? t : "\(t);tag=one"))
            }
            if let cid = req.header("Call-ID") { hdrs.append(("Call-ID", cid)) }
            if let cs = req.header("CSeq") { hdrs.append(("CSeq", cs)) }
            if code == 401 { hdrs.append(("WWW-Authenticate", challenge)) }
            if code == 407 { hdrs.append(("Proxy-Authenticate", challenge)) }
            if code == 403 { hdrs.append(("Reason", #"Q.850;cause=21;text="hidden""#)) }
            if body != nil {
                hdrs.append(("Contact", "<sip:local@127.0.0.1:\(srv.localPort)>"))
                hdrs.append(("Content-Type", "application/sdp"))
            }
            let resp = SIPMessage(isResponse: true, method: "", requestURI: "", statusCode: code, reasonPhrase: "Test", headers: hdrs, body: body ?? Data())
            _ = srv.send(resp.serialize(), toIP: ip, port: port)
        }

        let end = Date().addingTimeInterval(10.0)
        while Date() < end {
            if doneSem.wait(timeout: .now()) == .success { break }
            if let pkt = srv.recv(timeoutMs: 15), let msg = SIPMessage.parse(pkt.data), !msg.isResponse {
                clientAddr = (pkt.ip, pkt.port)
                if msg.method == "REGISTER" || msg.method == "INVITE" {
                    let hdrName = msg.method == "REGISTER" ? "Authorization" : "Proxy-Authorization"
                    let code = msg.method == "REGISTER" ? 401 : 407
                    if msg.header(hdrName) == nil {
                        reply(msg, code)
                        continue
                    }
                }
                switch msg.method {
                case "REGISTER":
                    if msg.header("Expires") == "0" { unreg = true } else { registered = true }
                    reply(msg, 200)
                case "INVITE":
                    lastInvite = msg
                    if mode == "forbidden" { reply(msg, 403); continue }
                    if mode == "busy" { reply(msg, 486); continue }
                    if mode == "early" { reply(msg, 100); reply(msg, 183) }
                    reply(msg, 180)
                    if mode == "cancel" { continue }
                    let (pip, pport, _) = try SDPCodec.parseAnswer(msg.body)
                    peerRTP = (pip, pport)
                    reply(msg, 200, SDPCodec.makeOffer(ip: "127.0.0.1", port: audioSrv.localPort))
                    answered = true
                case "ACK":
                    if answered { acked = true }
                case "BYE":
                    byed = true
                    reply(msg, 200)
                case "CANCEL":
                    canceled = true
                    reply(msg, 200)
                    if let inv = lastInvite { reply(inv, 487) }
                default:
                    break
                }
            }
            if peerRTP != nil, let rtp = audioSrv.recv(timeoutMs: 10), rtp.data.count == 172 {
                if rtp.data[12] == G711.encodeAlawSample(1089) { gotRTP = true }
            }
        }

        expect(registered && unreg, "[\(mode)] missing REGISTER/UNREGISTER")
        switch mode {
        case "forbidden":
            expect(outcome.status == "Запрещено" && outcome.detail.contains("SIP 403 · Q.850 21") && !outcome.detail.contains("hidden"), "[\(mode)] bad outcome: \(outcome)")
        case "busy":
            expect(outcome.status == "Занято", "[\(mode)] bad outcome: \(outcome)")
        case "cancel":
            expect(canceled && outcome.status == "Остановлен", "[\(mode)] bad outcome: \(outcome)")
        case "early":
            expect(answered && acked && gotRTP && byed, "[\(mode)] incomplete dialog: ans=\(answered) ack=\(acked) rtp=\(gotRTP) bye=\(byed)")
        default:
            break
        }
    }
    print("✓ testLocalSIP passed (busy, forbidden, cancel, early+RTP)")
}

func testSIPPersistenceAndSalesBrain60() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("neva-60-\(UUID().uuidString)", isDirectory: true)
    let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
    let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    defer {
        SIPCredentialStore.clear(dataDir: dataDir)
        try? FileManager.default.removeItem(at: tmp)
    }

    // 1. SIP credentials persist cleanly across restarts (never reset!)
    let savedAcct = SavedSIPAccount(
        login: "manager_neva",
        server: "vpbx12345.mangosip.ru",
        password: "StrongPassword123!",
        port: "5060",
        prefix: "7",
        timeout: 35,
        testPhone: "+79001234567"
    )
    SIPCredentialStore.save(savedAcct, dataDir: dataDir)
    let loadedAcct = SIPCredentialStore.load(dataDir: dataDir)
    expect(loadedAcct == savedAcct, "SIP credentials did not persist: \(loadedAcct)")

    // 2. Legacy v4.0 cached "голосовой помощник" / "ИИ ассистент" greetings are auto-purged on load
    let store1 = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    store1.book.texts["hello"] = "Добрый день, я голосовой помощник компании НЕВА"
    try store1.save()
    let store2 = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    expect(store2.book.texts["hello"] == nil, "legacy v4.0 AI assistant greeting was not purged on load")
    expect(!store2.script()[0].text.lowercased().contains("помощник"), "default greeting should be natural human speech")

    // 3. LearnedNote (voice message) + LearnedPair immediate RAG retrieval
    let note = LearnedNote(
        fileName: "voice_tip.ogg",
        text: "Если клиент говорит что в магазине есть камеры, отвечай: камеры только снимают кражу, а тревожная кнопка КТС вызывает вооружённый экипаж за пять минут.",
        durationSec: 18
    )
    try store2.addLearnedNote(note)
    let pair = LearnedPair(
        clientPhrase: "А у вас кошки на датчики не срабатывают?",
        managerReply: "Ставим спецдатчики с иммунитетом до 25 килограммов, на котов и собак вообще не реагируют!",
        stepID: "pets"
    )
    try store2.addLearnedCall(
        LearnedCall(fileName: "call_live.mp3", durationSec: 60, wordsPerMin: 140, recommendedSpeed: 100, detectedStyle: 2, turns: [], extractedPairsCount: 1),
        newPairs: [pair]
    )

    let rag = SalesBrainCore.retrieveRelevantMemory(
        query: "У меня в магазине уже есть камеры, зачем мне КТС?",
        pairs: store2.book.learnedPairs,
        notes: store2.book.learnedNotes
    )
    expect(!rag.notes.isEmpty, "RAG failed to retrieve relevant voice note")

    // 4. Anti-robot sanitizer blocks any leaked "я ИИ / ассистент / бот"
    let sanitizedLeak = SalesBrainCore.sanitizeLLMReply(
        "Здравствуйте! Я ИИ-ассистент и могу помочь вам.",
        fallback: "Нет, живой человек, Дмитрий из компании НЕВА!",
        managerName: "Дмитрий"
    )
    expect(sanitizedLeak == "Нет, живой человек, Дмитрий из компании НЕВА!", "sanitizer leaked AI assistant phrase")

    let sanitizedGood = SalesBrainCore.sanitizeLLMReply(
        "Менеджер: «Отличный вопрос! Погода рабочая, а вот магазин лучше держать под КТС. В каком вы городе?»",
        fallback: "fallback",
        managerName: "Дмитрий"
    )
    expect(sanitizedGood.contains("Отличный вопрос!") && !sanitizedGood.hasPrefix("Менеджер:"), "sanitizer failed to clean good reply: \(sanitizedGood)")

    // 5. 494M LLM handles unexpected/"stupid" questions WITHOUT hanging up (never returns finish!)
    let liveDecision = SalesBrainCore.decideNextTurn(
        rules: Rules(style: 2),
        flow: Flow(last: "hello", repeated: true),
        clientInput: "А ты не робот случайно? Сколько будет два плюс два?",
        history: [ChatTurn(role: "assistant", text: "Добрый день! Меня зовут Дмитрий.")],
        speakerID: "dmitri",
        customIntro: "Добрый день! Меня зовут Дмитрий.",
        learnedPairs: store2.book.learnedPairs,
        learnedNotes: store2.book.learnedNotes,
        useLLM: true,
        llmGenerator: { prompt, _, _ in
            expect(prompt.contains("НИКОГДА не говори, что ты ИИ"), "system prompt missing anti-robot rule")
            expect(prompt.contains("тревожная кнопка КТС"), "RAG note missing from prompt")
            return "Четыре, конечно! Живой я, Дмитрий из компании НЕВА. Подскажите, у вас магазин или офис нужно прикрыть?"
        }
    )
    expect(liveDecision.usedLLM && liveDecision.endStatus.isEmpty, "LLM turn should stay alive on weird question: \(liveDecision)")

    // 6. Hard opt-out STILL blocks immediately BEFORE calling LLM
    var llmCalledOnBlock = false
    let blockDecision = SalesBrainCore.decideNextTurn(
        rules: Rules(style: 2),
        flow: Flow(last: "hello"),
        clientInput: "Больше не звоните мне никогда, удалите номер!",
        history: [],
        speakerID: "dmitri",
        customIntro: "Добрый день!",
        learnedPairs: [],
        learnedNotes: [],
        useLLM: true,
        llmGenerator: { _, _, _ in
            llmCalledOnBlock = true
            return "Не должно вызываться"
        }
    )
    expect(!llmCalledOnBlock && blockDecision.endStatus == "Не звонить", "opt-out must bypass LLM and block immediately")
    print("✓ testSIPPersistenceAndSalesBrain60 passed (Keychain SIP, v4 purge, live RAG, anti-robot, 494M LLM flow)")
}

@main
struct NevaTestRunner {
    static func main() {
        do {
            testDecisionsAndRegions()
            testPhoneAndSIPConfig()
            try testBookXLSXBranchesLearningAndVoices()
            try testSIPPersistenceAndSalesBrain60()
            try testLocalSIP()
            print("ALL SWIFT TESTS PASSED")
        } catch {
            fputs("UNCAUGHT ERROR: \(error)\n", stderr)
            exit(1)
        }
    }
}
