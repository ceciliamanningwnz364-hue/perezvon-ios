import Foundation
import Darwin
import CryptoKit

// MARK: - SIP Configuration & Validation (phone.go)

public struct SIPConfig: Equatable, Sendable {
    public var server: String
    public var login: String
    public var password: String
    public var prefix: String
    public var port: Int
    public var timeout: Int

    public init(server: String = "", login: String = "", password: String = "", prefix: String = "7", port: Int = 5060, timeout: Int = 30) {
        self.server = server
        self.login = login
        self.password = password
        self.prefix = prefix
        self.port = port
        self.timeout = timeout
    }

    public mutating func validate() throws {
        login = login.trimmingCharacters(in: .whitespacesAndNewlines)
        if login.hasPrefix("sip:") { login.removeFirst(4) }
        server = server.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if let atIdx = login.firstIndex(of: "@") {
            let u = String(login[..<atIdx])
            let h = String(login[login.index(after: atIdx)...]).lowercased()
            if !server.isEmpty && server != h {
                throw NevaError("Домен в логине отличается от SIP-сервера. Проверьте реквизиты.")
            }
            server = h
            login = u
        }

        let validServer = server.count >= 2 && server.count <= 253
            && !server.contains("..")
            && Self.matchesRegex(server, pattern: "^[A-Za-z0-9][A-Za-z0-9.-]{0,251}[A-Za-z0-9]$")
        let validLogin = Self.matchesRegex(login, pattern: "^[a-zA-Z0-9._+~-]{1,120}$")
        let badPwd = password.isEmpty || password.count > 512
            || password.contains("\r") || password.contains("\n") || password.contains("\0")

        if !validServer || !validLogin || badPwd {
            throw NevaError("Укажите SIP-домен без http://, логин и пароль от SIP-линии.")
        }
        if port < 1 || port > 65535 || timeout < 10 || timeout > 60 || (prefix != "7" && prefix != "8" && prefix != "+7") {
            throw NevaError("Проверьте порт, формат номера и время ожидания (10–60 с).")
        }
    }

    private static func matchesRegex(_ s: String, pattern: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(s.startIndex..<s.endIndex, in: s)
        return re.firstMatch(in: s, range: range) != nil
    }
}

// MARK: - SIP Progress Diagnostics & Q.850 Cause Codes (sip_progress.go)

public enum SIPDiagnostics {
    public static func parseQ850Cause(headers: [String]) -> String {
        guard let re = try? NSRegularExpression(pattern: #"\bQ\.850\s*;\s*cause\s*=\s*"?([0-9]{1,3})\b"#, options: .caseInsensitive) else {
            return ""
        }
        for h in headers {
            let ns = h as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = re.firstMatch(in: h, range: range), m.numberOfRanges >= 2 {
                let numStr = ns.substring(with: m.range(at: 1))
                if let n = Int(numStr), n > 0 && n <= 127 {
                    return " · Q.850 \(n)"
                }
            }
        }
        return ""
    }

    public static func hint(_ code: Int) -> String {
        switch code {
        case 100: return "АТС обрабатывает вызов. Сигнала вызова пока нет."
        case 180: return "АТС сообщает о вызове абонента. Фактический звонок телефона подтвердить нельзя."
        case 181: return "АТС перенаправила вызов."
        case 182: return "АТС поставила вызов в очередь."
        case 183: return "Идёт соединение. Возможен голосовой ответ оператора связи."
        case 200: return "Канал открыт. Ответить мог человек, автоответчик или АТС."
        case 401, 407: return "АТС запросила авторизацию исходящего вызова."
        case 402: return "Проверьте баланс и оплату услуг в Mango."
        case 403, 603: return "Проверьте права на исходящие, привязку номера и ограничения линии в Mango."
        case 404, 484, 604: return "Проверьте номер и формат набора (7, 8 или +7) по правилам вашей АТС."
        case 408, 504: return "Время ожидания истекло на стороне оператора."
        case 480, 410: return "Абонент недоступен. Проверьте маршрут и доступность номера."
        case 486, 600: return "Линия занята. Для теста нужен отдельный мобильный номер."
        case 487: return "Обработка вызова прервана."
        case 488, 415, 606: return "Проверьте разрешение G.711 A-law или µ-law в настройках линии."
        case 500, 502, 503: return "Ошибка АТС или маршрута оператора. Проверьте историю исходящих в Mango."
        default:
            if code >= 300 && code < 400 {
                return "АТС предложила другой адрес. Автоматический переход отключён."
            }
            return "Проверьте этот код в журнале исходящих вызовов Mango."
        }
    }
}

public final class SIPProgress {
    public var last: Int = 0
    public var ringing: Bool = false
    public var early: Bool = false
    private let event: (String, String) -> Void

    public init(event: @escaping (String, String) -> Void) {
        self.event = event
    }

    public func onResponse(code: Int, reasonHeaders: [String]) {
        if code == last && code < 200 { return }
        last = code
        let phase: String
        switch code {
        case 100: phase = "Обработка вызова"
        case 180: ringing = true; phase = "Ожидание ответа"
        case 183: early = true; phase = "Соединение с сетью"
        case 401, 407: phase = "Авторизация вызова"
        case 200: phase = "Соединение установлено"
        default: phase = "Ответ АТС"
        }
        let c = SIPDiagnostics.parseQ850Cause(headers: reasonHeaders)
        event(phase, "SIP \(code)\(c) · \(SIPDiagnostics.hint(code))")
    }

    public func timeout() -> CallOutcome {
        if ringing {
            return CallOutcome(status: "Нет ответа", detail: "Получен SIP 180. Если телефон молчал, проверьте переадресацию, фильтр спама и детализацию Mango.")
        }
        if early {
            return CallOutcome(status: "Нет ответа", detail: "Получен SIP 183 без подтверждения вызова. Проверьте направление и результат в детализации Mango.")
        }
        if last > 0 {
            return CallOutcome(status: "Нет ответа", detail: "Последний ответ SIP \(last). АТС не подтвердила вызов. Проверьте исходящий маршрут в Mango.")
        }
        return CallOutcome(status: "Нет ответа", detail: "Нет ответа на INVITE. Проверьте исходящие в Mango, адрес сервера и прохождение SIP/UDP.")
    }

