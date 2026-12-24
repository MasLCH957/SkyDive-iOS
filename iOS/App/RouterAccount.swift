import CryptoKit
import Foundation
import Security

/// The owner's own API keys, one Keychain slot per saved provider. The
/// DeepSeek preset keeps the original slot, so a key saved before providers
/// existed is still found. A key goes only to its provider's base URL.
enum RouterVault {
    private static func query(_ provider: APIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "MobileDive") + ".deepseek",
         kSecAttrAccount as String: provider.isDeepSeek ? "key" : provider.id]
    }
    @MainActor private static var current: APIProvider { RouterSetup.saved.provider }
    @MainActor static func read() -> String? { read(current) }
    static func read(_ provider: APIProvider) -> String? {
        var q = query(provider)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    @MainActor static func write(_ key: String) throws { try write(key, for: current) }
    static func write(_ key: String, for provider: APIProvider) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count < 1000, !key.contains(where: { $0.isWhitespace }) else {
            throw GlideError.account(L.t("That doesn’t look like an API key.", "这看起来不像 API 密钥。"))
        }
        let fields: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let slot = query(provider)
        var status = SecItemUpdate(slot as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(slot.merging(fields) { _, new in new } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw GlideError.account(L.t("Unlock your phone to save the key.", "解锁手机以保存密钥。")) }
    }
    @MainActor static func clear() throws { try clear(current) }
    static func clear(_ provider: APIProvider) throws {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GlideError.account(L.t("Couldn’t remove the saved key. Unlock your iPhone and try again.", "无法移除已保存的密钥。解锁 iPhone 后重试。"))
        }
    }
    @MainActor static var saved: Bool { read() != nil }
    static func saved(_ provider: APIProvider) -> Bool { read(provider) != nil }
}

/// Sign in with OpenRouter. The owner approves it on OpenRouter's page and can
/// set a spending limit there. The app gets a key, never a password.
enum RouterLogin {
    static func address(callback: String, verifier: String) -> URL {
        let hash = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        var url = URLComponents(string: "https://openrouter.ai/auth")!
        url.queryItems = [URLQueryItem(name: "callback_url", value: callback), URLQueryItem(name: "code_challenge", value: hash),
                          URLQueryItem(name: "code_challenge_method", value: "S256")]
        return url.url!
    }
    static func key(code: String, verifier: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/keys")!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["code": code, "code_verifier": verifier, "code_challenge_method": "S256"])
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let key = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["key"] as? String else {
            throw GlideError.account(L.t("OpenRouter didn’t finish the sign-in. Try again.", "OpenRouter 没有完成登录，请重试。"))
        }
        return key
    }
}
