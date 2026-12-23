import Foundation
import AVFoundation
import CoreGraphics
import Speech

// Keep temporary allocations from the five startup loaders from overlapping.
let modelStartupQueue = DispatchQueue(label: "neva.models.startup", qos: .userInitiated,
                                      autoreleaseFrequency: .workItem)

// MARK: - Vosk Offline Russian Speech Recognition (Expanded 400+ Security & Sales Vocabulary)

public final class VoskDecoder {
    private let handle: OpaquePointer
    private var lastSample: Int16 = 0

    fileprivate init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        vosk_recognizer_free(handle)
    }

    public func feed(_ pcm8k: [Int16]) throws -> String {
        guard !pcm8k.isEmpty else { return "" }
        var out = [Int16](repeating: 0, count: pcm8k.count * 2)
        for i in 0..<pcm8k.count {
            let x = pcm8k[i]
            out[2 * i] = Int16((Int32(x) + Int32(lastSample)) / 2)
            out[2 * i + 1] = x
            lastSample = x
        }
        let status = out.withUnsafeBufferPointer { buf -> Int32 in
            guard let ptr = buf.baseAddress else { return 0 }
            return vosk_recognizer_accept_waveform_s(handle, ptr, Int32(buf.count))
        }
        if status == -1 {
            throw NevaError("Ошибка обработки звука.")
        }
        if status == 1, let cStr = vosk_recognizer_result(handle) {
            return Self.extractText(String(cString: cStr))
        }
        return ""
    }

    public func finish() -> String {
        guard let cStr = vosk_recognizer_final_result(handle) else { return "" }
        return Self.extractText(String(cString: cStr))
    }

    private static func extractText(_ jsonStr: String) -> String {
        struct VoskResult: Decodable { let text: String? }
        guard let data = jsonStr.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(VoskResult.self, from: data) else {
            return ""
        }
        return decoded.text ?? ""
    }
}

public final class VoskEngine {
    public static let shared = VoskEngine()
    private let lock = NSLock()
    private var model: OpaquePointer?

    private init() {}

    public func loadModel(bundleDir: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        if model != nil { return }
        vosk_set_log_level(-2)
        let modelPath = bundleDir.appendingPathComponent("ru").path
        guard let m = modelPath.withCString({ vosk_model_new($0) }) else {
            throw NevaError("Не удалось открыть встроенную модель Vosk.")
        }
        model = m
    }

    public var isLoaded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return model != nil
    }

    public func newGrammarDecoder(extras: [String: String], bundleDir: URL) throws -> VoskDecoder {
        try loadModel(bundleDir: bundleDir)
        lock.lock()
        let m = model
        lock.unlock()
        guard let m else { throw NevaError("Не удалось открыть встроенную модель Vosk.") }

        var phrases = voskDictionary.split(separator: "\n").map(String.init)
        for words in extras.values {
            for w in words.split(separator: ",") {
                let n = norm(String(w))
                if !n.isEmpty { phrases.append(n) }
            }
        }
        let grmData = (try? JSONEncoder().encode(phrases)) ?? Data("[]".utf8)
        let grmStr = String(data: grmData, encoding: .utf8) ?? "[]"
        guard let rec = grmStr.withCString({ vosk_recognizer_new_grm(m, 16000.0, $0) }) else {
            throw NevaError("Ошибка запуска распознавания речи.")
        }
        return VoskDecoder(handle: rec)
    }

    public func newOpenDecoder(bundleDir: URL) throws -> VoskDecoder {
        try loadModel(bundleDir: bundleDir)
        lock.lock()
        let m = model
        lock.unlock()
        guard let m else { throw NevaError("Не удалось открыть встроенную модель Vosk.") }
        guard let rec = vosk_recognizer_new(m, 16000.0) else {
            throw NevaError("Не удалось запустить распознавание свободной речи.")
        }
        return VoskDecoder(handle: rec)
    }

    public func recognizePCM8k(_ raw: Data, bundleDir: URL) throws -> String {
        let dec = try newOpenDecoder(bundleDir: bundleDir)
        let count = raw.count / 2
        var samples = [Int16](repeating: 0, count: count)
        raw.withUnsafeBytes { buf in
            let ptr = buf.bindMemory(to: Int16.self)
            for i in 0..<count { samples[i] = Int16(littleEndian: ptr[i]) }
        }
        var words: [String] = []
        var offset = 0
        while offset < samples.count {
            let end = min(samples.count, offset + 800)
            let s = try dec.feed(Array(samples[offset..<end]))
            if !s.isEmpty { words.append(s) }
            offset = end
        }
        let tail = dec.finish()
        if !tail.isEmpty { words.append(tail) }
        return words.joined(separator: " ")
    }
}

private let voskDictionary = """
да
да удобно
да конечно
да говорите
да слушаю
да можно
можно
можно сейчас
конечно
хорошо
давайте
да хочу
очень хочется
согласен
согласна
интересно
готов
алло
здравствуйте
добрый день
а кто это
извините
пожалуйста
спасибо
не знаю
ктс
ос
ктс ос
ктс и ос
мне нужно ктс
мне нужна ктс
мне нужно ктс ос
нужна ктс и ос
нужна ктс
нужна ос
опс
охранно пожарная
пожарная сигнализация
пожарка
тревожная кнопка
тревожную кнопку
тревожка
охранная сигнализация
охранную сигнализацию
охранка
сигналка
скуд
контроль доступа
магнитный замок
домофон
турникет
гбр
группа быстрого реагирования
экипаж
наряд
чоп
кп
коммерческое предложение
скиньте кп
отправьте кп
пришлите кп
в ватсап
на ватсап
в телеграм
на почту
пришлите прайс
руководитель
управляющий
директор
я руководитель
я директор
я управляющий
я собственник
я владелец
я секретарь
я администратор
директора нет
руководителя нет
управляющего нет
а по какому вопросу
что передать
я передам
квартира
квартиру
в квартире
у меня квартира
у меня дом
дом
частный дом
загородный дом
для дома
на даче
дачу
коттедж
офис
магазин
на склад
склад
помещение
коммерческий объект
кафе
салон
ресторан
аптека
павильон
у нас бизнес
охранять
охрану
уже есть охрана
у нас уже есть охрана
у меня есть охрана
другая компания
уже подключена сигнализация
уже стоит сигнализация
уже подключены
у нас другой чоп
мы под охраной
уже охраняют
у меня уже стоит
переподключить
оставить датчики
свое оборудование
это слишком дорого
очень дорого
это дорого
дороговато
сколько стоит
а сколько это будет стоить
сколько стоит охрана
сколько стоит ктс
сколько стоит ос
сколько стоит ктс ос
цена
какая цена
по цене
какая стоимость
сколько в месяц
сколько платить
дешевле
сколько денег
нет денег
какие тарифы
рассрочка
аренда
сейчас занят
я занят
занята
мне неудобно говорить
сейчас неудобно
мне сейчас не удобно
не могу говорить
нет времени
я за рулём
давайте позже
не сейчас
перезвоните позже
позвоните позже
я подумаю
надо подумать
посоветуюсь с директором
посоветуюсь с партнером
не хочу чтобы вы мне звонили
руки заняты
какая заявка
перезвоните мне пожалуйста
перезвоните завтра
пусть позвонит специалист
позовите оператора
соедините с менеджером
хочу поговорить с человеком
нет
нет спасибо
не надо
не нужно
мне не интересно
мне неинтересно
мне это не нужно
не хочу
не готов
не актуально
не согласен
отказываюсь
до свидания
больше не звоните мне
не надо мне звонить
не звоните
мне больше не звоните
не звони
перестаньте звонить
не беспокойте меня
удалите мой номер
уберите номер из базы
я не оставлял заявку
никакой заявки не оставляла
вы ошиблись номером
откуда у вас мой номер
оставьте сообщение после сигнала
абонент недоступен
автоответчик
вам отвечает голосовой помощник
москва
в москве
московская область
в московской области
питер
санкт петербург
в петербурге
краснодар
ростов
сочи
волгоград
южный федеральный округ
сколько стоит в москве
сколько стоит в месяц
сколько стоит охрана магазина
у меня магазин
как работает сигнализация
как быстро приедет группа
видеонаблюдение
камеры
защита входа
пультовая охрана
пост охраны
физическая охрана
охранник
у меня есть собака
у меня есть кошка
что если отключат свет
нет интернета
до связи
всего доброго
всего хорошего
пока
спасибо до свидания
да давайте
да подготовьте расчет
отправляйте
скидывайте
присылайте
завтра утром
завтра вечером
сегодня вечером
после обеда
[unk]
"""