    public func denied(code: Int, reasonHeaders: [String]) -> CallOutcome {
        let statusMap: [Int: String] = [
            486: "Занято", 600: "Занято", 480: "Недоступен", 408: "Нет ответа",
            404: "Номер не найден", 603: "Отклонён", 487: "Отменён", 403: "Запрещено",
            488: "Нет кодека", 401: "Ошибка авторизации", 407: "Ошибка авторизации",
        ]
        let status = statusMap[code] ?? "Ошибка"
        var hint = SIPDiagnostics.hint(code)
        if code == 401 || code == 407 {
            hint = "Не удалось подтвердить исходящий вызов. Проверьте логин и права SIP-линии."
        }
        let c = SIPDiagnostics.parseQ850Cause(headers: reasonHeaders)
        return CallOutcome(status: status, detail: "SIP \(code)\(c) · \(hint)".trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - G.711 A-law & µ-law Codec (ITU-T G.711)

public enum G711 {
    public static func encodeAlawSample(_ sample: Int16) -> UInt8 {
        var pcm = Int(sample)
        let mask: Int
        if pcm >= 0 {
            mask = 0xD5
        } else {
            mask = 0x55
            pcm = -pcm - 1
        }
        if pcm > 32767 { pcm = 32767 }
        let aval: Int
        if pcm < 256 {
            aval = pcm >> 4
        } else {
            var seg = 1
            var val = pcm >> 5
            while val > 15 && seg < 7 {
                val >>= 1
                seg += 1
            }
            aval = (seg << 4) | (val & 0x0F)
        }
        return UInt8(aval ^ mask)
    }

    public static func decodeAlawSample(_ alaw: UInt8) -> Int16 {
        let a = Int(alaw ^ 0x55)
        var t = (a & 0x0F) << 4
        let seg = (a & 0x70) >> 4
        switch seg {
        case 0: t += 8
        case 1: t += 0x108
        default: t += 0x108; t <<= (seg - 1)
        }
        return Int16((a & 0x80) != 0 ? t : -t)
    }

    public static func encodeUlawSample(_ sample: Int16) -> UInt8 {
        let bias = 0x84
        let clip = 32635
        var pcm = Int(sample)
        var sign = 0
        if pcm < 0 {
            sign = 0x80
            pcm = -pcm
        }
        if pcm > clip { pcm = clip }
        pcm += bias
        var exp = 7
        var mask = 0x4000
        while (pcm & mask) == 0 && exp > 0 {
            exp -= 1
            mask >>= 1
        }
        let mant = (pcm >> (exp + 3)) & 0x0F
        let uval = ~(sign | (exp << 4) | mant)
        return UInt8(uval & 0xFF)
    }

    public static func decodeUlawSample(_ ulaw: UInt8) -> Int16 {
        let u = Int(~ulaw)
        var t = ((u & 0x0F) << 3) + 0x84
        t <<= (u & 0x70) >> 4
        let val = (u & 0x80) != 0 ? (0x84 - t) : (t - 0x84)
        return Int16(clamping: val)
    }

    public static func encodePCM(_ pcmLE: Data, payloadType: UInt8) -> Data {
        let n = pcmLE.count / 2
        var out = Data(count: n)
        pcmLE.withUnsafeBytes { srcRaw in
            out.withUnsafeMutableBytes { dstRaw in
                let src = srcRaw.bindMemory(to: Int16.self)
                let dst = dstRaw.bindMemory(to: UInt8.self)
                if payloadType == 0 {
                    for i in 0..<n { dst[i] = encodeUlawSample(Int16(littleEndian: src[i])) }
                } else {
                    for i in 0..<n { dst[i] = encodeAlawSample(Int16(littleEndian: src[i])) }
                }
            }
        }
        return out
    }
}

// MARK: - SDP Offer & Answer (media.go)

public enum SDPCodec {
    public static func makeOffer(ip: String, port: Int) -> Data {
        let sid = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        let sdp = "v=0\r\no=- \(sid) 1 IN IP4 \(ip)\r\ns=Neva\r\nc=IN IP4 \(ip)\r\nt=0 0\r\nm=audio \(port) RTP/AVP 8 0\r\na=rtpmap:8 PCMA/8000\r\na=rtpmap:0 PCMU/8000\r\na=ptime:20\r\na=sendrecv\r\n"
        return Data(sdp.utf8)
    }

    public static func parseAnswer(_ data: Data) throws -> (ip: String, port: Int, payloadType: UInt8) {
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw NevaError("АТС не прислала корректное описание звука (SDP).")
        }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n")
        var sessionIP: String?
        var inAudio = false
        var audioPort: Int?
        var audioFormats: [String] = []
        var audioIP: String?

        func parseConnectionIP(_ val: String) -> String? {
            let parts = val.split(separator: " ")
            guard parts.count >= 3, parts[0] == "IN", parts[1] == "IP4" else { return nil }
            let ipStr = String(parts[2].split(separator: "/").first ?? "")
            var addr = in_addr()
            guard inet_pton(AF_INET, ipStr, &addr) == 1 else { return nil }
            let hostOrder = UInt32(bigEndian: addr.s_addr)
            let firstOctet = (hostOrder >> 24) & 0xFF
            if hostOrder == 0 || (firstOctet >= 224 && firstOctet <= 239) { return nil }
            return ipStr
        }

        func resolveCandidate() -> (String, Int, UInt8)? {
            guard let ip = audioIP ?? sessionIP, let p = audioPort, p >= 1 && p <= 65535 else { return nil }
            for f in audioFormats {
                if f == "8" { return (ip, p, 8) }
                if f == "0" { return (ip, p, 0) }
            }
            return nil
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("c=") {
                let ip = parseConnectionIP(String(line.dropFirst(2)))
                if inAudio { audioIP = ip } else { sessionIP = ip }
            } else if line.hasPrefix("m=") {
                if inAudio, let found = resolveCandidate() { return found }
                let parts = line.dropFirst(2).split(separator: " ").map(String.init)
                if parts.count >= 4, parts[0] == "audio", parts[2] == "RTP/AVP", let p = Int(parts[1]) {
                    inAudio = true
                    audioPort = p
                    audioFormats = Array(parts.dropFirst(3))
                    audioIP = nil
                } else {
                    inAudio = false
                }
            }
        }
        if inAudio, let found = resolveCandidate() { return found }
        throw NevaError("Для разговора нужен RTP/AVP G.711 (PCMA или PCMU), IPv4.")
    }
}

// MARK: - RFC 3261 SIP Message & Digest Auth

public struct SIPMessage {
    public var isResponse: Bool
    public var method: String
    public var requestURI: String
    public var statusCode: Int
    public var reasonPhrase: String
    public var headers: [(name: String, value: String)]
    public var body: Data

    public func header(_ name: String) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.name.lowercased() == lower }?.value
    }

    public func allHeaders(_ name: String) -> [String] {
        let lower = name.lowercased()
        return headers.filter { $0.name.lowercased() == lower }.map(\.value)
    }

    public func cseqInfo() -> (seq: UInt32, method: String)? {
        guard let v = header("CSeq") else { return nil }
        let parts = v.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2, let seq = UInt32(parts[0]) else { return nil }
        return (seq, String(parts[1]))
    }

    public func contactURI() -> String? {
        guard let c = header("Contact") ?? header("m") else { return nil }
        if let lt = c.firstIndex(of: "<"), let gt = c.firstIndex(of: ">"), lt < gt {
            return String(c[c.index(after: lt)..<gt])
        }
        return c.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    public func toTag() -> String? {
        guard let to = header("To") ?? header("t") else { return nil }
        for part in to.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("tag=") {
                return String(trimmed.dropFirst(4))
            }
        }
        return nil
    }

