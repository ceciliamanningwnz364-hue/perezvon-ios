import Foundation

private final class VoskSpeechPair: SpeechRecognizerPair {
    private let exact: VoskDecoder
    private let free: VoskDecoder

    init(extras: [String: String], bundleDir: URL) throws {
        self.exact = try VoskEngine.shared.newGrammarDecoder(extras: extras, bundleDir: bundleDir)
        self.free = try VoskEngine.shared.newOpenDecoder(bundleDir: bundleDir)
    }

    func feedExact(_ samples: [Int16]) throws -> String { try exact.feed(samples) }
    func feedFree(_ samples: [Int16]) throws -> String { try free.feed(samples) }
    func finishExact() -> String { exact.finish() }
    func finishFree() -> String { free.finish() }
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
    public static func makeVoskDecoderFactory(bundleDir: URL) -> ([String: String]) throws -> SpeechRecognizerPair {
        return { extras in
            try VoskSpeechPair(extras: extras, bundleDir: bundleDir)
        }
    }
}