// MARK: - Apple On-Device Neural Speech Recognizer (iOS Speech.framework, 100% offline when on-device available)

public final class AppleSpeechEngine {
    public static let shared = AppleSpeechEngine()

    public static let securityContextStrings: [String] = [
        "КТС", "ОС", "КТС ОС", "ОПС", "ГБР", "ЧОП", "СКУД", "НЕВА", "КП",
        "тревожная кнопка", "охранная сигнализация", "пожарная сигнализация",
        "пультовая охрана", "видеонаблюдение", "физическая охрана", "датчики движения",
        "переподключение", "WhatsApp", "Telegram", "руководитель", "управляющий",
        "коммерческое предложение", "бесплатный аудит", "рассрочка", "абонентская плата",
    ]

    private init() {}

    public var isOnDeviceAvailable: Bool {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let rec = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")) else {
            return false
        }
        return rec.isAvailable && rec.supportsOnDeviceRecognition
    }

    public func requestAuthorizationIfNeeded(completion: @escaping (Bool) -> Void = { _ in }) {
        let cur = SFSpeechRecognizer.authorizationStatus()
        if cur == .authorized {
            completion(true)
            return
        }
        if cur == .denied || cur == .restricted {
            completion(false)
            return
        }
        SFSpeechRecognizer.requestAuthorization { status in
            completion(status == .authorized)
        }
    }

    /// Transcribes an 8 kHz Int16 mono PCM buffer offline using Apple's Neural Engine SFSpeechRecognizer.
    /// Returns nil if on-device recognition is unavailable or fails (caller falls back to Vosk).
    public func recognizePCM8kOffline(_ pcm8k: Data, extraContext: [String] = [], timeoutSeconds: Double = 6.0) -> String? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            return nil
        }

        let sampleCount = pcm8k.count / 2
        guard sampleCount >= 800 else { return nil }

        // Upsample 8 kHz -> 16 kHz Float32 AVAudioPCMBuffer for Apple Speech
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(sampleCount * 2)),
              let ch = buf.floatChannelData?[0] else {
            return nil
        }
        buf.frameLength = AVAudioFrameCount(sampleCount * 2)
        pcm8k.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            var prev: Float = 0
            for i in 0..<sampleCount {
                let x = Float(Int16(littleEndian: ptr[i])) / 32768.0
                ch[2 * i] = (prev + x) * 0.5
                ch[2 * i + 1] = x
                prev = x
            }
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        request.contextualStrings = Self.securityContextStrings + extraContext
        request.append(buf)
        request.endAudio()

        let sem = DispatchSemaphore(value: 0)
        var bestText: String?
        var signaled = false

        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                bestText = result.bestTranscription.formattedString
                if result.isFinal && !signaled {
                    signaled = true
                    sem.signal()
                }
            } else if error != nil && !signaled {
                signaled = true
                sem.signal()
            }
        }

        if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            task.cancel()
        }
        let trimmed = bestText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Hybrid offline recognition:
    /// 1) 240M Sber GigaAM-v3 Punct CTC (best Russian telephony & call accuracy!)
    /// 2) Apple On-Device Neural Speech (ru-RU)
    /// 3) Vosk Small RU (always-available fallback)
    public func recognizeHybridOffline(pcm8k: Data, bundleDir: URL, useAppleSpeech: Bool, extraContext: [String] = []) throws -> String {
        if let gigaText = GigaAMRecognizer.shared.recognizePCM(pcm8k, sampleRate: 8000), !gigaText.isEmpty {
            return gigaText
        }
        if useAppleSpeech, let appleText = recognizePCM8kOffline(pcm8k, extraContext: extraContext), !appleText.isEmpty {
            return appleText
        }
        return try VoskEngine.shared.recognizePCM8k(pcm8k, bundleDir: bundleDir)
    }
}

// MARK: - NEVA 6.0 Ultra: 240M Russian ASR (Sber GigaAM-v3 Punct CTC via sherpa-onnx)

public final class GigaAMRecognizer: @unchecked Sendable {
    public static let shared = GigaAMRecognizer()
    private let lock = NSLock()
    private var _status: Int = 0 // 0=idle, 1=loading, 2=ready, -1=unavailable

    private init() {}

    public var status: Int {
        lock.lock()
        defer { lock.unlock() }
        return _status
    }

    public var isReady: Bool {
        status == 2 && isGigaAMReady() != 0
    }

    public func start(bundleDir: URL, onStatusChange: @escaping (Int) -> Void) {
        lock.lock()
        if _status == 1 || _status == 2 {
            lock.unlock()
            return
        }
        _status = 1
        lock.unlock()
        onStatusChange(1)

        let dir = bundleDir.appendingPathComponent("gigaam", isDirectory: true)
        modelStartupQueue.async {
            let modelFile = dir.appendingPathComponent("model.int8.onnx")
            guard FileManager.default.fileExists(atPath: modelFile.path) else {
                self.setStatus(-1, onStatusChange)
                return
            }
            let ok = dir.path.withCString { loadGigaAM($0) }
            self.setStatus(ok != 0 ? 2 : -1, onStatusChange)
        }
    }

    private func setStatus(_ s: Int, _ cb: @escaping (Int) -> Void) {
        lock.lock()
        _status = s
        lock.unlock()
        cb(s)
    }

    public func recognizePCM(_ rawPCM: Data, sampleRate: Int = 8000) -> String? {
        guard isReady, rawPCM.count >= 1600 else { return nil }
        let sampleCount = rawPCM.count / 2
        var samples = [Int16](repeating: 0, count: sampleCount)
        rawPCM.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                samples[i] = Int16(littleEndian: ptr[i])
            }
        }
        var outBuf = [CChar](repeating: 0, count: 4096)
        let written: Int32 = samples.withUnsafeBufferPointer { sBuf in
            outBuf.withUnsafeMutableBufferPointer { oBuf in
                guard let sp = sBuf.baseAddress, let op = oBuf.baseAddress else { return 0 }
                return recognizeGigaAM(sp, Int32(sampleCount), Int32(sampleRate), op, Int32(oBuf.count))
            }
        }
        guard written > 0 else { return nil }
        let text = String(cString: outBuf).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

// MARK: - NEVA 6.0 Ultra: 494M Russian Sales LLM (Vikhr-Qwen-2.5-0.5B-instruct via llama.cpp)

public final class LocalSalesLLM: @unchecked Sendable {
    public static let shared = LocalSalesLLM()
    private let lock = NSLock()
    private var _status: Int = 0 // 0=idle, 1=loading, 2=ready, -1=unavailable

    private init() {}

    public var status: Int {
        lock.lock()
        defer { lock.unlock() }
        return _status
    }

    public var isReady: Bool {
        status == 2 && isSalesLLMReady() != 0
    }

    public func start(bundleDir: URL, onStatusChange: @escaping (Int) -> Void) {
        lock.lock()
        if _status == 1 || _status == 2 {
            lock.unlock()
            return
        }
        _status = 1
        lock.unlock()
        onStatusChange(1)

        let modelURL = bundleDir.appendingPathComponent("llm/vikhr-0.5b-q4_k_m.gguf")
        modelStartupQueue.async {
            guard FileManager.default.fileExists(atPath: modelURL.path) else {
                self.setStatus(-1, onStatusChange)
                return
            }
            let ok = modelURL.path.withCString { loadSalesLLM($0) }
            self.setStatus(ok != 0 ? 2 : -1, onStatusChange)
        }
    }