    public static func parse(_ data: Data) -> SIPMessage? {
        let sep = Data("\r\n\r\n".utf8)
        let headerData: Data
        let bodyData: Data
        if let range = data.range(of: sep) {
            headerData = data.subdata(in: 0..<range.lowerBound)
            bodyData = data.subdata(in: range.upperBound..<data.count)
        } else {
            headerData = data
            bodyData = Data()
        }
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let first = lines.first, !first.isEmpty else { return nil }

        var isResp = false
        var method = ""
        var reqURI = ""
        var code = 0
        var reason = ""

        if first.hasPrefix("SIP/2.0 ") {
            isResp = true
            let rest = first.dropFirst(8)
            let parts = rest.split(separator: " ", maxSplits: 1)
            guard let c = parts.first.flatMap({ Int($0) }) else { return nil }
            code = c
            reason = parts.count > 1 ? String(parts[1]) : ""
        } else {
            let parts = first.split(separator: " ")
            guard parts.count >= 3 else { return nil }
            method = String(parts[0])
            reqURI = String(parts[1])
        }

        var hdrs: [(String, String)] = []
        for line in lines.dropFirst() where !line.isEmpty {
            if let colon = line.firstIndex(of: ":") {
                let rawName = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                let canonical: String
                switch rawName.lowercased() {
                case "v": canonical = "Via"
                case "f": canonical = "From"
                case "t": canonical = "To"
                case "i": canonical = "Call-ID"
                case "m": canonical = "Contact"
                case "c": canonical = "Content-Type"
                case "l": canonical = "Content-Length"
                default: canonical = rawName
                }
                hdrs.append((canonical, val))
            }
        }
        return SIPMessage(isResponse: isResp, method: method, requestURI: reqURI, statusCode: code, reasonPhrase: reason, headers: hdrs, body: bodyData)
    }

    public func serialize() -> Data {
        var text = isResponse
            ? "SIP/2.0 \(statusCode) \(reasonPhrase)\r\n"
            : "\(method) \(requestURI) SIP/2.0\r\n"
        for (k, v) in headers {
            text += "\(k): \(v)\r\n"
        }
        if header("Content-Length") == nil {
            text += "Content-Length: \(body.count)\r\n"
        }
        text += "\r\n"
        var d = Data(text.utf8)
        d.append(body)
        return d
    }
}

public enum SIPDigestAuth {
    private static func md5Hex(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func parseChallengeParams(_ header: String) -> [String: String] {
        var s = header.trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasPrefix("digest ") { s = String(s.dropFirst(7)) }
        var params: [String: String] = [:]
        var i = s.startIndex
        while i < s.endIndex {
            while i < s.endIndex && (s[i] == " " || s[i] == ",") { i = s.index(after: i) }
            guard i < s.endIndex else { break }
            let keyStart = i
            while i < s.endIndex && s[i] != "=" && s[i] != "," { i = s.index(after: i) }
            let key = s[keyStart..<i].trimmingCharacters(in: .whitespaces).lowercased()
            guard i < s.endIndex && s[i] == "=" else { break }
            i = s.index(after: i)
            var val = ""
            if i < s.endIndex && s[i] == "\"" {
                i = s.index(after: i)
                while i < s.endIndex && s[i] != "\"" {
                    if s[i] == "\\" && s.index(after: i) < s.endIndex {
                        i = s.index(after: i)
                    }
                    val.append(s[i])
                    i = s.index(after: i)
                }
                if i < s.endIndex { i = s.index(after: i) }
            } else {
                let valStart = i
                while i < s.endIndex && s[i] != "," { i = s.index(after: i) }
                val = s[valStart..<i].trimmingCharacters(in: .whitespaces)
            }
            params[key] = val
        }
        return params
    }

    public static func buildAuthorization(
        challenge: String,
        username: String,
        password: String,
        method: String,
        uri: String
    ) -> String {
        let p = parseChallengeParams(challenge)
        let realm = p["realm"] ?? ""
        let nonce = p["nonce"] ?? ""
        let opaque = p["opaque"]
        let qopList = (p["qop"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let useQopAuth = qopList.contains("auth")

        let ha1 = md5Hex("\(username):\(realm):\(password)")
        let ha2 = md5Hex("\(method):\(uri)")

        let nc = "00000001"
        let cnonce = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()

        let response: String
        if useQopAuth {
            response = md5Hex("\(ha1):\(nonce):\(nc):\(cnonce):auth:\(ha2)")
        } else {
            response = md5Hex("\(ha1):\(nonce):\(ha2)")
        }

        var fields = [
            "username=\"\(username)\"",
            "realm=\"\(realm)\"",
            "nonce=\"\(nonce)\"",
            "uri=\"\(uri)\"",
            "response=\"\(response)\"",
            "algorithm=MD5",
        ]
        if useQopAuth {
            fields.append("qop=auth")
            fields.append("nc=\(nc)")
            fields.append("cnonce=\"\(cnonce)\"")
        }
        if let op = opaque, !op.isEmpty {
            fields.append("opaque=\"\(op)\"")
        }
        return "Digest " + fields.joined(separator: ", ")
    }
}

// MARK: - POSIX IPv4 UDP Socket

public final class UDPSocket {
    public private(set) var fd: Int32
    public let localIP: String
    public let localPort: Int

    public init(bindIP: String = "0.0.0.0", port: Int = 0) throws {
        let s = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else {
            throw NevaError("Недоступен порт UDP.")
        }
        var reuse: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        inet_pton(AF_INET, bindIP, &addr.sin_addr)

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            Darwin.close(s)
            throw NevaError("Недоступен порт UDP.")
        }

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = Darwin.getsockname(s, $0, &len)
            }
        }
        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &bound.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))

        self.fd = s
        self.localIP = String(cString: ipBuf)
        self.localPort = Int(UInt16(bigEndian: bound.sin_port))
    }

    deinit { close() }

    public func close() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    public func send(_ data: Data, toIP ip: String, port: Int) -> Bool {
        guard fd >= 0 else { return false }
        var dst = sockaddr_in()
        dst.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dst.sin_family = sa_family_t(AF_INET)
        dst.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, ip, &dst.sin_addr) == 1 else { return false }
        let sent = data.withUnsafeBytes { buf -> Int in
            guard let ptr = buf.baseAddress else { return -1 }
            return withUnsafePointer(to: &dst) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.sendto(fd, ptr, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == data.count
    }

    public func recv(timeoutMs: Int32, maxBytes: Int = 4096) -> (data: Data, ip: String, port: Int)? {
        guard fd >= 0 else { return nil }
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = Darwin.poll(&pfd, 1, timeoutMs)
        guard ready > 0 && (pfd.revents & Int16(POLLIN)) != 0 else { return nil }

        var buf = [UInt8](repeating: 0, count: maxBytes)
        var src = sockaddr_in()
        var srcLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &src) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.recvfrom(fd, &buf, maxBytes, 0, $0, &srcLen)
            }
        }
        guard n > 0 else { return nil }
        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &src.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
        return (Data(buf[0..<n]), String(cString: ipBuf), Int(UInt16(bigEndian: src.sin_port)))
    }

    public static func resolveIPv4(_ host: String) -> String? {
        var addr = in_addr()
        if inet_pton(AF_INET, host, &addr) == 1 { return host }
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(res) }
        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let cur = ptr {
            if cur.pointee.ai_family == AF_INET, let sa = cur.pointee.ai_addr {
                let sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                var a = sin.sin_addr
                inet_ntop(AF_INET, &a, &ipBuf, socklen_t(INET_ADDRSTRLEN))
                return String(cString: ipBuf)
            }
            ptr = cur.pointee.ai_next
        }
        return nil
    }

    public static func discoverLocalIP(to remoteIP: String, port: Int) -> String? {
        let s = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else { return nil }
        defer { Darwin.close(s) }
        var dst = sockaddr_in()
        dst.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dst.sin_family = sa_family_t(AF_INET)
        dst.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, remoteIP, &dst.sin_addr) == 1 else { return nil }
        let ok = withUnsafePointer(to: &dst) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard ok == 0 else { return nil }
        var local = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(s, $0, &len)
            }
        }
        guard got == 0 else { return nil }
        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &local.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))
        return String(cString: ipBuf)
    }
}

