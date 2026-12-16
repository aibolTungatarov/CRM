import Foundation
import Observation
import Security

/// Минимальная обёртка над Keychain для хранения API-ключа.
enum Keychain {
    private static let service = "kz.pulse.crm"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct AIModelOption: Identifiable, Hashable {
    let id: String
    let name: String
    let note: String

    static let all: [AIModelOption] = [
        AIModelOption(id: "claude-opus-5-5", name: "Claude Opus 5.5", note: "Самый умный"),
        AIModelOption(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", note: "Баланс скорости и качества"),
        AIModelOption(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", note: "Самый быстрый и дешёвый"),
    ]
}

@Observable
final class AppSettings {
    private static let keyAccount = "anthropic_api_key"

    var apiKey: String {
        didSet { Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Self.keyAccount) }
    }

    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "pulse.model") }
    }

    var userName: String {
        didSet { UserDefaults.standard.set(userName, forKey: "pulse.userName") }
    }

    /// Принудительный демо-режим (локальные эвристики вместо Claude).
    var forceDemo: Bool {
        didSet { UserDefaults.standard.set(forceDemo, forKey: "pulse.forceDemo") }
    }

    init() {
        apiKey = Keychain.get(Self.keyAccount) ?? ""
        model = UserDefaults.standard.string(forKey: "pulse.model") ?? AIModelOption.all[0].id
        userName = UserDefaults.standard.string(forKey: "pulse.userName") ?? ""
        forceDemo = UserDefaults.standard.bool(forKey: "pulse.forceDemo")
    }

    var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasLiveAI: Bool { !trimmedKey.isEmpty && !forceDemo }

    var modelName: String { AIModelOption.all.first { $0.id == model }?.name ?? model }
}