    private func setStatus(_ s: Int, _ cb: @escaping (Int) -> Void) {
        lock.lock()
        _status = s
        lock.unlock()
        cb(s)
    }

    public func generate(prompt: String, maxTokens: Int = 96, temperature: Float = 0.50) -> String? {
        guard isReady else { return nil }
        var outBuf = [CChar](repeating: 0, count: 4096)
        let written: Int32 = prompt.withCString { pPtr in
            outBuf.withUnsafeMutableBufferPointer { oBuf in
                guard let op = oBuf.baseAddress else { return 0 }
                return generateSalesReply(pPtr, Int32(maxTokens), temperature, op, Int32(oBuf.count))
            }
        }
        guard written > 0 else { return nil }
        let text = String(cString: outBuf).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

// MARK: - NEVA 6.0 Ultra: Live On-Device Neural Russian TTS (Piper VITS INT8 via sherpa-onnx)

public final class NeuralRussianTTS: @unchecked Sendable {
    public static let shared = NeuralRussianTTS()
    private let lock = NSLock()
    private var _bundleDir: URL?
    private var _status: Int = 0 // 0=idle, 1=loading, 2=ready, -1=unavailable

    private init() {}

    public var status: Int {
        lock.lock()
        defer { lock.unlock() }
        return _status
    }

    public var isReady: Bool {
        status == 2 && isNeuralTTSReady() != 0
    }

    public func configure(bundleDir: URL, initialVoice: String = "dmitri", onStatusChange: @escaping (Int) -> Void = { _ in }) {
        lock.lock()
        _bundleDir = bundleDir
        if _status == 1 || _status == 2 {
            lock.unlock()
            return
        }
        _status = 1
        lock.unlock()
        onStatusChange(1)

        let ttsDir = bundleDir.appendingPathComponent("tts", isDirectory: true)
        modelStartupQueue.async {
            let espeak = ttsDir.appendingPathComponent("espeak-ng-data", isDirectory: true)
            guard FileManager.default.fileExists(atPath: espeak.path) else {
                self.setStatus(-1, onStatusChange)
                return
            }
            let ok = ttsDir.path.withCString { dirPtr in
                initialVoice.withCString { vPtr in
                    loadNeuralTTS(dirPtr, vPtr)
                }
            }
            self.setStatus(ok != 0 ? 2 : -1, onStatusChange)
        }
    }

    private func setStatus(_ s: Int, _ cb: @escaping (Int) -> Void) {
        lock.lock()
        _status = s
        lock.unlock()
        cb(s)
    }

    public static func prepareRussianSpokenText(_ text: String) -> String {
        var t = text
            .replacingOccurrences(of: "«НЕВА»", with: "Нева")
            .replacingOccurrences(of: "«", with: "")
            .replacingOccurrences(of: "»", with: "")
            .replacingOccurrences(of: " — ", with: ", ")
            .replacingOccurrences(of: "КТС", with: "ка-тэ-эс")
            .replacingOccurrences(of: "ОПС", with: "о-пэ-эс")
            .replacingOccurrences(of: "ГБР", with: "гэ-бэ-эр")
            .replacingOccurrences(of: "СКУД", with: "скуд")
            .replacingOccurrences(of: "ЧОПом", with: "чопом")
            .replacingOccurrences(of: "ЧОПа", with: "чопа")
            .replacingOccurrences(of: "ЧОП", with: "чоп")
            .replacingOccurrences(of: "МЧС", with: "эм-чэ-эс")
            .replacingOccurrences(of: "ЮФО", with: "ю-эф-о")
            .replacingOccurrences(of: "WhatsApp", with: "ватсап")
            .replacingOccurrences(of: "Telegram", with: "телеграм")
            .replacingOccurrences(of: "₽", with: " рублей")
            .replacingOccurrences(of: "руб/мес", with: "рублей в месяц")
            .replacingOccurrences(of: "руб./мес.", with: "рублей в месяц")
            .replacingOccurrences(of: "руб.", with: "рублей")
        // Standalone abbreviations ОС and КП
        t = t.replacingOccurrences(of: #"\bОС\b"#, with: "о-эс", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\bКП\b"#, with: "ка-пэ", options: .regularExpression)
        return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func speedForEmotion(_ emotion: EmotionStyle) -> Float {
        switch emotion {
        case .friendly:   return 1.02
        case .empathetic: return 0.95
        case .confident:  return 1.03
        case .energetic:  return 1.07
        case .persuasive: return 1.04
        case .calm:       return 0.96
        }
    }

    /// Synthesizes lively, natural 22.05 kHz Russian neural speech directly on iPhone using Piper VITS INT8.
    public func synthesize22k(variant: String, text: String, emotion: EmotionStyle, bundleDir: URL? = nil) -> Data? {
        lock.lock()
        let root = bundleDir ?? _bundleDir
        lock.unlock()
        guard let root else { return nil }

        let ttsDir = root.appendingPathComponent("tts", isDirectory: true)
        guard FileManager.default.fileExists(atPath: ttsDir.path) else { return nil }

        let baseVoice = (variant == "denis" || variant == "natasha" || variant == "dmitri") ? variant : "dmitri"
        let loaded = ttsDir.path.withCString { dirPtr in
            baseVoice.withCString { vPtr in
                loadNeuralTTS(dirPtr, vPtr)
            }
        }
        guard loaded != 0 else { return nil }

        let spoken = Self.prepareRussianSpokenText(text)
        guard !spoken.isEmpty else { return nil }

        let cap = 22050 * 32
        var samples = [Int16](repeating: 0, count: cap)
        var sampleRate: Int32 = 22050
        let speed = Self.speedForEmotion(emotion)

        let produced: Int32 = spoken.withCString { tPtr in
            samples.withUnsafeMutableBufferPointer { sBuf in
                guard let sp = sBuf.baseAddress else { return 0 }
                return synthesizeNeuralTTS(tPtr, speed, sp, Int32(cap), &sampleRate)
            }
        }
        guard produced >= 2200 else { return nil }

        var out = Data(count: Int(produced) * 2)
        out.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: Int16.self)
            for i in 0..<Int(produced) {
                dst[i] = samples[i].littleEndian
            }
        }
        return out
    }

    /// Full live voice synthesis for LLM responses:
    /// Generates 22.05 kHz Piper Neural speech -> optionally applies OpenVoice V2 HD voice clone -> returns 8 kHz telephony PCM!
    public func synthesizeLiveReply8k(
        text: String,
        emotion: EmotionStyle,
        store: BookStore,
        speedPercent: Int = 100
    ) -> Data? {
        let activeVoice = store.speaker()
        let baseVoice = (activeVoice == "clone") ? store.book.cloneBaseVoice : activeVoice

        let raw22k: Data
        if let neural = synthesize22k(variant: baseVoice, text: text, emotion: emotion, bundleDir: store.bundleDir) {
            raw22k = neural
        } else if let sys = try? SystemTTS.synthesizeAppleOnly(variant: baseVoice, text: text, emotion: emotion) {
            raw22k = sys
        } else {
            return nil
        }

        let final22k: Data
        if activeVoice == "clone",
           store.cloneTargetEmbeddingURL() != nil,
           let cloned = try? VoiceCloner.convertSingleClip(raw22k, sampleRate: 22050, store: store) {
            final22k = cloned
        } else {
            final22k = raw22k
        }

        guard let pcm8k = try? telephonePCM(final22k) else { return nil }
        return tempoPCM(pcm8k, percent: speedPercent)
    }
}

// MARK: - RuBERT Tiny2 Semantic Search

public final class SemanticBrain {
    public static let shared = SemanticBrain()

    private let lock = NSLock()
    private var _status: Int = 0
    private var vocab: [String: Int64] = [:]
    private var baseEmbeddings: [String: [[Float]]] = [:]
    private var customCache: [String: [Float]] = [:]

    private init() {}

    public var status: Int {
        lock.lock()
        defer { lock.unlock() }
        return _status
    }

    public func start(bundleDir: URL, onStatusChange: @escaping (Int) -> Void) {
        lock.lock()
        if _status == 1 || _status == 2 {
            lock.unlock()
            return
        }
        _status = 1
        lock.unlock()
        onStatusChange(1)

        modelStartupQueue.async {
            let vocabURL = bundleDir.appendingPathComponent("vocab.txt")
            let examplesURL = bundleDir.appendingPathComponent("examples.json")
            guard let vocabText = try? String(contentsOf: vocabURL, encoding: .utf8),
                  let examplesData = try? Data(contentsOf: examplesURL),
                  let examplesMap = try? JSONDecoder().decode([String: String].self, from: examplesData) else {
                self.setStatus(-1, onStatusChange)
                return
            }
            let loaded = bundleDir.path.withCString { loadBrain($0) }
            guard loaded != 0 else {
                self.setStatus(-1, onStatusChange)
                return
            }

            var vMap: [String: Int64] = [:]
            for (idx, line) in vocabText.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                vMap[line.trimmingCharacters(in: .whitespacesAndNewlines)] = Int64(idx)
            }
            self.lock.lock()
            self.vocab = vMap
            self.lock.unlock()

            var base: [String: [[Float]]] = [:]
            for (id, pipeList) in examplesMap {
                var vecs: [[Float]] = []
                for phrase in pipeList.split(separator: "|") {
                    if let v = self.computeEmbedding(String(phrase), vocab: vMap) {
                        vecs.append(v)
                    }
                }
                base[id] = vecs
            }
            self.lock.lock()
            self.baseEmbeddings = base
            self._status = 2
            self.lock.unlock()
            onStatusChange(2)
        }
    }

    private func setStatus(_ s: Int, _ cb: @escaping (Int) -> Void) {
        lock.lock()
        _status = s
        lock.unlock()
        cb(s)
    }

    private func computeEmbedding(_ text: String, vocab: [String: Int64]) -> [Float]? {
        var ids: [Int64] = [2]
        for word in norm(text).split(separator: " ") {
            let chars = Array(word)
            var i = 0
            while i < chars.count {
                var j = chars.count
                var tokenID: Int64 = 1
                while j > i {
                    let sub = String(chars[i..<j])
                    let key = i > 0 ? "##" + sub : sub
                    if let found = vocab[key] {
                        tokenID = found
                        break
                    }
                    j -= 1
                }
                ids.append(tokenID)
                if j == i { break }
                i = j
            }
            if ids.count >= 48 { break }
        }
        if ids.count > 48 { ids = Array(ids.prefix(48)) }
        ids.append(3)

        var vec = [Float](repeating: 0, count: 312)
        let ok = ids.withUnsafeBufferPointer { idBuf -> Int32 in
            vec.withUnsafeMutableBufferPointer { outBuf -> Int32 in
                guard let ip = idBuf.baseAddress, let op = outBuf.baseAddress else { return 0 }
                return embedPhrase(ip, Int32(idBuf.count), op)
            }
        }
        guard ok != 0 else { return nil }
        var sumSq: Double = 0
        for x in vec { sumSq += Double(x * x) }
        if sumSq > 0 {
            let inv = Float(1.0 / sqrt(sumSq))
            for i in 0..<vec.count { vec[i] *= inv }
        }
        return vec
    }

    public func matchQuestion(_ text: String, extra: [String: String]) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard _status == 2 else { return "" }
        guard text.split(whereSeparator: \.isWhitespace).count >= 2 else { return "" }
        guard let q = computeEmbedding(short(text, 250), vocab: vocab) else { return "" }

        var scores: [String: Float] = [:]
        func rank(_ key: String, _ v: [Float]) {
            var dot: Float = 0
            for i in 0..<312 { dot += q[i] * v[i] }
            scores[key] = max(scores[key] ?? -1, dot)
        }

        for (k, vs) in baseEmbeddings {
            for v in vs { rank(k, v) }
        }
        for (k, words) in extra {
            guard findStep(k) != nil else { continue }
            for rawW in words.split(separator: ",") {
                let w = String(rawW)
                guard w.trimmingCharacters(in: .whitespaces).count >= 4 else { continue }
                let v: [Float]
                if let cached = customCache[w] {
                    v = cached
                } else if let computed = computeEmbedding(w, vocab: vocab) {
                    if customCache.count > 512 { customCache.removeAll() }
                    customCache[w] = computed
                    v = computed
                } else {
                    continue
                }
                rank(k, v)
            }
        }

        var best: Float = 0
        var second: Float = 0
        var result = ""
        for (k, x) in scores {
            if x > best {
                second = best
                best = x
                result = k
            } else if x > second {
                second = x
            }
        }
        if best > 0.65 && (best - second) > 0.03 {
            return result
        }
        return ""
    }
}