// MARK: - Speech Decoder Abstraction (allows Vosk on iOS & mock in macOS unit tests)

public protocol SpeechRecognizerPair {
    func feedExact(_ samples: [Int16]) throws -> String
    func feedFree(_ samples: [Int16]) throws -> String
    func finishExact() -> String
    func finishFree() -> String
}

public final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancelled = false

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _cancelled
    }

    public func cancel() {
        lock.lock()
        _cancelled = true
        lock.unlock()
    }
}

// MARK: - SIP Connection & Call Engine

public final class SIPConnection {
    public var cfg: SIPConfig
    public let remoteIP: String
    public let localIP: String
    private let sock: UDPSocket
    private var registered = false
    private let registerCallID: String
    private let registerFromTag: String
    private var registerCSeq: UInt32 = 0

    public init(config: SIPConfig, cancel: CancelToken = CancelToken()) throws {
        var c = config
        try c.validate()
        guard let rIP = UDPSocket.resolveIPv4(c.server) else {
            throw NevaError("Не удалось найти SIP-сервер. Проверьте домен и сеть.")
        }
        guard let lIP = UDPSocket.discoverLocalIP(to: rIP, port: c.port) else {
            throw NevaError("Нет маршрута до SIP-сервера.")
        }
        let s: UDPSocket
        do {
            s = try UDPSocket(bindIP: lIP, port: 0)
        } catch {
            throw NevaError("Недоступен порт UDP для SIP.")
        }
        self.cfg = c
        self.remoteIP = rIP
        self.localIP = lIP
        self.sock = s
        self.registerCallID = Self.randomHex(16) + "@" + lIP
        self.registerFromTag = Self.randomHex(12)

        do {
            try register(expires: 300, cancel: cancel)
            self.registered = true
        } catch {
            s.close()
            throw error
        }
    }

    public var contactHeaderValue: String {
        "<sip:\(cfg.login)@\(localIP):\(sock.localPort)>"
    }

    private func sipURI(user: String?) -> String {
        let hostPart = cfg.port == 5060 ? cfg.server : "\(cfg.server):\(cfg.port)"
        if let u = user, !u.isEmpty {
            return "sip:\(u)@\(hostPart)"
        }
        return "sip:\(hostPart)"
    }

