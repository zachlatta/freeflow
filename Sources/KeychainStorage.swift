import Foundation
import Security

enum AppSettingsStorage {
    private static let bundleID = Bundle.main.bundleIdentifier ?? "com.zachlatta.freeflow"

    private static var storageDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appName = AppName.displayName
        let dir = appSupport.appendingPathComponent(appName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static var settingsFileURL: URL {
        storageDirectory.appendingPathComponent(".settings")
    }

    // MARK: - Public API

    static func load(account: String) -> String? {
        let url = settingsFileURL
        migrateFromKeychainIfNeeded(
            account: account, to: url,
            readKeychain: loadFromKeychain, deleteKeychain: deleteFromKeychain
        )
        return loadSettings(from: url)[account]
    }

    static func save(_ value: String, account: String) {
        let url = settingsFileURL
        var dict = loadSettings(from: url)
        dict[account] = value
        try? writeSettings(dict, to: url)
    }

    static func delete(account: String) {
        let url = settingsFileURL
        var dict = loadSettings(from: url)
        dict.removeValue(forKey: account)
        try? writeSettings(dict, to: url)
    }

    // MARK: - File I/O

    private static func loadSettings(from url: URL) -> [String: String] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private static func writeSettings(_ dict: [String: String], to url: URL) throws {
        let data = try JSONEncoder().encode(dict)
        try data.write(to: url, options: [.atomic])
        // Restrict to owner-only read/write (0600)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
    }

    // MARK: - One-time migration from Keychain

    private static let migrationDoneKey = "keychain_migration_done"

    static func migrateFromKeychainIfNeeded(
        account: String,
        to url: URL,
        readKeychain: (String) -> String?,
        deleteKeychain: (String) -> Void
    ) {
        var settings = loadSettings(from: url)
        guard settings[migrationDoneKey] == nil else { return }
        settings[migrationDoneKey] = "true"

        guard let value = readKeychain(account),
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            try? writeSettings(settings, to: url)
            return
        }

        settings[account] = value
        // Keep the source if writing, restricting permissions, or reading back fails.
        do {
            try writeSettings(settings, to: url)
        } catch {
            return
        }
        guard loadSettings(from: url)[account] == value else { return }
        deleteKeychain(account)
    }

    // MARK: - Legacy Keychain helpers (for migration only)

    private static func loadFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: bundleID,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    private static func deleteFromKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: bundleID,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