// MARK: - Upgraded OpenVoice V2 Voice Cloner (Wideband 22.05 kHz, VAD, Averaged Embeddings, tau=0.22)

public enum VoiceCloner {
    public static func cloneVoice(
        referencePCM22k rawReference: Data,
        baseVoice: String,
        tau: Double,
        store: BookStore,
        onProgress: @escaping (Int, Int) -> Void
    ) throws -> String {
        // Automatically clean silence & select best speech chunk (works on 5s clips OR 10-minute recordings!)
        let cleanRef = UniversalAudioDecoder.extractCleanSpeechSegment(from: rawReference, maxOutputSeconds: 28.0)
        guard cleanRef.count >= 22050 * 2 * 4 && cleanRef.count % 2 == 0 else {
            throw NevaError("Нужно минимум 4–5 секунд чистой речи без музыки.")
        }

        var audible = 0
        cleanRef.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<(cleanRef.count / 2) {
                let v = Int16(littleEndian: ptr[i])
                if v > 300 || v < -300 { audible += 1 }
            }
        }
        guard audible >= 8000 else {
            throw NevaError("В записи слышно слишком мало речи. Запишите ближе к микрофону.")
        }

        // 1. Extract averaged 256-dim target speaker embedding
        var targetEmb = [Float](repeating: 0, count: 256)
        let embOK: Int32 = store.bundleDir.path.withCString { pathPtr in
            cleanRef.withUnsafeBytes { rawBuf in
                targetEmb.withUnsafeMutableBufferPointer { embBuf in
                    guard let sp = rawBuf.bindMemory(to: Int16.self).baseAddress,
                          let ep = embBuf.baseAddress else { return 0 }
                    return extractSpeakerEmbedding(pathPtr, sp, Int32(cleanRef.count / 2), 22050, ep)
                }
            }
        }
        guard embOK != 0 else {
            throw NevaError("Не удалось извлечь характеристики голоса. Проверьте качество записи.")
        }

        // 2. Load converter handle with target embedding
        let handle: UnsafeMutableRawPointer? = store.bundleDir.path.withCString { pathPtr in
            targetEmb.withUnsafeBufferPointer { embBuf in
                guard let ep = embBuf.baseAddress else { return nil }
                return newVoiceWithEmbedding(pathPtr, ep)
            }
        }
        guard let voiceHandle = handle else {
            throw NevaError("Не удалось открыть OpenVoice. Проверьте свободную память iPhone.")
        }
        defer { freeVoice(voiceHandle) }

        // 3. Build averaged source speaker embedding from wideband 22.05 kHz samples of the chosen base voice
        let safeBase = factorySpeakerOrder.contains(baseVoice) ? baseVoice : "dmitri"
        var srcConcat = Data()
        var srcSampleRate = 22050
        for sampleID in ["hello", "panel", "patrol", "hold_value", "kts_os"] {
            if let hdURL = store.hdFactoryURL(voice: safeBase, id: sampleID),
               let dec = try? UniversalAudioDecoder.decode(url: hdURL, targetRate: 22050, maxSeconds: 30, normalize: false) {
                srcConcat.append(dec.monoPCM)
            }
        }
        if srcConcat.count < 22050 * 2 * 4 {
            srcSampleRate = 8000
            srcConcat = Data()
            for sampleID in ["hello", "panel", "patrol", "agreement"] {
                if let d = try? store.clip(id: sampleID, forceVoice: safeBase, ignoreOwn: true) {
                    srcConcat.append(d)
                }
            }
        }
        var srcEmb = [Float](repeating: 0, count: 256)
        var hasSrcEmb = false
        if srcConcat.count >= srcSampleRate * 2 * 3 {
            let ok: Int32 = store.bundleDir.path.withCString { pathPtr in
                srcConcat.withUnsafeBytes { rawBuf in
                    srcEmb.withUnsafeMutableBufferPointer { embBuf in
                        guard let sp = rawBuf.bindMemory(to: Int16.self).baseAddress,
                              let ep = embBuf.baseAddress else { return 0 }
                        return extractSpeakerEmbedding(pathPtr, sp, Int32(srcConcat.count / 2), Int32(srcSampleRate), ep)
                    }
                }
            }
            hasSrcEmb = (ok != 0)
        }