    private static func randomHex(_ count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: (count + 1) / 2)
        for i in 0..<bytes.count { bytes[i] = UInt8.random(in: 0...255) }
        return String(bytes.map { String(format: "%02x", $0) }.joined().prefix(count))
    }

    private func newBranch() -> String {
        "z9hG4bK" + Self.randomHex(14)
    }

    private func handleIncomingRequest(_ msg: SIPMessage, fromIP: String, fromPort: Int, activeCallID: String?) -> Bool {
        func respond(_ code: Int, _ reason: String) {
            var hdrs: [(String, String)] = []
            for v in msg.allHeaders("Via") { hdrs.append(("Via", v)) }
            if let f = msg.header("From") { hdrs.append(("From", f)) }
            if let t = msg.header("To") {
                let toVal = t.lowercased().contains("tag=") ? t : "\(t);tag=\(Self.randomHex(8))"
                hdrs.append(("To", toVal))
            }
            if let cid = msg.header("Call-ID") { hdrs.append(("Call-ID", cid)) }
            if let cs = msg.header("CSeq") { hdrs.append(("CSeq", cs)) }
            let resp = SIPMessage(isResponse: true, method: "", requestURI: "", statusCode: code, reasonPhrase: reason, headers: hdrs, body: Data())
            _ = sock.send(resp.serialize(), toIP: fromIP, port: fromPort)
        }
        switch msg.method {
        case "OPTIONS":
            respond(200, "OK")
            return false
        case "INVITE":
            respond(486, "Busy Here")
            return false
        case "BYE":
            if let active = activeCallID, msg.header("Call-ID") == active {
                respond(200, "OK")
                return true
            } else {
                respond(481, "No such dialog")
                return false
            }
        default:
            return false
        }
    }

    private func register(expires: Int, cancel: CancelToken, allowMinRetry: Bool = true) throws {
        let reqURI = sipURI(user: nil)
        let aor = sipURI(user: cfg.login)
        let deadline = Date().addingTimeInterval(expires == 0 ? 2.0 : 10.0)

        var authHeaderName: String?
        var authHeaderVal: String?

        for attempt in 0..<2 {
            registerCSeq += 1
            let seq = registerCSeq
            let branch = newBranch()
            var hdrs: [(String, String)] = [
                ("Via", "SIP/2.0/UDP \(localIP):\(sock.localPort);rport;branch=\(branch)"),
                ("Max-Forwards", "70"),
                ("From", "<\(aor)>;tag=\(registerFromTag)"),
                ("To", "<\(aor)>"),
                ("Call-ID", registerCallID),
                ("CSeq", "\(seq) REGISTER"),
                ("Contact", contactHeaderValue),
                ("Expires", "\(expires)"),
                ("User-Agent", "NevaVoice/4.0"),
            ]
            if let ahName = authHeaderName, let ahVal = authHeaderVal {
                hdrs.append((ahName, ahVal))
            }
            let req = SIPMessage(isResponse: false, method: "REGISTER", requestURI: reqURI, statusCode: 0, reasonPhrase: "", headers: hdrs, body: Data())
            let raw = req.serialize()
            var lastSend = Date.distantPast
            var resendDelay = 0.5
            var matched: SIPMessage?

            while Date() < deadline && !cancel.isCancelled {
                if Date().timeIntervalSince(lastSend) >= resendDelay {
                    _ = sock.send(raw, toIP: remoteIP, port: cfg.port)
                    lastSend = Date()
                    resendDelay = min(4.0, resendDelay * 2.0)
                }
                if let pkt = sock.recv(timeoutMs: 100), let msg = SIPMessage.parse(pkt.data) {
                    if !msg.isResponse {
                        _ = handleIncomingRequest(msg, fromIP: pkt.ip, fromPort: pkt.port, activeCallID: nil)
                        continue
                    }
                    if msg.header("Call-ID") == registerCallID,
                       let cs = msg.cseqInfo(), cs.seq == seq, cs.method == "REGISTER" {
                        if msg.statusCode < 200 { continue }
                        matched = msg
                        break
                    }
                }
            }

            guard let res = matched else {
                throw NevaError("Нет ответа на регистрацию. Проверьте домен, UDP-порт и доступ к сети.")
            }

            if (res.statusCode == 401 || res.statusCode == 407) && attempt == 0 {
                let chHdr = res.statusCode == 401 ? "WWW-Authenticate" : "Proxy-Authenticate"
                if let ch = res.header(chHdr) {
                    authHeaderName = res.statusCode == 401 ? "Authorization" : "Proxy-Authorization"
                    authHeaderVal = SIPDigestAuth.buildAuthorization(
                        challenge: ch,
                        username: cfg.login,
                        password: cfg.password,
                        method: "REGISTER",
                        uri: reqURI
                    )
                    continue
                }
            }

            if res.statusCode == 423 && expires > 0 && allowMinRetry {
                if let minExpStr = res.header("Min-Expires"), let minExp = Int(minExpStr),
                   minExp > expires && minExp <= 7200 {
                    try register(expires: minExp, cancel: cancel, allowMinRetry: false)
                    return
                }
            }

            if res.statusCode >= 200 && res.statusCode < 300 {
                return
            }
            throw NevaError("Регистрация отклонена (SIP \(res.statusCode)). Проверьте данные линии и ограничения по IP.")
        }
    }

    public func close() {
        if registered {
            registered = false
            try? register(expires: 0, cancel: CancelToken(), allowMinRetry: false)
        }
        sock.close()
    }

    public func call(
        number: String,
        clips: [String: Data],
        rules: Rules,
        cancel: CancelToken,
        decoderFactory: @escaping ([String: String]) throws -> SpeechRecognizerPair,
        semanticMatch: ((String, [String: String]) -> String)? = nil,
        liveResponder: ((Flow, String, [ChatTurn]) -> (SalesLLMDecision, Data)?)? = nil,
        openingText: String = "",
        event: @escaping (String, String) -> Void
    ) -> CallOutcome {
        let rtpSock: UDPSocket
        do {
            rtpSock = try UDPSocket(bindIP: localIP, port: 0)
        } catch {
            return CallOutcome(status: "Ошибка", detail: "Недоступен порт для звука.")
        }
        defer { rtpSock.close() }

        let targetUser = cfg.prefix + String(number.dropFirst())
        let reqURI = sipURI(user: targetUser)
        let fromURI = sipURI(user: cfg.login)
        let callID = Self.randomHex(16) + "@" + localIP
        let fromTag = Self.randomHex(16)
        let sdpOffer = SDPCodec.makeOffer(ip: localIP, port: rtpSock.localPort)

        var cseq: UInt32 = 0
        var authName: String?
        var authVal: String?
        let waitDeadline = Date().addingTimeInterval(Double(cfg.timeout))

        event("Подготовка вызова", "Формат \(cfg.prefix)… · ожидание \(cfg.timeout) с")

        let progress = SIPProgress(event: event)
        var answeredMsg: SIPMessage?
        var currentBranch = ""
        var inviteSent = false

        inviteLoop: for attempt in 0..<2 {
            cseq += 1
            let seq = cseq
            currentBranch = newBranch()
            var hdrs: [(String, String)] = [
                ("Via", "SIP/2.0/UDP \(localIP):\(sock.localPort);rport;branch=\(currentBranch)"),
                ("Max-Forwards", "70"),
                ("From", "<\(fromURI)>;tag=\(fromTag)"),
                ("To", "<\(reqURI)>"),
                ("Call-ID", callID),
                ("CSeq", "\(seq) INVITE"),
                ("Contact", contactHeaderValue),
                ("User-Agent", "NevaVoice/6.0"),
                ("Content-Type", "application/sdp"),
            ]
            if let an = authName, let av = authVal {
                hdrs.append((an, av))
            }
            let invite = SIPMessage(isResponse: false, method: "INVITE", requestURI: reqURI, statusCode: 0, reasonPhrase: "", headers: hdrs, body: sdpOffer)
            let rawInvite = invite.serialize()
            if rawInvite.count > 1472 {
                return CallOutcome(
                    status: "Ошибка",
                    detail: attempt == 0
                        ? "Запрос INVITE превышает допустимый размер для UDP."
                        : "Запрос авторизации вызова превышает размер для UDP."
                )
            }

            guard sock.send(rawInvite, toIP: remoteIP, port: cfg.port) else {
                return CallOutcome(status: "Ошибка", detail: "Запрос INVITE не отправлен. Проверьте соединение и брандмауэр.")
            }
            if !inviteSent {
                inviteSent = true
                event("Набор номера", "INVITE отправлен. Ждём ответ АТС.")
            }

            var lastSend = Date()
            var resendDelay = 0.5
            var gotProvisional = false

            while Date() < waitDeadline {
                if cancel.isCancelled {
                    // Send CANCEL matching current INVITE transaction
                    let cancelHdrs: [(String, String)] = [
                        ("Via", "SIP/2.0/UDP \(localIP):\(sock.localPort);rport;branch=\(currentBranch)"),
                        ("Max-Forwards", "70"),
                        ("From", "<\(fromURI)>;tag=\(fromTag)"),
                        ("To", "<\(reqURI)>"),
                        ("Call-ID", callID),
                        ("CSeq", "\(seq) CANCEL"),
                    ]
                    let cancelMsg = SIPMessage(isResponse: false, method: "CANCEL", requestURI: reqURI, statusCode: 0, reasonPhrase: "", headers: cancelHdrs, body: Data())
                    _ = sock.send(cancelMsg.serialize(), toIP: remoteIP, port: cfg.port)
                    let cancelEnd = Date().addingTimeInterval(1.0)
                    while Date() < cancelEnd {
                        if let pkt = sock.recv(timeoutMs: 100), let m = SIPMessage.parse(pkt.data), m.isResponse, m.header("Call-ID") == callID {
                            if m.statusCode == 487 {
                                sendAck(reqURI: reqURI, fromURI: fromURI, fromTag: fromTag, toHeader: m.header("To") ?? "<\(reqURI)>", callID: callID, seq: seq, branch: currentBranch)
                                break
                            }
                        }
                    }
                    return CallOutcome(status: "Остановлен")
                }

                if !gotProvisional && Date().timeIntervalSince(lastSend) >= resendDelay {
                    _ = sock.send(rawInvite, toIP: remoteIP, port: cfg.port)
                    lastSend = Date()
                    resendDelay = min(4.0, resendDelay * 2.0)
                }

                guard let pkt = sock.recv(timeoutMs: 50), let msg = SIPMessage.parse(pkt.data) else { continue }
                if !msg.isResponse {
                    _ = handleIncomingRequest(msg, fromIP: pkt.ip, fromPort: pkt.port, activeCallID: nil)
                    continue
                }
                guard msg.header("Call-ID") == callID, let cs = msg.cseqInfo(), cs.seq == seq, cs.method == "INVITE" else {
                    continue
                }

                progress.onResponse(code: msg.statusCode, reasonHeaders: msg.allHeaders("Reason"))
                if msg.statusCode < 200 {
                    gotProvisional = true
                    continue
                }

                if msg.statusCode == 200 {
                    answeredMsg = msg
                    break inviteLoop
                }

                // Non-2xx final response: ACK immediately with same branch
                sendAck(reqURI: reqURI, fromURI: fromURI, fromTag: fromTag, toHeader: msg.header("To") ?? "<\(reqURI)>", callID: callID, seq: seq, branch: currentBranch)

                if (msg.statusCode == 401 || msg.statusCode == 407) && attempt == 0 {
                    let chHdr = msg.statusCode == 401 ? "WWW-Authenticate" : "Proxy-Authenticate"
                    if let ch = msg.header(chHdr) {
                        authName = msg.statusCode == 401 ? "Authorization" : "Proxy-Authorization"
                        authVal = SIPDigestAuth.buildAuthorization(
                            challenge: ch,
                            username: cfg.login,
                            password: cfg.password,
                            method: "INVITE",
                            uri: reqURI
                        )
                        continue inviteLoop
                    }
                }

                return progress.denied(code: msg.statusCode, reasonHeaders: msg.allHeaders("Reason"))
            }
            return progress.timeout()
        }

        guard let ok200 = answeredMsg else {
            return progress.timeout()
        }

        let remoteToHeader = ok200.header("To") ?? "<\(reqURI)>"
        let remoteTarget = ok200.contactURI() ?? reqURI
        sendAck(reqURI: remoteTarget, fromURI: fromURI, fromTag: fromTag, toHeader: remoteToHeader, callID: callID, seq: cseq, branch: newBranch())

        let remoteBye = CancelToken()
        defer {
            if !remoteBye.isCancelled {
                cseq += 1
                let byeHdrs: [(String, String)] = [
                    ("Via", "SIP/2.0/UDP \(localIP):\(sock.localPort);rport;branch=\(newBranch())"),
                    ("Max-Forwards", "70"),
                    ("From", "<\(fromURI)>;tag=\(fromTag)"),
                    ("To", remoteToHeader),
                    ("Call-ID", callID),
                    ("CSeq", "\(cseq) BYE"),
                ]
                let byeMsg = SIPMessage(isResponse: false, method: "BYE", requestURI: remoteTarget, statusCode: 0, reasonPhrase: "", headers: byeHdrs, body: Data())
                _ = sock.send(byeMsg.serialize(), toIP: remoteIP, port: cfg.port)
                let byeEnd = Date().addingTimeInterval(1.5)
                while Date() < byeEnd {
                    if let pkt = sock.recv(timeoutMs: 80), let m = SIPMessage.parse(pkt.data),
                       m.isResponse, m.header("Call-ID") == callID, m.cseqInfo()?.method == "BYE" {
                        break
                    }
                }
            }
        }

        let peerIP: String
        let peerPort: Int
        let pt: UInt8
        do {
            (peerIP, peerPort, pt) = try SDPCodec.parseAnswer(ok200.body)
        } catch {
            return CallOutcome(status: "Нет звука", detail: error.localizedDescription)
        }

        // Background signaling monitor for incoming BYE/OPTIONS during call
        let mediaDone = CancelToken()
        let sigGroup = DispatchGroup()
        sigGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { sigGroup.leave() }
            while !mediaDone.isCancelled && !cancel.isCancelled && !remoteBye.isCancelled {
                if let pkt = self.sock.recv(timeoutMs: 80), let msg = SIPMessage.parse(pkt.data) {
                    if !msg.isResponse {
                        if self.handleIncomingRequest(msg, fromIP: pkt.ip, fromPort: pkt.port, activeCallID: callID) {
                            remoteBye.cancel()
                            break
                        }
                    }
                }
            }
        }

        let session = RTPSession(socket: rtpSock, peerIP: peerIP, peerPort: peerPort, payloadType: pt)
        var result = session.run(
            clips: clips,
            rules: rules,
            cancel: cancel,
            remoteBye: remoteBye,
            maxDuration: 180.0,
            decoderFactory: decoderFactory,
            semanticMatch: semanticMatch,
            liveResponder: liveResponder,
            openingText: openingText,
            event: event
        )
        mediaDone.cancel()
        sigGroup.wait()

        if result.status.isEmpty {
            if cancel.isCancelled {
                result.status = "Остановлен"
            } else if remoteBye.isCancelled {
                result.status = "Завершён клиентом"
            } else {
                result.status = "Лимит времени"
            }
        }
        return result
    }

    private func sendAck(reqURI: String, fromURI: String, fromTag: String, toHeader: String, callID: String, seq: UInt32, branch: String) {
        let hdrs: [(String, String)] = [
            ("Via", "SIP/2.0/UDP \(localIP):\(sock.localPort);rport;branch=\(branch)"),
            ("Max-Forwards", "70"),
            ("From", "<\(fromURI)>;tag=\(fromTag)"),
            ("To", toHeader),
            ("Call-ID", callID),
            ("CSeq", "\(seq) ACK"),
        ]
        let ack = SIPMessage(isResponse: false, method: "ACK", requestURI: reqURI, statusCode: 0, reasonPhrase: "", headers: hdrs, body: Data())
        _ = sock.send(ack.serialize(), toIP: remoteIP, port: cfg.port)
    }
}

