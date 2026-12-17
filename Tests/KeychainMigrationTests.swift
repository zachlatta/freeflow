import Foundation

enum KeychainMigrationTests {
    static func run() {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: directory) }

        let url = directory.appendingPathComponent(".settings")
        let account = AppSettingsStorage.legacyAccount
        let value = "synthetic-value"
        var source: String? = value
        var reads = 0
        func migrate() {
            AppSettingsStorage.migrateFromKeychainIfNeeded(
                account: account, to: url,
                readKeychain: { key in
                    TestSupport.expectEqual(key, account)
                    reads += 1
                    return source
                },
                deleteKeychain: { key in
                    TestSupport.expectEqual(key, account)
                    source = nil
                }
            )
        }

        // A regular file in place of the parent directory reliably fails even as root.
        do {
            try Data().write(to: directory)
            migrate()
            TestSupport.expectEqual(source, value)
            TestSupport.expectEqual(reads, 1)

            try files.removeItem(at: directory)
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            AppSettingsStorage.migrateFromKeychainIfNeeded(
                account: "other-setting", to: url,
                readKeychain: { _ in fatalError("Unrelated load consulted Keychain") },
                deleteKeychain: { _ in fatalError("Unrelated load deleted a legacy value") }
            )
            AppSettingsStorage.set("other", account: "other-setting", in: url)
            migrate()
            TestSupport.expect(source == nil, "Successful migration should remove the old value")
            let settings = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
            TestSupport.expectEqual(settings[account], value)
            let attributes = try files.attributesOfItem(atPath: url.path)
            TestSupport.expectEqual(attributes[.posixPermissions] as? Int, 0o600)

            migrate()
            TestSupport.expectEqual(reads, 2)
            TestSupport.expectEqual(settings["other-setting"], "other")

            // No marker after a failed transfer. A later explicit choice must win on relaunch.
            for replacement in ["replacement", nil] as [String?] {
                try files.removeItem(at: url)
                source = value
                AppSettingsStorage.set(replacement, account: account, in: url)
                migrate()
                let saved = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
                TestSupport.expectEqual(saved[account], replacement)
                TestSupport.expectEqual(reads, 2)
                TestSupport.expectEqual(source, value)
            }

            // Preserve files written before explicit saves started setting the marker.
            try JSONEncoder().encode([account: "existing"]).write(to: url)
            migrate()
            TestSupport.expectEqual(reads, 2)
        } catch {
            TestSupport.expect(false, "Could not create or inspect synthetic migration files")
        }
    }
}
