import Foundation

public struct NevaError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum EmotionStyle: String, Codable, Sendable {
    case friendly     // Тёплое, живое приветствие
    case empathetic   // Понимание, снятие напряжения (дорого, подумаю, нет)
    case confident    // Уверенная экспертная аргументация (КТС, ОС, ГБР, тарифы)
    case energetic    // Перехват инициативы и активный дожим
    case persuasive   // Закрытие на расчёт / КП / перезвон
    case calm         // Спокойное уважительное прощание
}

public struct Step: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let group: String
    public var text: String
    public let hints: String
    public var end: String
    public var emotion: EmotionStyle

    enum CodingKeys: String, CodingKey {
        case id = "ID"
        case title = "Title"
        case group = "Group"
        case text = "Text"
        case hints = "Hints"
        case end = "End"
        case emotion = "Emotion"
    }

    public init(
        id: String,
        title: String,
        group: String,
        text: String,
        hints: String = "",
        end: String = "",
        emotion: EmotionStyle = .confident
    ) {
        self.id = id
        self.title = title
        self.group = group
        self.text = text
        self.hints = hints
        self.end = end
        self.emotion = emotion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        group = try c.decode(String.self, forKey: .group)
        text = try c.decode(String.self, forKey: .text)
        hints = try c.decodeIfPresent(String.self, forKey: .hints) ?? ""
        end = try c.decodeIfPresent(String.self, forKey: .end) ?? ""
        emotion = try c.decodeIfPresent(EmotionStyle.self, forKey: .emotion) ?? .confident
    }
}

public struct Flow: Codable, Equatable, Sendable {
    public var last: String = ""
    public var part: String = ""
    public var when: String = ""
    public var region: String = ""
    public var agreed: Bool = false
    public var topics: [String] = []
    public var turns: Int = 0
    public var repeated: Bool = false
    public var object: String = ""
    public var later: Bool = false
    // Multi-stage objection & retention tracking
    public var declineCount: Int = 0
    public var priceCount: Int = 0
    public var otherCount: Int = 0
    public var thinkCount: Int = 0
    public var laterCount: Int = 0
    public var lprPassed: Bool = false
    public var serviceRequested: String = ""
    public var kpRequested: Bool = false

    public init(
        last: String = "",
        part: String = "",
        when: String = "",
        region: String = "",
        agreed: Bool = false,
        topics: [String] = [],
        turns: Int = 0,
        repeated: Bool = false,
        object: String = "",
        later: Bool = false,
        declineCount: Int = 0,
        priceCount: Int = 0,
        otherCount: Int = 0,
        thinkCount: Int = 0,
        laterCount: Int = 0,
        lprPassed: Bool = false,
        serviceRequested: String = "",
        kpRequested: Bool = false
    ) {
        self.last = last
        self.part = part
        self.when = when
        self.region = region
        self.agreed = agreed
        self.topics = topics
        self.turns = turns
        self.repeated = repeated
        self.object = object
        self.later = later
        self.declineCount = declineCount
        self.priceCount = priceCount
        self.otherCount = otherCount
        self.thinkCount = thinkCount
        self.laterCount = laterCount
        self.lprPassed = lprPassed
        self.serviceRequested = serviceRequested
        self.kpRequested = kpRequested
    }
}

public struct Settings: Codable, Equatable, Sendable {
    public var delay: Int = 350
    public var next: Int = 10
    public var limit: Int = 5000
    public var style: Int = 1 // 0 = Мягкий, 1 = Баланс 50/50, 2 = Агрессивный дожим
    public var speed: Int = 100

    enum CodingKeys: String, CodingKey {
        case delay = "Delay"
        case next = "Next"
        case limit = "Limit"
        case style = "Style"
        case speed = "Speed"
    }

    public init(delay: Int = 350, next: Int = 10, limit: Int = 5000, style: Int = 1, speed: Int = 100) {
        self.delay = delay
        self.next = next
        self.limit = limit
        self.style = style
        self.speed = speed
    }

    public static let defaults = Settings(delay: 350, next: 10, limit: 5000, style: 1, speed: 100)
}

// MARK: - Call Analysis & Manager Style Learning Models

public struct LearnedTurn: Codable, Identifiable, Equatable, Sendable {
    public var id: String = UUID().uuidString
    public var role: String // "Менеджер" или "Клиент"
    public var text: String
    public var startSec: Double
    public var endSec: Double
    public var detectedTopic: String