        let folderName = "voice-\(UUID().uuidString.prefix(8).lowercased())"
        let dir = store.dataDir.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var keep = false
        defer {
            if !keep { try? FileManager.default.removeItem(at: dir) }
        }

        // Persist target_se.bin so future edits to custom starting speech / steps convert in ~1 sec!
        let embData = targetEmb.withUnsafeBytes { Data($0) }
        try store.saveDataFile(embData, to: dir.appendingPathComponent("target_se.bin"))

        let cap = 22050 * 36
        var outSamples = [Int16](repeating: 0, count: cap)
        let total = defaultScenario.count
        let clampedTau = Float(max(0.10, min(0.45, tau)))

        for (idx, s) in defaultScenario.enumerated() {
            onProgress(idx + 1, total)

            // Prefer 22.05 kHz HD master clip for dramatically cleaner OpenVoice output!
            let srcData: Data
            let srcRate: Int32
            if let customText = store.book.texts[s.id], !customText.isEmpty,
               let tts22k = try? SystemTTS.synthesize(variant: safeBase, text: customText, emotion: s.emotion) {
                srcData = tts22k
                srcRate = 22050
            } else if let hdURL = store.hdFactoryURL(voice: safeBase, id: s.id),
                      let dec = try? UniversalAudioDecoder.decode(url: hdURL, targetRate: 22050, maxSeconds: 35, normalize: false) {
                srcData = dec.monoPCM
                srcRate = 22050
            } else {
                srcData = try store.clip(id: s.id, forceVoice: safeBase, ignoreOwn: true)
                srcRate = 8000
            }

            let useAvgSrc = hasSrcEmb && (srcRate == Int32(srcSampleRate))
            let produced: Int32 = srcData.withUnsafeBytes { srcBuf in
                outSamples.withUnsafeMutableBufferPointer { dstBuf in
                    guard let sp = srcBuf.bindMemory(to: Int16.self).baseAddress,
                          let dp = dstBuf.baseAddress else { return 0 }
                    if useAvgSrc {
                        return srcEmb.withUnsafeBufferPointer { seBuf in
                            applyVoiceWithParams(voiceHandle, sp, Int32(srcData.count / 2), srcRate, seBuf.baseAddress, clampedTau, dp, Int32(cap))
                        }
                    } else {
                        return applyVoiceWithParams(voiceHandle, sp, Int32(srcData.count / 2), srcRate, nil, clampedTau, dp, Int32(cap))
                    }
                }
            }
            guard produced > 0 else {
                throw NevaError("Не удалось перенести голос на реплику «\(s.title)».")
            }
            let rawOut = outSamples.withUnsafeBytes { buf in
                Data(bytes: buf.baseAddress!, count: Int(produced) * 2)
            }
            let pcm8k = try telephonePCM(rawOut)
            try store.saveDataFile(pcm8k, to: dir.appendingPathComponent("\(s.id).pcm"))
        }
        keep = true
        return folderName
    }

    /// Converts a single PCM utterance (22.05 kHz or 8 kHz) into the active saved cloned voice.
    public static func convertSingleClip(_ raw: Data, sampleRate: Int32 = 22050, store: BookStore) throws -> Data {
        guard let embURL = store.cloneTargetEmbeddingURL(),
              let embData = try? Data(contentsOf: embURL),
              embData.count == 256 * MemoryLayout<Float>.size else {
            throw NevaError("Вектор голоса не найден.")
        }
        var targetEmb = [Float](repeating: 0, count: 256)
        _ = targetEmb.withUnsafeMutableBytes { embData.copyBytes(to: $0) }

        let handle: UnsafeMutableRawPointer? = store.bundleDir.path.withCString { pathPtr in
            targetEmb.withUnsafeBufferPointer { embBuf in
                guard let ep = embBuf.baseAddress else { return nil }
                return newVoiceWithEmbedding(pathPtr, ep)
            }
        }
        guard let voiceHandle = handle else {
            throw NevaError("Не удалось открыть OpenVoice.")
        }
        defer { freeVoice(voiceHandle) }

        let cap = 22050 * 36
        var outSamples = [Int16](repeating: 0, count: cap)
        let tau = Float(max(0.10, min(0.45, store.book.cloneTau)))
        let produced: Int32 = raw.withUnsafeBytes { srcBuf in
            outSamples.withUnsafeMutableBufferPointer { dstBuf in
                guard let sp = srcBuf.bindMemory(to: Int16.self).baseAddress,
                      let dp = dstBuf.baseAddress else { return 0 }
                return applyVoiceWithParams(voiceHandle, sp, Int32(raw.count / 2), sampleRate, nil, tau, dp, Int32(cap))
            }
        }
        guard produced > 0 else {
            throw NevaError("Не удалось озвучить изменённую фразу вашим голосом.")
        }
        return outSamples.withUnsafeBytes { Data(bytes: $0.baseAddress!, count: Int(produced) * 2) }
    }

    /// Re-clones a single factory step using its 22.05 kHz HD master clip (or 8 kHz fallback).
    public static func convertDefaultStep(id: String, store: BookStore) throws -> Data {
        let base = factorySpeakerOrder.contains(store.book.cloneBaseVoice) ? store.book.cloneBaseVoice : "dmitri"
        if let hdURL = store.hdFactoryURL(voice: base, id: id),
           let dec = try? UniversalAudioDecoder.decode(url: hdURL, targetRate: 22050, maxSeconds: 35, normalize: false) {
            return try convertSingleClip(dec.monoPCM, sampleRate: 22050, store: store)
        }
        let raw8k = try store.clip(id: id, forceVoice: base, ignoreOwn: true)
        return try convertSingleClip(raw8k, sampleRate: 8000, store: store)
    }
}

// MARK: - Emotional iOS System TTS (Prioritizes Apple Premium / Enhanced Neural Russian Voices!)

public enum SystemTTS {
    public static func bestRussianVoice(for variant: String) -> AVSpeechSynthesisVoice? {
        let allRu = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("ru") }
        guard !allRu.isEmpty else { return AVSpeechSynthesisVoice(language: "ru-RU") }

