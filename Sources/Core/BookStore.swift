import Foundation
import CryptoKit

// MARK: - PCM Audio Processing (prompts.go)

public func telephonePCM(_ src: Data) throws -> Data {
    let n = src.count / 2
    guard n >= 2200 && n <= 22050 * 35 else {
        throw NevaError("Сократите текст до 30 секунд или уточните произношение.")
    }
    var a = [Double](repeating: 0, count: n)
    var start = n
    var end = 0
    src.withUnsafeBytes { raw in
        let ptr = raw.bindMemory(to: Int16.self)
        for i in 0..<n {
            let val = Double(Int16(littleEndian: ptr[i]))
            a[i] = val
            if abs(val) > 260 {
                if i < start { start = i }
                end = i
            }
        }
    }
    guard end > start else {
        throw NevaError("Получилась тишина. Введите другую фразу.")
    }
    let sliceStart = max(0, start - 1323)
    let sliceEnd = min(n, end + 2600)
    let trimmed = Array(a[sliceStart..<sliceEnd])
    let dstLen = trimmed.count * 8000 / 22050
    guard dstLen >= 1600 && dstLen <= 280000 else {
        throw NevaError("Длина фразы должна быть от 0,25 до 35 секунд.")
    }
    var dst = [Double](repeating: 0, count: dstLen)
    var peak = 0.0
    let width = 18
    let cut = 2.0 * 3600.0 / 22050.0
    for i in 0..<dstLen {
        let x = Double(i) * 22050.0 / 8000.0
        let jStart = max(0, Int(x) - width + 1)
        let jEnd = min(trimmed.count - 1, Int(x) + width)
        var acc = 0.0
        for j in jStart...jEnd {
            let d = Double.pi * (x - Double(j))
            let w = (d == 0) ? cut : (sin(cut * d) / d)
            acc += trimmed[j] * w * (0.5 + 0.5 * cos(d / Double(width)))
        }
        dst[i] = acc
        if abs(acc) > peak { peak = abs(acc) }
    }
    let gain = min(3.2, 27500.0 / max(1.0, peak))
    var out = Data(count: dstLen * 2)
    out.withUnsafeMutableBytes { raw in
        let ptr = raw.bindMemory(to: Int16.self)
        for i in 0..<dstLen {
            let clamped = max(-32768.0, min(32767.0, (dst[i] * gain).rounded()))
            ptr[i] = Int16(clamped).littleEndian
        }
    }
    return out
}

public func tempoPCM(_ raw: Data, percent: Int) -> Data {
    guard percent != 100 && percent >= 90 && percent <= 110 else { return raw }
    let n = raw.count / 2
    guard n > 1 else { return raw }
    let outCount = n * 100 / percent
    var out = Data(count: outCount * 2)
    raw.withUnsafeBytes { srcRaw in
        out.withUnsafeMutableBytes { dstRaw in
            let src = srcRaw.bindMemory(to: Int16.self)
            let dst = dstRaw.bindMemory(to: Int16.self)
            for i in 0..<outCount {
                let j = i * percent / 100
                let frac = i * percent % 100
                let a = Int(Int16(littleEndian: src[min(j, n - 1)]))
                let b = Int(Int16(littleEndian: src[min(j + 1, n - 1)]))
                let interp = (a * (100 - frac) + b * frac) / 100
                dst[i] = Int16(clamping: interp).littleEndian
            }
        }
    }
    return out
}

// MARK: - BookStore (persistence, clips, call learning, Excel import/export)

public final class BookStore: @unchecked Sendable {
    public let dataDir: URL
    public let bundleDir: URL
    public var book: Book

