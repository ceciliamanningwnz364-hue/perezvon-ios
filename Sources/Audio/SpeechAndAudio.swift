import Foundation
import AVFoundation
import CoreGraphics

// MARK: - Vosk Offline Russian Speech Recognition (voice.go)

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
        // Upsample 8 kHz telephone audio to 16 kHz for the Vosk acoustic model.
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
помещение
коммерческий объект
кафе
салон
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
это слишком дорого
очень дорого
это дорого
дороговато
сколько стоит
а сколько это будет стоить
сколько стоит охрана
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
южный федеральный округ
сколько стоит в москве
сколько стоит в месяц
сколько стоит охрана магазина
у меня магазин
как работает сигнализация
как быстро приедет группа
видеонаблюдение
камеры
тревожная кнопка
защита входа
пультовая охрана
пост охраны
у меня есть собака
что если отключат свет
нет интернета
я подумаю
до свидания
до связи
всего доброго
всего хорошего
пока
спасибо до свидания
да давайте
да подготовьте расчет
завтра утром
завтра вечером
[unk]
"""

// MARK: - RuBERT Tiny2 Semantic Search & OpenVoice V2 Voice Cloning (semantic.go + clone.go)

public final class SemanticBrain {
    public static let shared = SemanticBrain()

    private let lock = NSLock()
    private var _status: Int = 0 // 0=idle, 1=loading, 2=ready, -1=failed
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

        DispatchQueue.global(qos: .utility).async {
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
        var ids: [Int64] = [2] // [CLS]
        for word in norm(text).split(separator: " ") {
            let chars = Array(word)
            var i = 0
            while i < chars.count {
                var j = chars.count
                var tokenID: Int64 = 1 // [UNK]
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
        ids.append(3) // [SEP]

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
            guard let st = findStep(k), st.group == "Ответ", !st.hints.isEmpty else { continue }
            for rawW in words.split(separator: ",") {
                let w = String(rawW)
                guard w.trimmingCharacters(in: .whitespaces).count >= 4 else { continue }
                let v: [Float]
                if let cached = customCache[w] {
                    v = cached
                } else if let computed = computeEmbedding(w, vocab: vocab) {
                    if customCache.count > 256 { customCache.removeAll() }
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
        if best > 0.67 && (best - second) > 0.035 {
            return result
        }
        return ""
    }
}

public enum VoiceCloner {
    public static func cloneVoice(
        referencePCM22k: Data,
        store: BookStore,
        onProgress: @escaping (Int, Int) -> Void
    ) throws -> String {
        guard referencePCM22k.count >= 22050 * 2 * 5,
              referencePCM22k.count <= 22050 * 2 * 30,
              referencePCM22k.count % 2 == 0 else {
            throw NevaError("Нужна запись своего голоса длиной от 5 до 30 секунд.")
        }
        var audible = 0
        referencePCM22k.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<(referencePCM22k.count / 2) {
                let v = Int16(littleEndian: ptr[i])
                if v > 350 || v < -350 { audible += 1 }
            }
        }
        guard audible >= 11025 else {
            throw NevaError("Слышно слишком мало речи.")
        }

        let folderName = "voice-\(UUID().uuidString.prefix(8).lowercased())"
        let dir = store.dataDir.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var keep = false
        defer {
            if !keep { try? FileManager.default.removeItem(at: dir) }
        }

        let handle: UnsafeMutableRawPointer? = store.bundleDir.path.withCString { pathPtr in
            referencePCM22k.withUnsafeBytes { rawBuf in
                guard let samples = rawBuf.bindMemory(to: Int16.self).baseAddress else { return nil }
                return newVoice(pathPtr, samples, Int32(referencePCM22k.count / 2))
            }
        }
        guard let voiceHandle = handle else {
            throw NevaError("Не удалось открыть OpenVoice. Проверьте память iPhone.")
        }
        defer { freeVoice(voiceHandle) }

        let cap = 22050 * 31
        var outSamples = [Int16](repeating: 0, count: cap)
        let total = defaultScenario.count
        for (idx, s) in defaultScenario.enumerated() {
            onProgress(idx + 1, total)
            let srcData = try store.clip(id: s.id, forceVoice: "dmitri", ignoreOwn: true)
            guard srcData.count >= 4000 && srcData.count <= 480000 else {
                throw NevaError("Проверьте аудио реплик.")
            }
            let produced: Int32 = srcData.withUnsafeBytes { srcBuf in
                outSamples.withUnsafeMutableBufferPointer { dstBuf in
                    guard let sp = srcBuf.bindMemory(to: Int16.self).baseAddress,
                          let dp = dstBuf.baseAddress else { return 0 }
                    return applyVoice(voiceHandle, sp, Int32(srcData.count / 2), dp, Int32(cap))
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
}

// MARK: - iOS System TTS (AVSpeechSynthesizer -> 22050 Hz PCM)

public enum SystemTTS {
    public static func synthesize(variant: String, text: String) throws -> Data {
        let spoken = text.replacingOccurrences(of: " ИИ ", with: " искусственный интеллект ")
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
            let utterance = AVSpeechUtterance(string: spoken)
            guard let voice = AVSpeechSynthesisVoice(language: "ru-RU") else {
                finishSignal()
                return
            }
            utterance.voice = voice
            utterance.pitchMultiplier = (variant == "natasha") ? 1.06 : (variant == "denis" ? 0.96 : 0.91)
            utterance.rate = (variant == "denis") ? 0.49 : 0.47
            synth.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    if collected.count > 6000 { succeeded = true }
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

        let timedOut = sem.wait(timeout: .now() + 50) == .timedOut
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

// MARK: - Native Audio File Decoding, WAV Packaging & Microphone Recording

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
            if !out.isEmpty { out.append(Data(count: 1920)) } // 120 ms silence gap at 8kHz 16-bit
            out.append(clip)
        }
        return out
    }

    public static func readAudioFile(url: URL, targetRate: Double = 8000, maxSeconds: Double = 30, normalize: Bool = true) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int64, size > 30 * 1024 * 1024 {
            throw NevaError("Выберите файл меньше 30 МБ.")
        }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw NevaError("Не удалось прочитать запись. Попробуйте WAV, M4A или MP3.")
        }
        let srcFormat = file.processingFormat
        let duration = Double(file.length) / srcFormat.sampleRate
        guard duration >= 0.25 && duration <= maxSeconds else {
            throw NevaError("Допустимая длина от 0,25 до \(Int(maxSeconds)) секунд.")
        }
        guard let dstFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: srcFormat, to: dstFormat) else {
            throw NevaError("Не удалось настроить декодер аудио.")
        }

        let estimatedFrames = AVAudioFrameCount(duration * targetRate) + 4096
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: dstFormat, frameCapacity: estimatedFrames) else {
            throw NevaError("Недостаточно памяти для обработки аудио.")
        }

        var readError: NSError?
        var doneReading = false
        let status = converter.convert(to: outBuf, error: &readError) { packetCount, outStatus in
            if doneReading {
                outStatus.pointee = .endOfStream
                return nil
            }
            let cap = min(packetCount, 16384)
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: cap) else {
                outStatus.pointee = .endOfStream
                return nil
            }
            do {
                try file.read(into: inBuf)
                if inBuf.frameLength == 0 {
                    doneReading = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                outStatus.pointee = .haveData
                return inBuf
            } catch {
                doneReading = true
                outStatus.pointee = .endOfStream
                return nil
            }
        }
        guard status != .error, let ch = outBuf.floatChannelData?[0] else {
            throw NevaError("Не удалось прочитать аудиофайл.")
        }

        let frameCount = Int(outBuf.frameLength)
        var gain: Float = 1.0
        if normalize {
            var peak: Float = 0.001
            for i in 0..<frameCount {
                let a = abs(ch[i])
                if a > peak { peak = a }
            }
            gain = min(4.0, 0.91 / peak)
        }

        var pcm = Data(count: frameCount * 2)
        pcm.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: Int16.self)
            for i in 0..<frameCount {
                let scaled = max(-1.0, min(1.0, ch[i] * gain))
                dst[i] = Int16((scaled * 32767.0).rounded()).littleEndian
            }
        }
        return pcm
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
        let db = rec.averagePower(forChannel: 0) // -160 ... 0
        let linear = max(0.08, min(1.0, (Double(db) + 50.0) / 50.0))
        return CGFloat(linear)
    }

    public func stopAndReadPCM(targetRate: Double = 8000, maxSeconds: Double = 30) throws -> Data {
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
