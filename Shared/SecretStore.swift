import Foundation
import Security

/// Keychain. مفاتيح الويدجت تنحفظ في مجموعة مشتركة مع الامتداد (iOS يسمح باستخدام App Group كمجموعة Keychain).
enum SecretStore {
    struct Entry: Codable { var host: String; var value: String }

    private static func query(_ account: String, group: String?) -> [CFString: Any] {
        var q: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "app.widgety.secrets",
            kSecAttrAccount: account
        ]
        if let group { q[kSecAttrAccessGroup] = group }
        return q
    }

    @discardableResult
    private static func set(_ data: Data?, account: String, group: String?) -> OSStatus {
        let base = query(account, group: group)
        SecItemDelete(base as CFDictionary)
        guard let data else { return errSecSuccess }
        var add = base
        add[kSecValueData] = data
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil)
    }

    private static func get(_ account: String, group: String?) -> Data? {
        var q = query(account, group: group)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    // MARK: مفتاح مزود الذكاء الاصطناعي (للتطبيق فقط)

    static func apiKey(for host: String) -> String {
        get("api." + host, group: nil).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func setAPIKey(_ key: String, for host: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        set(clean.isEmpty ? nil : Data(clean.utf8), account: "api." + host, group: nil)
    }

    // MARK: بيانات التطبيق الخاصة (جلسة ChatGPT)

    static func appData(_ name: String) -> Data? { get("app." + name, group: nil) }
    static func setAppData(_ data: Data?, for name: String) { set(data, account: "app." + name, group: nil) }

    // MARK: مفاتيح خدمات الويدجت (مشتركة مع الامتداد)

    static func widgetSecret(_ name: String) -> Entry? {
        let data = get("widget." + name, group: AppGroup.identifier) ?? get("widget." + name, group: nil)
        return data.flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    /// ترجع false إذا انحفظ المفتاح بدون مشاركة، يعني الويدجت ما راح يشوفه.
    @discardableResult
    static func setWidgetSecret(_ name: String, host: String, value: String) -> Bool {
        let data = value.isEmpty ? nil : try? JSONEncoder().encode(Entry(host: host, value: value))
        if let group = AppGroup.identifier,
           set(data, account: "widget." + name, group: group) == errSecSuccess { return true }
        set(data, account: "widget." + name, group: nil)
        return false
    }
}