    public init(id: String = UUID().uuidString, role: String, text: String, startSec: Double, endSec: Double, detectedTopic: String = "") {
        self.id = id
        self.role = role
        self.text = text
        self.startSec = startSec
        self.endSec = endSec
        self.detectedTopic = detectedTopic
    }
}

public struct LearnedPair: Codable, Identifiable, Equatable, Sendable {
    public var id: String = UUID().uuidString
    public var clientPhrase: String
    public var managerReply: String
    public var stepID: String
    public var audioClipName: String // optional real manager voice clip saved in data/learned/
    public var applied: Bool

    public init(
        id: String = UUID().uuidString,
        clientPhrase: String,
        managerReply: String,
        stepID: String,
        audioClipName: String = "",
        applied: Bool = false
    ) {
        self.id = id
        self.clientPhrase = clientPhrase
        self.managerReply = managerReply
        self.stepID = stepID
        self.audioClipName = audioClipName
        self.applied = applied
    }
}

public struct LearnedCall: Codable, Identifiable, Equatable, Sendable {
    public var id: String = UUID().uuidString
    public var fileName: String
    public var date: String
    public var durationSec: Int
    public var wordsPerMin: Int
    public var recommendedSpeed: Int
    public var detectedStyle: Int // 0 = Мягкий, 1 = Баланс 50/50, 2 = Агрессивный
    public var turns: [LearnedTurn]
    public var extractedPairsCount: Int
    public var managerAudioFile: String // extracted clean manager voice PCM (22050 Hz) for cloning

    public init(
        id: String = UUID().uuidString,
        fileName: String,
        date: String = timestampNow(),
        durationSec: Int,
        wordsPerMin: Int,
        recommendedSpeed: Int,
        detectedStyle: Int,
        turns: [LearnedTurn],
        extractedPairsCount: Int,
        managerAudioFile: String = ""
    ) {
        self.id = id
        self.fileName = fileName
        self.date = date
        self.durationSec = durationSec
        self.wordsPerMin = wordsPerMin
        self.recommendedSpeed = recommendedSpeed
        self.detectedStyle = detectedStyle
        self.turns = turns
        self.extractedPairsCount = extractedPairsCount
        self.managerAudioFile = managerAudioFile
    }
}

public struct Person: Codable, Identifiable, Equatable, Sendable {
    public var company: String = ""
    public var script: String = "hello"
    public var city: String = ""
    public var phone: String = ""
    public var name: String = ""
    public var basis: String = ""
    public var status: String = "Новая"
    public var date: String = ""
    public var object: String = ""
    public var detail: String = ""
    public var handled: Bool = false
    public var memo: String = ""

    public var id: String { phone }

    enum CodingKeys: String, CodingKey {
        case company = "Company"
        case script = "Script"
        case city = "City"
        case phone = "Phone"
        case name = "Name"
        case basis = "Basis"
        case status = "Status"
        case date = "Date"
        case object = "Object"
        case detail = "Detail"
        case handled = "Handled"
        case memo = "Memo"
    }

    public init(
        company: String = "",
        script: String = "hello",
        city: String = "",
        phone: String = "",
        name: String = "",
        basis: String = "",
        status: String = "Новая",
        date: String = "",
        object: String = "",
        detail: String = "",
        handled: Bool = false,
        memo: String = ""
    ) {
        self.company = company
        self.script = script
        self.city = city
        self.phone = phone
        self.name = name
        self.basis = basis
        self.status = status
        self.date = date
        self.object = object
        self.detail = detail
        self.handled = handled
        self.memo = memo
    }
}

public struct Entry: Codable, Identifiable, Equatable, Sendable {
    public var company: String = ""
    public var script: String = ""
    public var city: String = ""
    public var phone: String = ""
    public var name: String = ""
    public var basis: String = ""
    public var status: String = ""
    public var date: String = ""
    public var object: String = ""
    public var detail: String = ""
    public var handled: Bool = false
    public var memo: String = ""
    public var duration: Int = 0
    public var voice: String = ""
    public var path: [String] = []

    public var id: String { "\(phone)-\(date)-\(duration)-\(status)" }

