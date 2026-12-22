import Foundation
import Security

public struct SavedSIPAccount: Codable, Equatable, Sendable {
    public var login: String = ""
    public var server: String = ""
    public var password: String = ""
    public var port: String = "5060"
    public var prefix: String = "7"
    public var timeout: Int = 30
    public var testPhone: String = ""

    public init(
        login: String = "",
        server: String = "",
        password: String = "",
        port: String = "5060",
        prefix: String = "7",
        timeout: Int = 30,
        testPhone: String = ""
    ) {
        self.login = login
        self.server = server
        self.password = password
        self.port = port
        self.prefix = prefix
        self.timeout = timeout
        self.testPhone = testPhone
    }

    public var isConfigured: Bool {
        !login.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
    }
}

/// Persists SIP credentials securely across app launches:
/// - Non-secret fields (login, server, port, prefix, timeout, testPhone) in UserDefaults + backup file in dataDir
/// - SIP password in Apple Keychain (`kSecClassGenericPassword`) so it NEVER resets on app restart!
public enum SIPCredentialStore {
    private static let service = "app.neva.voice.manager.sip"
    private static let accountKey = "sip_password"
    private static let defaultsKey = "neva.saved.sip.profile.v1"

    private struct PublicProfile: Codable {
        var login: String
        var server: String
        var port: String
        var prefix: String
        var timeout: Int
        var testPhone: String
    }

    public static func load(dataDir: URL? = nil) -> SavedSIPAccount {
        var profile: PublicProfile?
        if let raw = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(PublicProfile.self, from: raw) {
            profile = decoded
        } else if let dataDir,
                  let raw = try? Data(contentsOf: dataDir.appendingPathComponent("sip_profile.json")),
                  let decoded = try? JSONDecoder().decode(PublicProfile.self, from: raw) {
            profile = decoded
        }

        let password = readKeychainPassword() ?? readFallbackPassword(dataDir: dataDir) ?? ""
        guard let p = profile else {
            return SavedSIPAccount(password: password)
        }
        return SavedSIPAccount(
            login: p.login,
            server: p.server,
            password: password,
            port: p.port.isEmpty ? "5060" : p.port,
            prefix: p.prefix.isEmpty ? "7" : p.prefix,
            timeout: max(10, min(60, p.timeout)),
            testPhone: p.testPhone
        )
    }

    public static func save(_ account: SavedSIPAccount, dataDir: URL? = nil) {
        let p = PublicProfile(
            login: account.login,
            server: account.server,
            port: account.port.isEmpty ? "5060" : account.port,
            prefix: account.prefix.isEmpty ? "7" : account.prefix,
            timeout: max(10, min(60, account.timeout)),
            testPhone: account.testPhone
        )
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
            if let dataDir {
                try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
                try? data.write(to: dataDir.appendingPathComponent("sip_profile.json"), options: .atomic)
            }
        }
        let savedInKeychain = writeKeychainPassword(account.password)
        if !savedInKeychain {
            writeFallbackPassword(account.password, dataDir: dataDir)
        } else if let dataDir {
            try? FileManager.default.removeItem(at: dataDir.appendingPathComponent(".sip_secret"))
        }
    }

    public static func clear(dataDir: URL? = nil) {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        deleteKeychainPassword()
        if let dataDir {
            try? FileManager.default.removeItem(at: dataDir.appendingPathComponent("sip_profile.json"))
            try? FileManager.default.removeItem(at: dataDir.appendingPathComponent(".sip_secret"))
        }
    }

    // MARK: - Keychain Helpers

    private static func readKeychainPassword() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private static func writeKeychainPassword(_ password: String) -> Bool {
        if password.isEmpty {
            deleteKeychainPassword()
            return true
        }
        let data = Data(password.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecSuccess { return true }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        return addStatus == errSecSuccess
    }

    private static func deleteKeychainPassword() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func readFallbackPassword(dataDir: URL?) -> String? {
        guard let dataDir,
              let raw = try? Data(contentsOf: dataDir.appendingPathComponent(".sip_secret")),
              let decoded = Data(base64Encoded: raw) else { return nil }
        return String(data: decoded, encoding: .utf8)
    }

    private static func writeFallbackPassword(_ password: String, dataDir: URL?) {
        guard let dataDir else { return }
        let url = dataDir.appendingPathComponent(".sip_secret")
        if password.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        #if os(iOS)
        try? Data(password.utf8).base64EncodedData().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? Data(password.utf8).base64EncodedData().write(to: url, options: .atomic)
        #endif
    }
}