// MARK: - RTP G.711 Media Session (media.go)

public final class RTPSession {
    private let socket: UDPSocket
    private let peerIP: String
    private let peerPort: Int
    private let pt: UInt8
    private var seq: UInt16 = UInt16.random(in: 0...UInt16.max)
    private var stamp: UInt32 = UInt32.random(in: 0...UInt32.max)
    private let ssrc: UInt32 = UInt32.random(in: 1...UInt32.max)

    private let frameLock = NSLock()
    private var frameQueue: [[Int16]] = []

    public init(socket: UDPSocket, peerIP: String, peerPort: Int, payloadType: UInt8) {
        self.socket = socket
        self.peerIP = peerIP
        self.peerPort = peerPort
        self.pt = payloadType
    }

    private func enqueueFrame(_ frame: [Int16]) {
        frameLock.lock()
        if frameQueue.count < 24 { frameQueue.append(frame) }
        frameLock.unlock()
    }

    private func dequeueFrames() -> [[Int16]] {
        frameLock.lock()
        let copy = frameQueue
        frameQueue.removeAll(keepingCapacity: true)
        frameLock.unlock()
        return copy
    }

    private func flushFrames() {
        frameLock.lock()
        frameQueue.removeAll(keepingCapacity: true)
        frameLock.unlock()
    }