    enum CodingKeys: String, CodingKey {
        case company = "Company"
        case script = "Script"
        case city = "City"
        case phone = "Phone"
        case name = "Name"
        case basis = "Basis"
        case status = "Status"
        case date = "Date"
        case object = "Object"
        case detail = "Detail"
        case handled = "Handled"
        case memo = "Memo"
        case duration = "Duration"
        case voice = "Voice"
        case path = "Path"
    }

    public init(person: Person, duration: Int, voice: String, path: [String]) {
        self.company = person.company
        self.script = person.script
        self.city = person.city
        self.phone = person.phone
        self.name = person.name
        self.basis = person.basis
        self.status = person.status
        self.date = person.date
        self.object = person.object
        self.detail = person.detail
        self.handled = person.handled
        self.memo = person.memo
        self.duration = duration
        self.voice = voice
        self.path = path
    }

    public var person: Person {
        Person(
            company: company, script: script, city: city, phone: phone, name: name,
            basis: basis, status: status, date: date, object: object, detail: detail,
            handled: handled, memo: memo
        )
    }
}

public struct LearnedNote: Codable, Identifiable, Equatable, Sendable {
    public var id: String = UUID().uuidString
    public var fileName: String
    public var date: String
    public var text: String
    public var durationSec: Int
    public var audioFile: String // optional 22050 Hz PCM clip for instant voice cloning

    public init(
        id: String = UUID().uuidString,
        fileName: String,
        date: String = timestampNow(),
        text: String,
        durationSec: Int = 0,
        audioFile: String = ""
    ) {
        self.id = id
        self.fileName = fileName
        self.date = date
        self.text = text
        self.durationSec = durationSec
        self.audioFile = audioFile
    }
}

public struct Book: Codable, Equatable, Sendable {
    public var clone: String = ""
    public var cloneBaseVoice: String = "dmitri"
    public var cloneTau: Double = 0.22
    public var settings: Settings = .defaults
    public var voice: String = "dmitri"
    public var own: [String: Bool] = [:]
    public var texts: [String: String] = [:]
    public var routes: [String: String] = [:]
    public var people: [Person] = []
    public var journal: [Entry] = []
    public var excluded: [String: Bool] = [:]
    public var extra: [String: String] = [:]
    public var learnedCalls: [LearnedCall] = []
    public var learnedPairs: [LearnedPair] = []
    public var learnedNotes: [LearnedNote] = []
    public var appleSpeechEnabled: Bool = true
    public var liveLLMEnabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case clone = "Clone"
        case cloneBaseVoice = "CloneBaseVoice"
        case cloneTau = "CloneTau"
        case settings = "Settings"
        case voice = "Voice"
        case own = "Own"
        case texts = "Texts"
        case routes = "Routes"
        case people = "People"
        case journal = "Journal"
        case excluded = "Excluded"
        case extra = "Extra"
        case learnedCalls = "LearnedCalls"
        case learnedPairs = "LearnedPairs"
        case learnedNotes = "LearnedNotes"
        case appleSpeechEnabled = "AppleSpeechEnabled"
        case liveLLMEnabled = "LiveLLMEnabled"
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clone = try c.decodeIfPresent(String.self, forKey: .clone) ?? ""
        cloneBaseVoice = try c.decodeIfPresent(String.self, forKey: .cloneBaseVoice) ?? "dmitri"
        cloneTau = try c.decodeIfPresent(Double.self, forKey: .cloneTau) ?? 0.22
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? .defaults
        voice = try c.decodeIfPresent(String.self, forKey: .voice) ?? "dmitri"
        own = try c.decodeIfPresent([String: Bool].self, forKey: .own) ?? [:]
        texts = try c.decodeIfPresent([String: String].self, forKey: .texts) ?? [:]
        routes = try c.decodeIfPresent([String: String].self, forKey: .routes) ?? [:]
        people = try c.decodeIfPresent([Person].self, forKey: .people) ?? []
        journal = try c.decodeIfPresent([Entry].self, forKey: .journal) ?? []
        excluded = try c.decodeIfPresent([String: Bool].self, forKey: .excluded) ?? [:]
        extra = try c.decodeIfPresent([String: String].self, forKey: .extra) ?? [:]
        learnedCalls = try c.decodeIfPresent([LearnedCall].self, forKey: .learnedCalls) ?? []
        learnedPairs = try c.decodeIfPresent([LearnedPair].self, forKey: .learnedPairs) ?? []
        learnedNotes = try c.decodeIfPresent([LearnedNote].self, forKey: .learnedNotes) ?? []
        appleSpeechEnabled = try c.decodeIfPresent(Bool.self, forKey: .appleSpeechEnabled) ?? true
        liveLLMEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveLLMEnabled) ?? true
    }
}

