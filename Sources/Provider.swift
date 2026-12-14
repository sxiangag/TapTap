import Foundation
import Security

/// Persist the endpoint and key together so editing preferences cannot silently
/// redirect an existing credential. No secrets are stored in UserDefaults.
struct Provider: Codable, Sendable {
    let baseURL: String
    let model: String
    let key: String

    static func normalize(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.contains("\\"), !value.contains(where: \.isWhitespace),
              var parts = URLComponents(string: value),
              let host = parts.host?.lowercased(), !host.isEmpty,
              let scheme = parts.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443) else { throw TranslationFailure.address }
        parts.scheme = scheme
        parts.host = host
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        let suffix = "/chat/completions"
        if path.hasSuffix(suffix) { path.removeLast(suffix.count) }
        parts.percentEncodedPath = path
        guard let url = parts.url else { throw TranslationFailure.address }
        return url.absoluteString
    }

    init(baseURL: String, model: String, key: String, saved: Provider? = nil) throws {
        self.baseURL = try Self.normalize(baseURL)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !self.model.isEmpty, !self.model.contains(where: \.isNewline) else { throw TranslationFailure.model }
        let entered = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if entered.isEmpty, let saved, self.baseURL == saved.baseURL {
            self.key = saved.key
        } else {
            guard !entered.isEmpty, entered.utf8.allSatisfy({ (33...126).contains($0) }) else {
                throw TranslationFailure.key
            }
            self.key = entered
        }
    }
}

actor ProviderStore {
    static let shared = ProviderStore()
    private let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.siqi.TapTap.translation",
        kSecAttrAccount as String: "chat-completions",
        kSecAttrSynchronizable as String: false
    ]

    func load() throws -> Provider? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let profile = try? JSONDecoder().decode(Provider.self, from: data) else {
            throw TranslationFailure.keychain
        }
        return try Provider(baseURL: profile.baseURL, model: profile.model, key: profile.key)
    }

    func save(_ provider: Provider) throws {
        let data = try JSONEncoder().encode(provider)
        let values = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var record = query
            record[kSecValueData as String] = data
            record[kSecAttrLabel as String] = "TapTap · 整句翻译"
            status = SecItemAdd(record as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw TranslationFailure.keychain }
    }

    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw TranslationFailure.keychain }
    }
}