        let preferFemale = (variant == "natasha")
        let sorted = allRu.sorted { a, b in
            let qa = qualityRank(a.quality)
            let qb = qualityRank(b.quality)
            if qa != qb { return qa > qb }
            let aMatch = (a.gender == (preferFemale ? .female : .male)) ? 1 : 0
            let bMatch = (b.gender == (preferFemale ? .female : .male)) ? 1 : 0
            return aMatch > bMatch
        }
        return sorted.first ?? AVSpeechSynthesisVoice(language: "ru-RU")
    }

    public static func hasEnhancedRussianVoice() -> Bool {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("ru") }
            .contains { $0.quality == .enhanced || $0.quality == .premium }
    }

    private static func qualityRank(_ q: AVSpeechSynthesisVoiceQuality) -> Int {
        switch q {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    /// Synthesizes lively Russian speech at 22.05 kHz:
    /// Uses on-device Piper VITS Neural TTS first (warm, natural human Russian voice!),
    /// falling back to Apple Enhanced AVSpeechSynthesizer only if neural TTS is unavailable.
    public static func synthesize(variant: String, text: String, emotion: EmotionStyle = .confident) throws -> Data {
        if let neural = NeuralRussianTTS.shared.synthesize22k(variant: variant, text: text, emotion: emotion) {
            return neural
        }
        return try synthesizeAppleOnly(variant: variant, text: text, emotion: emotion)
    }

    public static func synthesizeAppleOnly(variant: String, text: String, emotion: EmotionStyle = .confident) throws -> Data {
        let normalized = NeuralRussianTTS.prepareRussianSpokenText(text)
        let sentences = splitSentences(normalized)
        guard !sentences.isEmpty else {
            throw NevaError("Введите текст реплики.")
        }

        var fullPCM = Data()
        for (idx, sentence) in sentences.enumerated() {
            let (pitch, rate) = prosody(variant: variant, emotion: emotion, sentence: sentence, index: idx)
            let chunk = try synthesizeSingle(sentence: sentence, variant: variant, pitch: pitch, rate: rate)
            fullPCM.append(chunk)
            if idx < sentences.count - 1 {
                let pauseMs: Double = sentence.hasSuffix("?") ? 170 : (emotion == .empathetic ? 185 : 120)
                let pauseBytes = Int(22050.0 * pauseMs / 1000.0) * 2
                fullPCM.append(Data(count: pauseBytes))
            }
        }
        guard fullPCM.count > 6000 else {
            throw NevaError("Установите русский голос в настройках iPhone или сократите реплику.")
        }
        return fullPCM
    }

    private static func splitSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "." || ch == "!" || ch == "?" {
                let t = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { result.append(t) }
                current = ""
            }
        }
        let rem = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rem.isEmpty { result.append(rem) }
        return result
    }

    private static func prosody(variant: String, emotion: EmotionStyle, sentence: String, index: Int) -> (pitch: Float, rate: Float) {
        var pitch: Float = (variant == "natasha") ? 1.04 : (variant == "denis" ? 0.98 : 0.93)
        var rate: Float = (variant == "denis") ? 0.50 : 0.48

        switch emotion {
        case .friendly:
            pitch += 0.03
            rate += 0.01
        case .empathetic:
            pitch -= 0.03
            rate -= 0.03
        case .confident:
            break
        case .energetic:
            pitch += 0.04
            rate += 0.03
        case .persuasive:
            pitch += 0.02
            rate += 0.01
        case .calm:
            pitch -= 0.02
            rate -= 0.02
        }

        // Dynamic intonation per sentence type
        if sentence.hasSuffix("?") {
            pitch += 0.04
            rate -= 0.01
        } else if sentence.hasSuffix("!") {
            pitch += 0.03
            rate += 0.02
        } else if index == 0 {
            pitch += 0.015
        }
        return (max(0.75, min(1.35, pitch)), max(0.38, min(0.60, rate)))
    }

    private static func synthesizeSingle(sentence: String, variant: String, pitch: Float, rate: Float) throws -> Data {
        let sem = DispatchSemaphore(value: 0)
        var collected = Data()
        var succeeded = false
        var signaled = false
        var speakerRef: AVSpeechSynthesizer?

        func finishSignal() {
            if !signaled {
                signaled = true
                sem.signal()
            }
        }

        DispatchQueue.main.async {
            let synth = AVSpeechSynthesizer()
            speakerRef = synth
            let utterance = AVSpeechUtterance(string: sentence)
            guard let voice = bestRussianVoice(for: variant) else {
                finishSignal()
                return
            }
            utterance.voice = voice
            utterance.pitchMultiplier = pitch
            utterance.rate = rate
            synth.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    if collected.count > 1000 { succeeded = true }
                    finishSignal()
                    return
                }
                let sampleRate = pcm.format.sampleRate
                let step = sampleRate / 22050.0
                let frames = Int(pcm.frameLength)
                let strideVal = pcm.stride
                if let fPtr = pcm.floatChannelData?[0] {
                    var j = 0.0
                    while j < Double(frames) {
                        let k = Int(j) * strideVal
                        let clamped = max(-1.0, min(1.0, fPtr[k]))
                        var val = Int16(clamped * 32000.0).littleEndian
                        withUnsafeBytes(of: &val) { collected.append(contentsOf: $0) }
                        j += step
                    }
                } else if let iPtr = pcm.int16ChannelData?[0] {
                    var j = 0.0
                    while j < Double(frames) {
                        let k = Int(j) * strideVal
                        var val = iPtr[k].littleEndian
                        withUnsafeBytes(of: &val) { collected.append(contentsOf: $0) }
                        j += step
                    }
                }
            }
        }

        let timedOut = sem.wait(timeout: .now() + 35) == .timedOut
        DispatchQueue.main.async {
            if timedOut { speakerRef?.stopSpeaking(at: .immediate) }
            speakerRef = nil
        }
        if timedOut || !succeeded {
            throw NevaError("Установите русский голос в настройках iPhone или сократите реплику.")
        }
        return collected
    }
}

// MARK: - Real Call Learning Analyzer (Diarization, Style Learning & Manager Voice Extraction)

public struct CallAnalysisOutput {
    public let call: LearnedCall
    public let pairs: [LearnedPair]
    public let note: LearnedNote?
    public let summary: String
}

public enum CallLearningAnalyzer {

    public static func analyzeCall(
        url: URL,
        store: BookStore,
        useAppleSpeech: Bool,
        onProgress: @escaping (String) -> Void
    ) throws -> CallAnalysisOutput {
        onProgress("Читаю файл «\(url.lastPathComponent)»…")
        let decoded8k = try UniversalAudioDecoder.decode(
            url: url,
            targetRate: 8000,
            maxSeconds: 900,
            normalize: true,
            extractStereoTracks: true
        )
        let decoded22k = try? UniversalAudioDecoder.decode(
            url: url,
            targetRate: 22050,
            maxSeconds: 900,
            normalize: true,
            extractStereoTracks: true
        )

        let callID = UUID().uuidString
        let rules = store.rules()
        let bDir = store.bundleDir

        struct RawTurn {
            let startSec: Double
            let endSec: Double
            let pcm8k: Data
            let pcm22k: Data?
            let hintRole: String?
        }

        var rawTurns: [RawTurn] = []
        var isDualTrack = false

        if let stereo = decoded8k.stereoChannels {
            let leftSegs = segmentByVAD(pcm8k: stereo.left, minSpeechSec: 0.45, minSilenceSec: 0.45, maxTurnSec: 16.0)
            let rightSegs = segmentByVAD(pcm8k: stereo.right, minSpeechSec: 0.45, minSilenceSec: 0.45, maxTurnSec: 16.0)
            isDualTrack = !leftSegs.isEmpty && !rightSegs.isEmpty && abs(leftSegs.count - rightSegs.count) < max(3, (leftSegs.count + rightSegs.count) / 2)
            if isDualTrack {
                let left22 = decoded22k?.stereoChannels?.left
                let right22 = decoded22k?.stereoChannels?.right
                for seg in leftSegs {
                    rawTurns.append(RawTurn(
                        startSec: seg.startSec,
                        endSec: seg.endSec,
                        pcm8k: slicePCM(stereo.left, rate: 8000, start: seg.startSec, end: seg.endSec),
                        pcm22k: left22.map { slicePCM($0, rate: 22050, start: seg.startSec, end: seg.endSec) },
                        hintRole: "CH_L"
                    ))
                }
                for seg in rightSegs {
                    rawTurns.append(RawTurn(
                        startSec: seg.startSec,
                        endSec: seg.endSec,
                        pcm8k: slicePCM(stereo.right, rate: 8000, start: seg.startSec, end: seg.endSec),
                        pcm22k: right22.map { slicePCM($0, rate: 22050, start: seg.startSec, end: seg.endSec) },
                        hintRole: "CH_R"
                    ))
                }
                rawTurns.sort { $0.startSec < $1.startSec }
            }
        }

        if rawTurns.isEmpty {
            let monoSegs = segmentByVAD(pcm8k: decoded8k.monoPCM, minSpeechSec: 0.45, minSilenceSec: 0.45, maxTurnSec: 16.0)
            for seg in monoSegs {
                rawTurns.append(RawTurn(
                    startSec: seg.startSec,
                    endSec: seg.endSec,
                    pcm8k: slicePCM(decoded8k.monoPCM, rate: 8000, start: seg.startSec, end: seg.endSec),
                    pcm22k: decoded22k.map { slicePCM($0.monoPCM, rate: 22050, start: seg.startSec, end: seg.endSec) },
                    hintRole: nil
                ))
            }
        }

        guard !rawTurns.isEmpty else {
            throw NevaError("Не удалось обнаружить речь в записи «\(url.lastPathComponent)».")
        }

        // Transcribe every turn with 240M Sber GigaAM-v3 -> Apple Neural Speech -> Vosk
        var turns: [LearnedTurn] = []
        var turnPCMs8k: [Data] = []
        var turnPCMs22k: [Data?] = []
        var turnHints: [String?] = []

        for (idx, rt) in rawTurns.enumerated() {
            let pct = Int(Double(idx + 1) / Double(rawTurns.count) * 100.0)
            let asrTag = GigaAMRecognizer.shared.isReady ? "GigaAM 240M" : "ASR"
            onProgress("Распознаю (\(asrTag)) · \(pct) % (\(idx + 1)/\(rawTurns.count))")
            guard rt.pcm8k.count >= 3200 else { continue }
            let txt = (try? AppleSpeechEngine.shared.recognizeHybridOffline(
                pcm8k: rt.pcm8k,
                bundleDir: bDir,
                useAppleSpeech: useAppleSpeech
            )) ?? ""
            let cleaned = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }

            let (_, st) = rules.next(flow: Flow(last: "hello"), input: cleaned) { t, ex in
                SemanticBrain.shared.matchQuestion(t, extra: ex)
            }
            let topicTitle = (st.id == "retry" || st.id == "finish") ? "" : st.title
            turns.append(LearnedTurn(
                role: rt.hintRole ?? "",
                text: cleaned,
                startSec: rt.startSec,
                endSec: rt.endSec,
                detectedTopic: topicTitle
            ))
            turnPCMs8k.append(rt.pcm8k)
            turnPCMs22k.append(rt.pcm22k)
            turnHints.append(rt.hintRole)
        }