    private func sendPacket(payload: Data, marker: Bool) -> Bool {
        var pkt = Data(count: 12 + payload.count)
        pkt[0] = 0x80
        pkt[1] = marker ? (pt | 0x80) : pt
        pkt[2] = UInt8((seq >> 8) & 0xFF)
        pkt[3] = UInt8(seq & 0xFF)
        pkt[4] = UInt8((stamp >> 24) & 0xFF)
        pkt[5] = UInt8((stamp >> 16) & 0xFF)
        pkt[6] = UInt8((stamp >> 8) & 0xFF)
        pkt[7] = UInt8(stamp & 0xFF)
        pkt[8] = UInt8((ssrc >> 24) & 0xFF)
        pkt[9] = UInt8((ssrc >> 16) & 0xFF)
        pkt[10] = UInt8((ssrc >> 8) & 0xFF)
        pkt[11] = UInt8(ssrc & 0xFF)
        pkt.replaceSubrange(12..<(12 + payload.count), with: payload)
        seq &+= 1
        stamp &+= 160
        return socket.send(pkt, toIP: peerIP, port: peerPort)
    }

    public func run(
        clips: [String: Data],
        rules: Rules,
        cancel: CancelToken,
        remoteBye: CancelToken,
        maxDuration: TimeInterval,
        decoderFactory: @escaping ([String: String]) throws -> SpeechRecognizerPair,
        semanticMatch: ((String, [String: String]) -> String)?,
        liveResponder: ((Flow, String, [ChatTurn]) -> (SalesLLMDecision, Data)?)? = nil,
        openingText: String = "",
        event: @escaping (String, String) -> Void
    ) -> CallOutcome {
        let stopReader = CancelToken()
        let deadline = Date().addingTimeInterval(maxDuration)

        func isStopped() -> Bool {
            cancel.isCancelled || remoteBye.isCancelled || Date() >= deadline
        }

        // Background RTP reader
        let readerGroup = DispatchGroup()
        readerGroup.enter()
        DispatchQueue.global(qos: .userInteractive).async {
            defer { readerGroup.leave() }
            var lastSeq: UInt16 = 0
            var streamSSRC: UInt32 = 0
            while !stopReader.isCancelled && !isStopped() {
                guard let pkt = self.socket.recv(timeoutMs: 40, maxBytes: 2048) else { continue }
                guard pkt.ip == self.peerIP, pkt.data.count > 12 else { continue }
                let b = pkt.data
                let version = (b[0] >> 6) & 0x03
                let csrcCount = Int(b[0] & 0x0F)
                let hasExt = (b[0] & 0x10) != 0
                let hasPad = (b[0] & 0x20) != 0
                let payloadType = b[1] & 0x7F
                guard version == 2, payloadType == 0 || payloadType == 8 else { continue }
                var headerLen = 12 + csrcCount * 4
                guard b.count > headerLen else { continue }
                if hasExt {
                    guard b.count >= headerLen + 4 else { continue }
                    let extWords = (Int(b[headerLen + 2]) << 8) | Int(b[headerLen + 3])
                    headerLen += 4 + extWords * 4
                }
                var payloadEnd = b.count
                if hasPad && payloadEnd > headerLen {
                    payloadEnd -= Int(b[payloadEnd - 1])
                }
                let payloadLen = payloadEnd - headerLen
                guard payloadLen > 0 && payloadLen <= 1600 else { continue }

                let pktSeq = (UInt16(b[2]) << 8) | UInt16(b[3])
                let pktSSRC = (UInt32(b[8]) << 24) | (UInt32(b[9]) << 16) | (UInt32(b[10]) << 8) | UInt32(b[11])
                if streamSSRC == pktSSRC && streamSSRC != 0 && Int16(bitPattern: pktSeq &- lastSeq) <= 0 {
                    continue
                }
                streamSSRC = pktSSRC
                lastSeq = pktSeq

                var samples = [Int16](repeating: 0, count: payloadLen)
                if payloadType == 0 {
                    for i in 0..<payloadLen { samples[i] = G711.decodeUlawSample(b[headerLen + i]) }
                } else {
                    for i in 0..<payloadLen { samples[i] = G711.decodeAlawSample(b[headerLen + i]) }
                }
                self.enqueueFrame(samples)
            }
        }

        defer {
            stopReader.cancel()
            readerGroup.wait()
        }

        let quiet = G711.encodePCM(Data(count: 320), payloadType: pt)
        var initialFlow = Flow(region: regionOf(rules.city))
        if rules.script == "home" { initialFlow.object = "Дом" }
        if rules.script == "retail" { initialFlow.object = "Бизнес" }

        var (f, st) = rules.next(flow: initialFlow, input: "", semanticMatch: semanticMatch)
        var out = CallOutcome()
        var history: [ChatTurn] = []
        var pendingLiveAudio: Data? = nil
        var pendingLiveTitle: String? = nil
        var pendingLiveEnd: String = ""

        if !openingText.isEmpty {
            history.append(ChatTurn(role: "assistant", text: openingText))
        } else if !st.text.isEmpty {
            history.append(ChatTurn(role: "assistant", text: st.text))
        }

        func finalizeOutcome() -> CallOutcome {
            if f.agreed && out.status != "Не звонить" && out.status != "Отказ" {
                out.status = "Нужен звонок"
            }
            if out.status == "Нужен звонок" {
                var notes = f.topics
                if !f.when.isEmpty {
                    notes.append("Время со слов клиента — \(f.when)")
                } else if f.later {
                    notes.append("Перезвонить позже")
                }
                out.detail = notes.joined(separator: " · ")
            }
            return out
        }

        while true {
            out.object = f.object
            var activeEnd = pendingLiveAudio != nil ? pendingLiveEnd : st.end
            if st.id == "hello" && clips.count == 1 && pendingLiveAudio == nil {
                activeEnd = "Приветствие передано"
            }
            if !activeEnd.isEmpty {
                out.status = activeEnd
                if f.later && st.id == "lead" {
                    out.detail = "Перезвонить позже"
                }
            }

            var data: Data
            if let livePCM = pendingLiveAudio {
                data = livePCM
                event("Говорит бот", pendingLiveTitle ?? "Живой ИИ (494M)")
                pendingLiveAudio = nil
                pendingLiveTitle = nil
                pendingLiveEnd = ""
            } else {
                guard var clipData = clips[st.id], !clipData.isEmpty else {
                    return CallOutcome(status: "Ошибка", detail: "Нет записи «\(st.title)».")
                }
                if !f.part.isEmpty, let partClip = clips[f.part], let partStep = findStep(f.part) {
                    event("Говорит бот", partStep.title)
                    var joined = Data()
                    joined.append(partClip)
                    joined.append(Data(count: 1920))
                    joined.append(clipData)
                    clipData = joined
                }
                event("Говорит бот", st.title)
                data = clipData
            }

            let leading = (st.id == "hello" && history.count <= 1) ? 320 * 7 : 0
            let trailing = !activeEnd.isEmpty ? 320 * 10 : 0
            let alignedLen = ((data.count + 319) / 320) * 320
            var aligned = Data(count: leading + alignedLen + trailing)
            aligned.replaceSubrange(leading..<(leading + data.count), with: data)
            let encoded = G711.encodePCM(aligned, payloadType: pt)

            var nextTick = Date()
            var offset = 0
            while offset < encoded.count {
                if isStopped() { return finalizeOutcome() }
                let waitSec = nextTick.timeIntervalSinceNow
                if waitSec > 0 { Thread.sleep(forTimeInterval: waitSec) }
                nextTick = nextTick.addingTimeInterval(0.02)
                let end = min(encoded.count, offset + 160)
                let chunk = encoded.subdata(in: offset..<end)
                if !sendPacket(payload: chunk, marker: offset == 0) {
                    if out.status.isEmpty { out.status = "Ошибка звука" }
                    return finalizeOutcome()
                }
                offset += 160
            }

            if !activeEnd.isEmpty {
                return finalizeOutcome()
            }

            flushFrames()
            event("Слушает клиента", "")
            let (heard, gotRTP, listenErr) = listen(
                isStopped: isStopped,
                quiet: quiet,
                extra: rules.words,
                delayMs: rules.delay,
                decoderFactory: decoderFactory
            )
            if isStopped() { return finalizeOutcome() }
            if let listenErr {
                return CallOutcome(status: "Ошибка", detail: listenErr.localizedDescription)
            }
            if !gotRTP {
                return CallOutcome(status: "Нет звука", detail: "Нет входящих RTP-пакетов. Проверьте NAT и брандмауэр.")
            }
            event("Ответ", heard.isEmpty ? "Тишина или неразборчивая речь" : heard)
            if heard.contains("автоответчик") || heard.contains("после сигнала") || heard.contains("голосовой помощник") || heard.contains("абонент недоступен") {
                return CallOutcome(status: "Возможен автоответчик")
            }

            // Try live 494M LLM + Piper Neural TTS while keeping RTP NAT alive with quiet packets!
            if let responder = liveResponder, !heard.isEmpty {
                let thinkDone = CancelToken()
                var liveOut: (SalesLLMDecision, Data)?
                let workSem = DispatchSemaphore(value: 0)
                let capturedFlow = f
                let capturedHistory = history
                DispatchQueue.global(qos: .userInitiated).async {
                    liveOut = responder(capturedFlow, heard, capturedHistory)
                    thinkDone.cancel()
                    workSem.signal()
                }
                while !thinkDone.isCancelled && !isStopped() {
                    _ = sendPacket(payload: quiet, marker: false)
                    Thread.sleep(forTimeInterval: 0.02)
                }
                workSem.wait()
                if isStopped() { return finalizeOutcome() }

                if let (decision, livePCM) = liveOut, !livePCM.isEmpty {
                    f = decision.updatedFlow
                    history.append(ChatTurn(role: "user", text: heard))
                    history.append(ChatTurn(role: "assistant", text: decision.reply))
                    if history.count > 14 { history = Array(history.suffix(14)) }
                    pendingLiveAudio = livePCM
                    pendingLiveTitle = "\(decision.stepTitle): \(short(decision.reply, 90))"
                    pendingLiveEnd = decision.endStatus
                    if decision.endStatus == "Не звонить" {
                        st = findStep("block") ?? st
                        pendingLiveTitle = findStep("block")?.title ?? "Больше не звонить"
                    }
                    continue
                }
            }

            (f, st) = rules.next(flow: f, input: heard, semanticMatch: semanticMatch)
            if !heard.isEmpty {
                history.append(ChatTurn(role: "user", text: heard))
                history.append(ChatTurn(role: "assistant", text: st.text))
                if history.count > 14 { history = Array(history.suffix(14)) }
            }
        }
    }

