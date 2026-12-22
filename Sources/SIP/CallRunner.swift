import Foundation

private final class HybridGigaAMVoskPair: SpeechRecognizerPair {
    private let exact: VoskDecoder
    private let free: VoskDecoder
    private let useAppleSpeech: Bool
    private var capturedPCM8k = Data()
    private var voskFreeAccum = ""
    private let preferHighAccuracy: Bool

    init(extras: [String: String], bundleDir: URL, useAppleSpeech: Bool) throws {
        self.exact = try VoskEngine.shared.newGrammarDecoder(extras: extras, bundleDir: bundleDir)
        self.free = try VoskEngine.shared.newOpenDecoder(bundleDir: bundleDir)
        self.useAppleSpeech = useAppleSpeech
        self.preferHighAccuracy = GigaAMRecognizer.shared.isReady || (useAppleSpeech && AppleSpeechEngine.shared.isOnDeviceAvailable)
        self.capturedPCM8k.reserveCapacity(8000 * 2 * 14)
    }

    func feedExact(_ samples: [Int16]) throws -> String {
        if capturedPCM8k.count < 8000 * 2 * 16 {
            samples.withUnsafeBufferPointer { buf in
                if let p = buf.baseAddress {
                    capturedPCM8k.append(UnsafeBufferPointer(start: p, count: buf.count))
                }
            }
        }
        return try exact.feed(samples)
    }

    func feedFree(_ samples: [Int16]) throws -> String {
        let partial = try free.feed(samples)
        if preferHighAccuracy {
            if !partial.isEmpty { voskFreeAccum += " " + partial }
            return ""
        }
        return partial
    }

    func finishExact() -> String {
        exact.finish()
    }

    func finishFree() -> String {
        let voskTail = free.finish()
        let voskFull = (voskFreeAccum + " " + voskTail).trimmingCharacters(in: .whitespaces)
        if capturedPCM8k.count >= 1600 {
            // 1. Primary: 240M Sber GigaAM-v3 Punct CTC (best Russian telephony ASR!)
            if let gigaText = GigaAMRecognizer.shared.recognizePCM(capturedPCM8k, sampleRate: 8000),
               !gigaText.isEmpty {
                return gigaText
            }
            // 2. Secondary: Apple On-Device Neural Speech
            if useAppleSpeech,
               let appleText = AppleSpeechEngine.shared.recognizePCM8kOffline(capturedPCM8k, timeoutSeconds: 2.2),
               !appleText.isEmpty {
                return appleText
            }
        }
        return preferHighAccuracy ? voskFull : voskTail
    }
}

public final class SIPWarmPool: @unchecked Sendable {
    private let lock = NSLock()
    private var connection: SIPConnection?
    private var config: SIPConfig?
    private var validUntil: Date = .distantPast

    public init() {}

    public func take(matching cfg: SIPConfig) -> SIPConnection? {
        lock.lock()
        defer { lock.unlock() }
        guard let conn = connection, let saved = config, Date() < validUntil, saved == cfg else {
            let stale = connection
            connection = nil
            config = nil
            DispatchQueue.global(qos: .utility).async { stale?.close() }
            return nil
        }
        connection = nil
        config = nil
        return conn
    }

    public func store(_ conn: SIPConnection, config cfg: SIPConfig) {
        lock.lock()
        let prev = connection
        connection = conn
        config = cfg
        validUntil = Date().addingTimeInterval(45)
        lock.unlock()
        if let prev { DispatchQueue.global(qos: .utility).async { prev.close() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let expired: SIPConnection? = (self.connection === conn) ? conn : nil
            if expired != nil {
                self.connection = nil
                self.config = nil
            }
            self.lock.unlock()
            expired?.close()
        }
    }

    public func closeAll() {
        lock.lock()
        let conn = connection
        connection = nil
        config = nil
        lock.unlock()
        conn?.close()
    }
}

public enum CallRunner {
    public static func makeVoskDecoderFactory(bundleDir: URL, useAppleSpeech: Bool = true) -> ([String: String]) throws -> SpeechRecognizerPair {
        return { extras in
            try HybridGigaAMVoskPair(extras: extras, bundleDir: bundleDir, useAppleSpeech: useAppleSpeech)
        }
    }
}