        guard !turns.isEmpty else {
            throw NevaError("Не удалось распознать речь в записи «\(url.lastPathComponent)».")
        }

        assignSpeakerRoles(&turns, hints: turnHints)

        var managerVoice22k = Data()
        var managerWords = 0
        var managerSec = 0.0
        var objectionReplies = 0
        var pairs: [LearnedPair] = []

        for i in 0..<turns.count {
            let t = turns[i]
            if t.role == "Менеджер" {
                managerWords += t.text.split(whereSeparator: \.isWhitespace).count
                managerSec += max(0.3, t.endSec - t.startSec)
                if let p22 = turnPCMs22k[i], managerVoice22k.count < 22050 * 2 * 40 {
                    managerVoice22k.append(p22)
                }
            } else if i + 1 < turns.count && turns[i + 1].role == "Менеджер" {
                let clientText = t.text
                let mgrText = turns[i + 1].text
                guard clientText.count >= 4 && mgrText.count >= 8 else { continue }
                let (nextFlow, st) = rules.next(flow: Flow(last: "hello"), input: clientText) { txt, ex in
                    SemanticBrain.shared.matchQuestion(txt, extra: ex)
                }
                let rawStepID = !nextFlow.part.isEmpty ? nextFlow.part : st.id
                // Even if off-script ("retry"/"finish"), still learn it under "ask" so 494M LLM learns EVERY real Q&A!
                let stepID = (rawStepID == "retry" || rawStepID == "finish" || rawStepID == "hello") ? "ask" : rawStepID
                if ["hold_soft", "hold_value", "price", "price_roi", "other", "think", "later", "decline"].contains(stepID) {
                    objectionReplies += 1
                }
                let clipName = "pair-\(UUID().uuidString.prefix(8).lowercased()).pcm"
                let mgrPCM = turnPCMs8k[i + 1]
                var savedClip = ""
                if mgrPCM.count >= 4000 && mgrPCM.count <= 32 * 16000 {
                    if (try? store.saveDataFile(mgrPCM, to: store.learnedDir.appendingPathComponent(clipName))) != nil {
                        savedClip = clipName
                    }
                }
                pairs.append(LearnedPair(
                    clientPhrase: short(clientText, 160),
                    managerReply: short(mgrText, 320),
                    stepID: stepID,
                    audioClipName: savedClip,
                    applied: false
                ))
            }
        }

        // If this looks like a single-speaker voice message (or short voice note), also capture full 22k audio & LearnedNote for real-time LLM style memory!
        let isVoiceNote = !isDualTrack && (turns.count <= 3 || pairs.isEmpty)
        if managerVoice22k.count < 22050 * 2 * 4, let full22 = decoded22k?.monoPCM, full22.count >= 22050 * 2 * 4 {
            managerVoice22k = UniversalAudioDecoder.extractCleanSpeechSegment(from: full22, maxOutputSeconds: 32.0)
        }

        var managerAudioName = ""
        if managerVoice22k.count >= 22050 * 2 * 4 {
            let name = "mgr-\(callID.prefix(8).lowercased()).pcm"
            if (try? store.saveDataFile(managerVoice22k, to: store.learnedDir.appendingPathComponent(name))) != nil {
                managerAudioName = name
            }
        }

        var learnedNote: LearnedNote? = nil
        let combinedText = turns.map(\.text).joined(separator: " ")
        if isVoiceNote && combinedText.count >= 12 {
            learnedNote = LearnedNote(
                fileName: url.lastPathComponent,
                text: short(combinedText, 600),
                durationSec: Int(decoded8k.durationSeconds.rounded()),
                audioFile: managerAudioName
            )
        }

        let wpm: Int
        if managerSec >= 3.0 {
            wpm = Int((Double(managerWords) * 60.0 / managerSec).rounded())
        } else {
            let allWords = turns.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
            wpm = Int((Double(allWords) * 60.0 / max(1.0, decoded8k.durationSeconds)).rounded())
        }
        let recSpeed = max(90, min(110, Int((100.0 * Double(max(95, wpm)) / 145.0).rounded())))
        let detectedStyle = objectionReplies >= 3 ? 2 : (objectionReplies >= 1 ? 1 : 0)
        let styleLabel = detectedStyle == 2 ? "Агрессивный дожим" : (detectedStyle == 1 ? "Баланс 50/50" : "Мягкий")

        let call = LearnedCall(
            id: callID,
            fileName: url.lastPathComponent,
            durationSec: Int(decoded8k.durationSeconds.rounded()),
            wordsPerMin: wpm,
            recommendedSpeed: recSpeed,
            detectedStyle: detectedStyle,
            turns: turns,
            extractedPairsCount: pairs.count,
            managerAudioFile: managerAudioName
        )

