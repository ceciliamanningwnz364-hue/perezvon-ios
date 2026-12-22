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
    let rules = Rules()
    let cases: [(String, String)] = [
        ("Больше не звоните, да?", "block"),
        ("Вы ошиблись номером", "block"),
        ("Я не оставляла заявку", "block"),
        ("давайте, но у меня уже стоит сигнализация", "other"),
        ("Сколько стоит?", "city"),
        ("Нет времени", "later"),
        ("Не надо мне звонить!", "block"),
        ("Не хочу", "decline"),
        ("дороговато", "price"),
        ("Нет, спасибо", "decline"),
        ("Нет", "decline"),
        ("Подумаю", "think"),
        ("у нас магазин", "offer"),
        ("хочу поговорить с человеком", "lead"),
        ("Сейчас неудобно", "later"),
        ("дом", "offer"),
        ("Просто интересуюсь", "retry"),
        ("больше не перезванивайте", "block"),
    ]
    for (word, want) in cases {
        let (_, s) = rules.next(flow: Flow(last: "hello"), input: word)
        expect(s.id == want, "'\(word)' => \(s.id), expected \(want)")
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
    print("✓ testDecisionsAndRegions passed")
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

func testBookXLSXBranchesAndVoices() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("neva-test-\(UUID().uuidString)", isDirectory: true)
    let dataDir = tmp.appendingPathComponent("data", isDirectory: true)
    let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let store = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    expect(store.speaker() == "dmitri", "default speaker should be dmitri")

    // Check all factory voices exist and are valid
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
    store.book.journal.append(Entry(person: store.book.people[0], duration: 20, voice: "Наташа", path: ["Приветствие", "Вопрос о цене", "Звонок специалиста"]))
    let reportData = store.workbook(template: false)
    let parsedSheets = try XLSXCodec.readAllSheets(data: reportData)
    expect(parsedSheets.count == 4, "expected 4 sheets in report, got \(parsedSheets.count)")
    expect(parsedSheets["Заинтересованные"]?[1][5] == "Обработана", "lead status mismatch")
    expect(parsedSheets["История"]?[1][9].contains("Вопрос о цене") == true, "journal path missing")

    // Block & verify lead excluded from leadFile
    try store.blockPerson(phone: store.book.people[0].phone)
    let leadsOnly = try XLSXCodec.readAllSheets(data: store.leadFile())
    expect((leadsOnly["Заинтересованные"]?.count ?? 0) == 1, "blocked phone leaked into leads")

    // Clear & verify excluded kept
    try store.clearPeopleAndJournal()
    let reloaded = try BookStore(dataDir: dataDir, bundleDir: repoRoot)
    expect(reloaded.book.people.isEmpty && reloaded.book.excluded["79000000000"] == true, "lost exclusion after reload")
    print("✓ testBookXLSXBranchesAndVoices passed")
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

@main
struct NevaTestRunner {
    static func main() {
        do {
            testDecisionsAndRegions()
            testPhoneAndSIPConfig()
            try testBookXLSXBranchesAndVoices()
            try testLocalSIP()
            print("ALL SWIFT TESTS PASSED")
        } catch {
            fputs("UNCAUGHT ERROR: \(error)\n", stderr)
            exit(1)
        }
    }
}