    private func listen(
        isStopped: () -> Bool,
        quiet: Data,
        extra: [String: String],
        delayMs: Int,
        decoderFactory: ([String: String]) throws -> SpeechRecognizerPair
    ) -> (text: String, gotRTP: Bool, error: Error?) {
        let pair: SpeechRecognizerPair
        do {
            pair = try decoderFactory(extra)
        } catch {
            return ("", false, error)
        }

        let effectiveDelay = Double(delayMs < 150 ? 350 : delayMs) / 1000.0
        var exact = ""
        var full = ""
        var extended = false
        var voiceAt = Date.distantPast
        var voiced = 0
        var gotRTP = false

        func combine(_ aEnd: String, _ bEnd: String) -> String {
            let a = (exact + " " + aEnd).trimmingCharacters(in: .whitespaces)
            let b = (full + " " + bEnd).trimmingCharacters(in: .whitespaces)
            if a.contains("не звон") || a.contains("не перезвон") || a.contains("не оставля") || a.contains("удалите") {
                return a
            }
            if !b.isEmpty && (b.contains("не звон") || b.contains("не перезвон") || b.contains("не оставля") || b.contains("удалите")) {
                return b
            }
            let nb = " " + normalizeSecurityASR(b) + " "
            let hasDomainTerm = [" ктс ", " ос ", " опс ", " гбр ", " скуд ", " кп ", " мессенджер ", " тревож", " сигнал", " камер", " руковод", " управля", " дорог", " подум", " уже есть", " не надо", " не нуж", " не интерес"]
                .contains { nb.contains($0) }
            if !b.isEmpty && (hasDomainTerm || b.split(separator: " ").count >= 2 || a.isEmpty || a.contains("[unk]") || !regionOf(b).isEmpty) {
                return b
            }
            return a.isEmpty ? b : a
        }

        let listenDeadline = Date().addingTimeInterval(14.0)
        var nextTick = Date().addingTimeInterval(0.02)

        while Date() < listenDeadline {
            if isStopped() { return ("", gotRTP, nil) }

            let frames = dequeueFrames()
            for frame in frames {
                gotRTP = true
                var power: Int64 = 0
                for x in frame { power += Int64(x) * Int64(x) }
                if power > Int64(frame.count) * 300 * 300 {
                    voiced += frame.count
                    voiceAt = Date()
                }
                do {
                    let a = try pair.feedExact(frame)
                    let b = try pair.feedFree(frame)
                    if !a.isEmpty { exact += " " + a }
                    if !b.isEmpty { full += " " + b }
                } catch {
                    return ("", gotRTP, error)
                }
            }

            if Date() >= nextTick {
                nextTick = Date().addingTimeInterval(0.02)
                if !sendPacket(payload: quiet, marker: false) {
                    return ("", gotRTP, NevaError("Не удалось передать звук по RTP."))
                }
                if voiced >= 480 && Date().timeIntervalSince(voiceAt) >= effectiveDelay {
                    if !extended {
                        let a = pair.finishExact()
                        let b = pair.finishFree()
                        let introSet: Set<String> = ["извините", "алло", "здравствуйте", "простите", "добрый день"]
                        if (introSet.contains(a) || introSet.contains(b))
                            && a.split(separator: " ").count <= 2 && b.split(separator: " ").count <= 2 {
                            extended = true
                            voiceAt = Date()
                            continue
                        }
                        return (combine(a, b), true, nil)
                    }
                    return (combine(pair.finishExact(), pair.finishFree()), true, nil)
                }
            } else {
                Thread.sleep(forTimeInterval: 0.005)
            }
        }

        if !gotRTP { return ("", false, nil) }
        return (combine(pair.finishExact(), pair.finishFree()), true, nil)
    }
}