        let summary = learnedNote != nil
            ? "Голосовое изучено ИИ (494M) в моменте! Запомнил манеру и фразы (\(turns.count) фрагм., \(wpm) слов/мин)."
            : "Звонок изучен ИИ (494M) в моменте! Реплик: \(turns.count) · Связок «Клиент → Вы»: \(pairs.count) · Темп: \(wpm) слов/мин · Стиль: \(styleLabel)."
        return CallAnalysisOutput(call: call, pairs: pairs, note: learnedNote, summary: summary)
    }

    private struct VADSegment {
        let startSec: Double
        let endSec: Double
    }

    private static func segmentByVAD(pcm8k: Data, minSpeechSec: Double, minSilenceSec: Double, maxTurnSec: Double) -> [VADSegment] {
        let totalSamples = pcm8k.count / 2
        let frameLen = 160 // 20 ms at 8000 Hz
        guard totalSamples >= frameLen * 15 else { return [] }

        var rms = [Float](repeating: 0, count: totalSamples / frameLen)
        var peak: Float = 0
        pcm8k.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for f in 0..<rms.count {
                var e: Double = 0
                let base = f * frameLen
                for j in 0..<frameLen {
                    let v = Double(Int16(littleEndian: ptr[base + j])) / 32768.0
                    e += v * v
                }
                let r = Float(sqrt(e / Double(frameLen)))
                rms[f] = r
                if r > peak { peak = r }
            }
        }
        guard peak > 0.005 else { return [] }
        let thresh = max(0.015, peak * 0.10)
        let silenceFrames = Int(minSilenceSec / 0.02)
        let maxFrames = Int(maxTurnSec / 0.02)
        let minSpeechFrames = Int(minSpeechSec / 0.02)

        var segs: [VADSegment] = []
        var inSpeech = false
        var startFrame = 0
        var lastVoiced = 0

        for i in 0..<rms.count {
            let voiced = rms[i] >= thresh
            if voiced {
                if !inSpeech {
                    inSpeech = true
                    startFrame = max(0, i - 3)
                }
                lastVoiced = i
                if (i - startFrame) >= maxFrames {
                    segs.append(VADSegment(startSec: Double(startFrame) * 0.02, endSec: Double(i) * 0.02))
                    inSpeech = false
                }
            } else if inSpeech && (i - lastVoiced) >= silenceFrames {
                let endFrame = min(rms.count, lastVoiced + 5)
                if (endFrame - startFrame) >= minSpeechFrames {
                    segs.append(VADSegment(startSec: Double(startFrame) * 0.02, endSec: Double(endFrame) * 0.02))
                }
                inSpeech = false
            }
        }
        if inSpeech {
            let endFrame = min(rms.count, lastVoiced + 5)
            if (endFrame - startFrame) >= minSpeechFrames {
                segs.append(VADSegment(startSec: Double(startFrame) * 0.02, endSec: Double(endFrame) * 0.02))
            }
        }
        return segs
    }

    private static func slicePCM(_ pcm: Data, rate: Int, start: Double, end: Double) -> Data {
        let sByte = max(0, min(pcm.count, Int(start * Double(rate)) * 2))
        let eByte = max(sByte, min(pcm.count, Int(end * Double(rate)) * 2))
        return pcm.subdata(in: sByte..<eByte)
    }

    private static func assignSpeakerRoles(_ turns: inout [LearnedTurn], hints: [String?]) {
        func managerScore(_ text: String) -> Int {
            let n = " " + norm(text) + " "
            var score = 0
            let mgrWords = ["добрый день", "меня зовут", "компания", "нева", "звоню", "подскажите", "руководител", "управляющ", "расчет", "предлага", "бесплатн", "экипаж", "подключ", "скину", "отправлю", "инженер"]
            let cliWords = ["дорого", "не надо", "не нужно", "не интересно", "уже есть", "подумаю", "занят", "сколько стоит", "перезвоните", "не звоните", "у меня", "у нас"]
            for w in mgrWords where n.contains(w) { score += 2 }
            for w in cliWords where n.contains(w) { score -= 2 }
            return score
        }

        // If stereo channels were tagged CH_L / CH_R, determine which channel is Manager globally
        if hints.contains("CH_L") && hints.contains("CH_R") {
            var leftScore = 0
            var rightScore = 0
            for i in 0..<turns.count {
                let sc = managerScore(turns[i].text)
                if hints[i] == "CH_L" { leftScore += sc }
                if hints[i] == "CH_R" { rightScore += sc }
            }
            let leftIsManager = leftScore >= rightScore
            for i in 0..<turns.count {
                if hints[i] == "CH_L" { turns[i].role = leftIsManager ? "Менеджер" : "Клиент" }
                else { turns[i].role = leftIsManager ? "Клиент" : "Менеджер" }
            }
            return
        }

        // Mono diarization: score cues + natural alternating conversation flow
        var prevRole = "Клиент"
        for i in 0..<turns.count {
            let sc = managerScore(turns[i].text)
            let role: String
            if sc > 0 { role = "Менеджер" }
            else if sc < 0 { role = "Клиент" }
            else { role = (prevRole == "Менеджер") ? "Клиент" : "Менеджер" }
            turns[i].role = role
            prevRole = role
        }
    }
}

// MARK: - Audio Playback Helper & Mic Recorder

public enum AudioHelper {
    public static func pcm8kToWav(_ pcm: Data) -> Data {
        var wav = Data("RIFF".utf8)
        func appendLE(_ value: Int, bytes: Int = 4) {
            for i in 0..<bytes {
                wav.append(UInt8(truncatingIfNeeded: value >> (8 * i)))
            }
        }
        appendLE(pcm.count + 36)
        wav.append(Data("WAVEfmt ".utf8))
        appendLE(16)
        appendLE(1, bytes: 2)
        appendLE(1, bytes: 2)
        appendLE(8000)
        appendLE(16000)
        appendLE(2, bytes: 2)
        appendLE(16, bytes: 2)
        wav.append(Data("data".utf8))
        appendLE(pcm.count)
        wav.append(pcm)
        return wav
    }

    public static func joinPCMClips(_ clips: [Data]) -> Data {
        var out = Data()
        for clip in clips where !clip.isEmpty {
            if !out.isEmpty { out.append(Data(count: 1920)) }
            out.append(clip)
        }
        return out
    }

    public static func readAudioFile(url: URL, targetRate: Double = 8000, maxSeconds: Double = 30, normalize: Bool = true) throws -> Data {
        let dec = try UniversalAudioDecoder.decode(url: url, targetRate: targetRate, maxSeconds: maxSeconds, normalize: normalize)
        return dec.monoPCM
    }

    public static func waveformBars(from pcm8k: Data, count: Int = 60) -> [CGFloat] {
        let samples = pcm8k.count / 2
        guard samples >= count else {
            var fallback: [CGFloat] = []
            fallback.reserveCapacity(count)
            for i in 0..<count {
                let x = Double(i)
                let a = abs(sin(x * 2.1))
                let s = sin(x * 0.25)
                let b = 0.4 + 0.6 * s * s
                fallback.append(CGFloat(0.15 + 0.55 * a * b))
            }
            return fallback
        }
        let step = max(1, samples / count)
        var bars: [CGFloat] = []
        bars.reserveCapacity(count)
        pcm8k.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<count {
                var mx: Int32 = 0
                let s = i * step
                let e = min(samples, s + step)
                for j in s..<e {
                    let v = abs(Int32(Int16(littleEndian: ptr[j])))
                    if v > mx { mx = v }
                }
                let h = min(1.0, sqrt(Double(mx) / 30000.0))
                bars.append(CGFloat(max(0.08, h)))
            }
        }
        return bars
    }
}

public final class MicRecorder: NSObject {
    private var recorder: AVAudioRecorder?
    private var tempURL: URL?

    public var isRecording: Bool { recorder?.isRecording ?? false }

    public func start(sampleRate: Double = 8000) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("neva-rec-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let rec = try AVAudioRecorder(url: url, settings: settings)
        rec.isMeteringEnabled = true
        guard rec.record() else {
            throw NevaError("Нет доступа к микрофону. Разрешите доступ в настройках iPhone.")
        }
        self.recorder = rec
        self.tempURL = url
    }

    public func currentPower() -> CGFloat {
        guard let rec = recorder, rec.isRecording else { return 0.1 }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0)
        let linear = max(0.08, min(1.0, (Double(db) + 50.0) / 50.0))
        return CGFloat(linear)
    }

    public func stopAndReadPCM(targetRate: Double = 8000, maxSeconds: Double = 35) throws -> Data {
        recorder?.stop()
        recorder = nil
        defer {
            if let u = tempURL { try? FileManager.default.removeItem(at: u) }
            tempURL = nil
        }
        guard let url = tempURL else {
            throw NevaError("Запись не найдена.")
        }
        return try AudioHelper.readAudioFile(url: url, targetRate: targetRate, maxSeconds: maxSeconds, normalize: true)
    }

    public func cancel() {
        recorder?.stop()
        recorder = nil
        if let u = tempURL { try? FileManager.default.removeItem(at: u) }
        tempURL = nil
    }
}