public struct ImportResult: Equatable, Sendable {
    public var added: Int = 0
    public var duplicates: Int = 0
    public var blocked: Int = 0
    public var invalid: Int = 0
    public var lines: [Int] = []
}

public struct CallOutcome: Equatable, Sendable {
    public var status: String = ""
    public var detail: String = ""
    public var object: String = ""

    public init(status: String = "", detail: String = "", object: String = "") {
        self.status = status
        self.detail = detail
        self.object = object
    }
}

public struct ActivityState: Equatable, Sendable {
    public var active: Bool = false
    public var kind: String = ""
    public var number: String = ""
    public var phase: String = ""
    public var result: String = ""
    public var trace: [String] = []
    public var seconds: Int = 0
    public var started: Date = Date()
}

// MARK: - Text & Phone Normalization

public func norm(_ s: String) -> String {
    var out = ""
    out.reserveCapacity(s.count)
    var prevSpace = true
    for scalar in s.lowercased().unicodeScalars {
        if scalar == "ё" {
            out.append("е")
            prevSpace = false
        } else if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
            out.unicodeScalars.append(scalar)
            prevSpace = false
        } else if !prevSpace {
            out.append(" ")
            prevSpace = true
        }
    }
    if out.last == " " {
        out.removeLast()
    }
    return out
}

public func short(_ s: String, _ maxLen: Int) -> String {
    let collapsed = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if collapsed.count <= maxLen { return collapsed }
    return String(collapsed.prefix(maxLen))
}

public func normalizePhone(_ raw: String) -> String {
    let stripChars: Set<Character> = [" ", "-", "–", "‑", "—", "(", ")", "\u{00A0}", "\u{202F}"]
    var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    p.removeAll { stripChars.contains($0) }
    if p.hasPrefix("+") {
        if !p.hasPrefix("+7") || p.count != 12 { return "" }
        p.removeFirst()
    }
    if p.count == 11 && (p.hasPrefix("7") || p.hasPrefix("8")) {
        p.removeFirst()
    }
    guard p.count == 10 else { return "" }
    let bytes = Array(p.utf8)
    guard let first = bytes.first, first == 51 || first == 52 || first == 56 || first == 57 else {
        return ""
    }
    for b in bytes {
        if b < 48 || b > 57 { return "" }
    }
    return "7" + p
}

public func formatPhone(_ n: String) -> String {
    guard n.count == 11, n.hasPrefix("7"), n.allSatisfy(\.isNumber) else { return n }
    let chars = Array(n)
    return "+7 (\(String(chars[1...3]))) \(String(chars[4...6]))-\(String(chars[7...8]))-\(String(chars[9...10]))"
}

public func formatClock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return String(format: "%02d:%02d", s / 60, s % 60)
}

public func timestampNow() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "ru_RU")
    f.dateFormat = "dd.MM.yyyy HH:mm:ss"
    return f.string(from: Date())
}

public func normalizeCompany(_ s: String) -> String {
    let prefixes: Set<String> = ["ооо", "ип", "ао", "пао", "зао", "оао"]
    var words = norm(s).split(separator: " ").map(String.init)
    while let first = words.first, prefixes.contains(first) {
        words.removeFirst()
    }
    return words.joined()
}

public func scriptID(_ s: String) -> String {
    switch norm(s) {
    case "магазин", "retail": return "retail"
    case "жилье", "дом", "квартира", "home": return "home"
    default: return "hello"
    }
}

public func regionOf(_ t: String) -> String {
    let padded = " " + norm(t) + " "
    let patterns: [(String, [String])] = [
        ("msk", [" моск", " подмоск", " мск ", " мо "]),
        ("spb", [" петербург", " санкт петербург", " спб ", " питер"]),
        ("south", [" юфо ", " южн", " краснодар", " ростов на дону", " сочи ", " волгоград", " астрахан", " ростове "]),
    ]
    for (id, words) in patterns {
        for w in words where padded.contains(w) {
            return id
        }
    }
    return ""
}