    public init(dataDir: URL, bundleDir: URL) throws {
        self.dataDir = dataDir
        self.bundleDir = bundleDir
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dataDir.appendingPathComponent("learned", isDirectory: true), withIntermediateDirectories: true)
        self.book = try Self.loadBook(dataDir: dataDir)
    }

    private var bookFile: URL { dataDir.appendingPathComponent("book.json") }
    public var learnedDir: URL { dataDir.appendingPathComponent("learned", isDirectory: true) }

    public func ownAudioURL(id: String) -> URL {
        dataDir.appendingPathComponent("\(id).pcm")
    }

    public func cacheAudioURL(speaker: String, text: String) -> URL {
        let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        return dataDir.appendingPathComponent("say-\(speaker)-\(digest).pcm")
    }

    public func hdFactoryURL(voice: String, id: String) -> URL? {
        let m4a = bundleDir.appendingPathComponent("voices_hd/\(voice)/\(id).m4a")
        if FileManager.default.fileExists(atPath: m4a.path) { return m4a }
        return nil
    }

    public func cloneTargetEmbeddingURL() -> URL? {
        guard let dir = cloneFolder() else { return nil }
        let url = dir.appendingPathComponent("target_se.bin")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func loadBook(dataDir: URL) throws -> Book {
        let url = dataDir.appendingPathComponent("book.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return Book()
        }
        guard let raw = try? Data(contentsOf: url),
              var b = try? JSONDecoder().decode(Book.self, from: raw) else {
            throw NevaError("Не удалось прочитать data/book.json. Проверьте файл перед запуском.")
        }
        if b.voice.isEmpty {
            for s in defaultScenario {
                if FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("\(s.id).pcm").path) {
                    b.own[s.id] = true
                }
            }
        }
        b.voice = Self.resolveSpeaker(b, dataDir: dataDir)
        // Auto-purge stale v4.0 cached greetings that mentioned "голосовой помощник / ИИ ассистент"
        for introID in ["hello", "retail", "home"] {
            if let oldIntro = b.texts[introID]?.lowercased(),
               oldIntro.contains("голосовой помощник") || oldIntro.contains("ии ассистент") || oldIntro.contains("ии-ассистент") || oldIntro.contains("я робот") {
                b.texts.removeValue(forKey: introID)
            }
        }
        for i in b.people.indices {
            if b.people[i].status == "Вызов" {
                b.people[i].status = "Прерван"
            }
        }
        return b
    }

    private static func resolveCloneFolder(_ book: Book, dataDir: URL) -> URL? {
        let c = book.clone
        guard c.hasPrefix("voice-"),
              !c.contains("/"), !c.contains("\\"), !c.contains(":"), !c.contains("..") else {
            return nil
        }
        return dataDir.appendingPathComponent(c, isDirectory: true)
    }

    private static func resolveSpeaker(_ book: Book, dataDir: URL) -> String {
        if speakerNames[book.voice] == nil || (book.voice == "clone" && resolveCloneFolder(book, dataDir: dataDir) == nil) {
            return "dmitri"
        }
        return book.voice
    }

    public func save() throws {
        let encoder = JSONEncoder()
        let data = try encoder.encode(book)
        do {
            try data.write(to: bookFile, options: .atomic)
        } catch {
            throw NevaError("Не удалось сохранить список. Проверьте права на папку data и свободное место.")
        }
    }

    public func saveDataFile(_ data: Data, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            throw NevaError("Не удалось записать файл. Проверьте свободное место.")
        }
    }

    // MARK: - Speaker, Script, Audio Clips

    public func cloneFolder() -> URL? {
        Self.resolveCloneFolder(book, dataDir: dataDir)
    }

    public func speaker() -> String {
        Self.resolveSpeaker(book, dataDir: dataDir)
    }

    public func effectiveSettings() -> Settings {
        book.settings.delay == 0 ? .defaults : book.settings
    }

    public func rules() -> Rules {
        let s = effectiveSettings()
        return Rules(
            words: book.extra,
            routes: book.routes,
            learnedPairs: book.learnedPairs,
            delay: s.delay,
            style: s.style
        )
    }

    public func script() -> [Step] {
        let v = speaker()
        return defaultScenario.map { s in
            var copy = s
            if v == "denis" {
                copy.text = copy.text.replacingOccurrences(of: "Меня зовут Дмитрий", with: "Меня зовут Денис")
            } else if v == "natasha" {
                copy.text = copy.text.replacingOccurrences(of: "Меня зовут Дмитрий", with: "Меня зовут Наташа")
            }
            if let custom = book.texts[s.id], !custom.isEmpty {
                copy.text = custom
            }
            return copy
        }
    }

    public func clip(id: String, forceVoice: String? = nil, ignoreOwn: Bool = false) throws -> Data {
        guard findStep(id) != nil else {
            throw NevaError("Неизвестная реплика.")
        }
        if !ignoreOwn && book.own[id] == true {
            return try Data(contentsOf: ownAudioURL(id: id))
        }
        let v = forceVoice ?? speaker()
        if v == "clone", let folder = cloneFolder() {
            let cloneFile = folder.appendingPathComponent("\(id).pcm")
            if let d = try? Data(contentsOf: cloneFile) { return d }
        }
        if let text = book.texts[id], !text.isEmpty {
            let cached = cacheAudioURL(speaker: v == "clone" ? book.cloneBaseVoice : v, text: text)
            if let d = try? Data(contentsOf: cached) { return d }
        }
        let resolvedVoice = (v == "clone") ? book.cloneBaseVoice : v
        let factoryURL = bundleDir.appendingPathComponent("voices/\(resolvedVoice)/\(id).pcm")
        guard let data = try? Data(contentsOf: factoryURL) else {
            throw NevaError("Запись не найдена.")
        }
        return data
    }

    public func lengths() -> [String: Double] {
        var out: [String: Double] = [:]
        let v = speaker()
        let fm = FileManager.default
        for s in defaultScenario {
            let url: URL
            if book.own[s.id] == true {
                url = ownAudioURL(id: s.id)
            } else if v == "clone", let folder = cloneFolder(),
                      fm.fileExists(atPath: folder.appendingPathComponent("\(s.id).pcm").path) {
                url = folder.appendingPathComponent("\(s.id).pcm")
            } else if let text = book.texts[s.id], !text.isEmpty {
                url = cacheAudioURL(speaker: v == "clone" ? book.cloneBaseVoice : v, text: text)
            } else {
                let rv = (v == "clone") ? book.cloneBaseVoice : v
                url = bundleDir.appendingPathComponent("voices/\(rv)/\(s.id).pcm")
            }
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? Int64,
               size >= 3200 && size <= 560000 && size % 2 == 0 {
                out[s.id] = Double(size) / 16000.0
            }
        }
        return out
    }

    public func saveOwnClip(id: String, pcm8k: Data) throws {
        guard findStep(id) != nil else { throw NevaError("Неизвестная реплика.") }
        guard pcm8k.count >= 3200 && pcm8k.count <= 35 * 16000 && pcm8k.count % 2 == 0 else {
            throw NevaError("Длина записи от 0,25 до 35 секунд.")
        }
        try validateAudible(pcm8k)
        try saveDataFile(pcm8k, to: ownAudioURL(id: id))
        book.own[id] = true
        try save()
    }

    public func validateAudible(_ pcm: Data) throws {
        var audible = 0
        pcm.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<(pcm.count / 2) {
                let x = Int16(littleEndian: ptr[i])
                if x > 220 || x < -220 { audible += 1 }
            }
        }
        if audible < 80 {
            throw NevaError("Слышна только тишина. Проверьте микрофон или файл.")
        }
    }

    /// Freely edits ANY step text (including opening greeting!), generates emotional Russian TTS
    /// for all 3 factory voices AND automatically converts into the user's cloned voice if active!
    public func changeText(
        id: String,
        text rawText: String,
        renderTTS: (String, String, EmotionStyle) throws -> Data,
        convertForClone: ((String, Data?) throws -> Data)? = nil
    ) throws {
        guard let s = findStep(id) else { throw NevaError("Укажите реплику.") }
        var text = rawText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let hasCyrillic = text.unicodeScalars.contains { ($0.value >= 0x0400 && $0.value <= 0x04FF) }
        guard text.count <= 360 && hasCyrillic else {
            throw NevaError("Введите текст на русском языке длиной до 360 знаков.")
        }
        if text == s.text { text = "" }

        var baseTTS22k: Data?
        if !text.isEmpty {
            let fm = FileManager.default
            for v in factorySpeakerOrder {
                let url = cacheAudioURL(speaker: v, text: text)
                let needSynth: Bool
                if let attrs = try? fm.attributesOfItem(atPath: url.path),
                   let sz = attrs[.size] as? Int64,
                   sz >= 3200 && sz <= 560000 && sz % 2 == 0 {
                    needSynth = (v == book.cloneBaseVoice && cloneFolder() != nil && convertForClone != nil)
                } else {
                    needSynth = true
                }
                if needSynth {
                    let raw22k = try renderTTS(v, text, s.emotion)
                    if v == book.cloneBaseVoice { baseTTS22k = raw22k }
                    let pcm8k = try telephonePCM(raw22k)
                    try saveDataFile(pcm8k, to: url)
                }
            }
            // If user has a cloned voice, automatically update that step's cloned audio too!
            if let folder = cloneFolder(), let raw22k = baseTTS22k, let convert = convertForClone {
                if let cloned22k = try? convert(id, raw22k), let cloned8k = try? telephonePCM(cloned22k) {
                    try? saveDataFile(cloned8k, to: folder.appendingPathComponent("\(id).pcm"))
                }
            }
        } else if let folder = cloneFolder(), let convert = convertForClone {
            // Reverted to default text -> refresh cloned step from 22.05 kHz HD master (or 8 kHz fallback)
            if let cloned22k = try? convert(id, nil),
               let cloned8k = try? telephonePCM(cloned22k) {
                try? saveDataFile(cloned8k, to: folder.appendingPathComponent("\(id).pcm"))
            }
        }

        let old = book.texts[id] ?? ""
        let ownPrev = book.own[id] ?? false
        book.texts[id] = text.isEmpty ? nil : text
        book.own[id] = false
        do {
            try save()
        } catch {
            book.texts[id] = old.isEmpty ? nil : old
            book.own[id] = ownPrev
            throw error
        }
    }

    public func setVoice(_ id: String) throws {
        if id == "clone" && cloneFolder() == nil {
            throw NevaError("Сначала создайте голос.")
        }
        guard speakerNames[id] != nil else {
            throw NevaError("Выберите голос из списка.")
        }
        let old = book.voice
        book.voice = id
        do { try save() } catch { book.voice = old; throw error }
    }

    public func deleteClone() throws {
        guard let dir = cloneFolder() else { return }
        let oldClone = book.clone
        let oldVoice = book.voice
        book.clone = ""
        if book.voice == "clone" { book.voice = "dmitri" }
        do {
            try save()
        } catch {
            book.clone = oldClone
            book.voice = oldVoice
            throw error
        }
        removeClips(in: dir)
    }

    public func installClonedVoice(folderName: String, baseVoice: String, tau: Double) throws {
        let oldDir = cloneFolder()
        let oldClone = book.clone
        let oldVoice = book.voice
        book.clone = folderName
        book.cloneBaseVoice = baseVoice
        book.cloneTau = tau
        book.voice = "clone"
        do {
            try save()
        } catch {
            book.clone = oldClone
            book.voice = oldVoice
            throw error
        }
        if let oldDir, oldDir.lastPathComponent != folderName {
            removeClips(in: oldDir)
        }
    }

    private func removeClips(in dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - Call Learning Persistence

    public func addLearnedCall(_ call: LearnedCall, newPairs: [LearnedPair]) throws {
        book.learnedCalls.insert(call, at: 0)
        if book.learnedCalls.count > 30 {
            let removed = book.learnedCalls.removeLast()
            if !removed.managerAudioFile.isEmpty {
                try? FileManager.default.removeItem(at: learnedDir.appendingPathComponent(removed.managerAudioFile))
            }
        }
        for pair in newPairs {
            if !book.learnedPairs.contains(where: { norm($0.clientPhrase) == norm(pair.clientPhrase) && $0.stepID == pair.stepID }) {
                book.learnedPairs.insert(pair, at: 0)
            }
            // Automatically enrich extra keywords for RuBERT + Vosk grammar!
            if !pair.stepID.isEmpty, findStep(pair.stepID) != nil {
                let phrase = short(pair.clientPhrase.replacingOccurrences(of: ",", with: " "), 80)
                if phrase.count >= 4 {
                    let cur = book.extra[pair.stepID] ?? ""
                    if !cur.lowercased().contains(phrase.lowercased()) {
                        let merged = [cur, phrase].filter { !$0.isEmpty }.joined(separator: ", ")
                        if merged.count <= 480 {
                            book.extra[pair.stepID] = merged
                        }
                    }
                }
            }
        }
        if book.learnedPairs.count > 120 {
            book.learnedPairs = Array(book.learnedPairs.prefix(120))
        }
        try save()
    }

    public func deleteLearnedCall(id: String) throws {
        if let idx = book.learnedCalls.firstIndex(where: { $0.id == id }) {
            let call = book.learnedCalls.remove(at: idx)
            if !call.managerAudioFile.isEmpty {
                try? FileManager.default.removeItem(at: learnedDir.appendingPathComponent(call.managerAudioFile))
            }
            try save()
        }
    }

    public func markPairApplied(id: String) throws {
        if let idx = book.learnedPairs.firstIndex(where: { $0.id == id }) {
            book.learnedPairs[idx].applied = true
            try save()
        }
    }

    public func deleteLearnedPair(id: String) throws {
        if let idx = book.learnedPairs.firstIndex(where: { $0.id == id }) {
            let pair = book.learnedPairs.remove(at: idx)
            if !pair.audioClipName.isEmpty {
                try? FileManager.default.removeItem(at: learnedDir.appendingPathComponent(pair.audioClipName))
            }
            try save()
        }
    }

    public func addLearnedNote(_ note: LearnedNote) throws {
        book.learnedNotes.insert(note, at: 0)
        if book.learnedNotes.count > 40 {
            let removed = book.learnedNotes.removeLast()
            if !removed.audioFile.isEmpty {
                try? FileManager.default.removeItem(at: learnedDir.appendingPathComponent(removed.audioFile))
            }
        }
        try save()
    }

    public func deleteLearnedNote(id: String) throws {
        if let idx = book.learnedNotes.firstIndex(where: { $0.id == id }) {
            let note = book.learnedNotes.remove(at: idx)
            if !note.audioFile.isEmpty {
                try? FileManager.default.removeItem(at: learnedDir.appendingPathComponent(note.audioFile))
            }
            try save()
        }
    }

    // MARK: - Settings, Rules, Routes, People

    public func updateSettings(_ x: Settings) throws {
        guard x.delay >= 150 && x.delay <= 3000,
              x.next >= 0 && x.next <= 300,
              x.limit >= 1 && x.limit <= 5000,
              x.style >= 0 && x.style <= 2,
              x.speed >= 90 && x.speed <= 110 else {
            throw NevaError("Проверьте значения настроек.")
        }
        let old = book.settings
        book.settings = x
        do { try save() } catch { book.settings = old; throw error }
    }

    public func setAppleSpeechEnabled(_ enabled: Bool) throws {
        book.appleSpeechEnabled = enabled
        try save()
    }

    public func setLiveLLMEnabled(_ enabled: Bool) throws {
        book.liveLLMEnabled = enabled
        try save()
    }

    public func updateExtraWords(id: String, words: String) throws {
        guard findStep(id) != nil, words.count <= 480 else {
            throw NevaError("Проверьте фразы (до 480 символов).")
        }
        book.extra[id] = words.trimmingCharacters(in: .whitespacesAndNewlines)
        try save()
    }

    public func route(src: String, kind: String, to: String) throws {
        guard isEditableStep(src), isEditableIntent(kind), to.isEmpty || isValidTarget(src: src, kind: kind, to: to) else {
            throw NevaError("Такой переход недоступен. Выберите другую ветку.")
        }
        let key = "\(src)/\(kind)"
        let old = book.routes[key]
        if to.isEmpty {
            book.routes.removeValue(forKey: key)
        } else {
            book.routes[key] = to
        }
        do { try save() } catch {
            book.routes[key] = old
            throw error
        }
    }

    public func findPersonIndex(phone: String) -> Int? {
        book.people.firstIndex { $0.phone == phone }
    }

    public func manageLead(phone rawPhone: String, memo: String, handled: Bool) throws {
        let n = normalizePhone(rawPhone)
        guard let i = findPersonIndex(phone: n),
              book.people[i].status == "Нужен звонок",
              book.excluded[n] != true else {
            throw NevaError("Клиент не найден в списке заинтересованных.")
        }
        let orig = book.people[i]
        book.people[i].handled = handled
        book.people[i].memo = short(memo, 320)
        do { try save() } catch { book.people[i] = orig; throw error }
    }

    public func blockPerson(phone rawPhone: String) throws {
        let n = normalizePhone(rawPhone)
        guard let i = findPersonIndex(phone: n) else {
            throw NevaError("Заявка не найдена.")
        }
        book.excluded[n] = true
        book.people[i].status = "Не звонить"
        try save()
    }

    public func clearPeopleAndJournal() throws {
        let prevPeople = book.people
        let prevJournal = book.journal
        book.people = []
        book.journal = []
        do { try save() } catch {
            book.people = prevPeople
            book.journal = prevJournal
            throw error
        }
    }

    // MARK: - Excel Import / Export

    public func importExcel(data: Data) throws -> ImportResult {
        let rows = try XLSXCodec.readFirstSheet(data: data)
        if rows.count > 10000 {
            throw NevaError("На первом листе больше 10 000 строк. Уберите пустые строки или разделите файл.")
        }
        var companies = Set<String>()
        var seen = Set<String>()
        for p in book.people {
            seen.insert(p.phone)
            let k = normalizeCompany(p.company)
            if !k.isEmpty { companies.insert(k) }
        }

        var res = ImportResult()
        var added: [Person] = []
        var org = -1, city = -1, scriptCol = -1
        var tel = 0, nameCol = -1, basis = -1

        for (idx, row) in rows.enumerated() {
            let line = idx + 1
            if row.cells.isEmpty || row.hidden { continue }
            if line == 1 {
                var header = false
                for (i, v) in row.cells.enumerated() {
                    switch norm(v) {
                    case "номер", "номер телефона", "телефон", "phone", "тел", "мобильный телефон":
                        tel = i
                        header = true
                    case "компания", "название компании", "организация":
                        org = i
                    case "город", "регион":
                        city = i
                    case "сценарий", "скрипт":
                        scriptCol = i
                    case "имя", "фио", "клиент", "name":
                        nameCol = i
                    case "основание", "согласие", "источник", "заявка", "источник согласия":
                        basis = i
                    default:
                        break
                    }
                }
                if header { continue }
            }

            func field(_ col: Int) -> String {
                guard col >= 0 && col < row.cells.count else { return "" }
                return row.cells[col].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            var rawTel = field(tel)
            if rawTel.isEmpty { continue }
            if rawTel.contains("E") || rawTel.contains("e") {
                if let dbl = Double(rawTel) {
                    rawTel = String(format: "%.0f", dbl)
                }
            }
            let n = normalizePhone(rawTel)
            if n.isEmpty {
                res.invalid += 1
                if res.lines.count < 12 { res.lines.append(row.rowNumber) }
            } else if book.excluded[n] == true {
                res.blocked += 1
            } else {
                let compKey = normalizeCompany(field(org))
                if seen.contains(n) || (!compKey.isEmpty && companies.contains(compKey)) {
                    res.duplicates += 1
                } else {
                    seen.insert(n)
                    if !compKey.isEmpty { companies.insert(compKey) }
                    added.append(Person(
                        company: short(field(org), 100),
                        script: scriptID(field(scriptCol)),
                        city: short(field(city), 80),
                        phone: n,
                        name: short(field(nameCol), 100),
                        basis: short(field(basis), 250),
                        status: "Новая"
                    ))
                }
            }
        }

        if book.people.count + added.count > effectiveSettings().limit {
            throw NevaError("Превышен лимит контактов. Измените его в разделе «Связь».")
        }
        res.added = added.count
        if res.added == 0 && res.invalid + res.duplicates + res.blocked == 0 {
            throw NevaError("Нет номеров. Укажите столбец «Телефон» или поместите номера в столбец A.")
        }
        let original = book.people
        book.people.append(contentsOf: added)
        do { try save() } catch { book.people = original; throw error }
        return res
    }

    public func workbook(template: Bool) -> Data {
        if template {
            let headers = ["Телефон", "Имя", "Основание", "Компания", "Город", "Сценарий"]
            let row = headers.map { (XLSXCellValue.string($0), 1) }
            let sheet = XLSXSheetSpec(
                name: "Заявки",
                colWidths: [19, 23, 42, 26, 23, 18],
                rows: [row],
                freezeHeader: true,
                headerRowHeight: 25,
                textFormatRangeRows: 301
            )
            return XLSXCodec.writeWorkbook(sheets: [sheet])
        }

        let zHeaders = ["Телефон", "Имя", "Основание", "Статус", "Дата", "Объект", "Примечание"]
        var zRows: [[(XLSXCellValue, Int)]] = [zHeaders.map { (.string($0), 1) }]
        for p in book.people {
            zRows.append([p.phone, p.name, p.basis, p.status, p.date, p.object, p.detail].map { (.string($0), 0) })
        }
        let zSheet = XLSXSheetSpec(name: "Заявки", colWidths: [19, 23, 42, 26, 23, 18, 44], rows: zRows)

        let hHeaders = ["Телефон", "Имя", "Основание", "Статус", "Дата", "Объект", "Примечание", "Время вызова, с", "Голос", "Ход разговора"]
        var hRows: [[(XLSXCellValue, Int)]] = [hHeaders.map { (.string($0), 1) }]
        for e in book.journal {
            var r: [(XLSXCellValue, Int)] = [e.phone, e.name, e.basis, e.status, e.date, e.object, e.detail].map { (.string($0), 0) }
            r.append((.int(e.duration), 0))
            r.append((.string(e.voice), 0))
            r.append((.string(e.path.joined(separator: " → ")), 0))
            hRows.append(r)
        }
        let hSheet = XLSXSheetSpec(name: "История", colWidths: [19, 23, 42, 26, 23, 18, 44, 22, 24, 90], rows: hRows)

        let lSheet = leadsSheetSpec()
        let sSheet = summarySheetSpec()
        return XLSXCodec.writeWorkbook(sheets: [zSheet, hSheet, lSheet, sSheet])
    }

    public func leadFile() -> Data {
        XLSXCodec.writeWorkbook(sheets: [leadsSheetSpec()])
    }

    private func leadsSheetSpec() -> XLSXSheetSpec {
        let headings = ["Телефон", "Имя", "Дата", "Объект", "Просьба клиента", "В работе", "Комментарий", "Основание"]
        var rows: [[(XLSXCellValue, Int)]] = [headings.map { (.string($0), 1) }]
        for p in book.people {
            guard p.status == "Нужен звонок" && book.excluded[p.phone] != true else { continue }
            let state = p.handled ? "Обработана" : "Новая"
            var note = p.detail
            if !p.company.isEmpty || !p.city.isEmpty {
                note = [p.company, p.city, note].filter { !$0.isEmpty }.joined(separator: " ")
            }
            if note.isEmpty { note = "Звонок специалиста" }
            rows.append([p.phone, p.name, p.date, p.object, note, state, p.memo, p.basis].map { (.string($0), 0) })
        }
        let af = rows.count > 1 ? "A1:H\(rows.count)" : nil
        return XLSXSheetSpec(name: "Заинтересованные", colWidths: [19, 23, 24, 20, 34, 19, 56, 46], rows: rows, autoFilterRange: af)
    }

    private func summarySheetSpec() -> XLSXSheetSpec {
        var rows: [[(XLSXCellValue, Int)]] = []
        func addHeader(_ title: String) { rows.append([(.string(title), 1), (.string(""), 1)]) }
        func addMetric(_ title: String, _ val: Int) { rows.append([(.string(title), 0), (.int(val), 0)]) }
        var pending = 0, handled = 0, duration = 0
        for p in book.people where p.status == "Нужен звонок" && book.excluded[p.phone] != true {
            if p.handled { handled += 1 } else { pending += 1 }
        }
        var counts: [String: Int] = [:]
        var reasons: [String: Int] = [:]
        for e in book.journal {
            counts[e.status, default: 0] += 1
            duration += e.duration
            var seen = Set<String>()
            for title in e.path where !seen.contains(title) {
                reasons[title, default: 0] += 1
                seen.insert(title)
            }
        }
        addHeader("Заявки и вызовы")
        addMetric("Заявок в списке", book.people.count)
        addMetric("Всего вызовов", book.journal.count)
        addMetric("Общее время вызовов, сек.", duration)
        addMetric("Заинтересованы, ждут звонка", pending)
        addMetric("Обработано специалистом", handled)
        addHeader("Результаты вызовов")
        for k in counts.keys.sorted() { addMetric(k, counts[k] ?? 0) }
        addHeader("В скольких вызовах прозвучала реплика")
        for s in defaultScenario { addMetric(s.title, reasons[s.title] ?? 0) }
        return XLSXSheetSpec(name: "Сводка", colWidths: [44, 19], rows: rows, freezeHeader: false, headerRowHeight: 24)
    }
}
