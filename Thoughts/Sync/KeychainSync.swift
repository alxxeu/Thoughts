import AppKit
import Security

/// Passcode Space Lock через iCloud Keychain — сверка при
/// включении синка и при каждом запуске с включённым синком (значение
/// могли поменять на другом Mac). Само хранение — SyncableKeychainItem.
enum KeychainSync {
    static func reconcile(uploadLocal: Bool, showNotices: Bool) {
        let passcode = PasscodeStore.item.reconcile(uploadLocal: uploadLocal)
        if case .adoptedFromICloud = passcode {
            // Код пришёл с другого Mac — Space Lock включается и здесь.
            SecuritySettings.shared.isPasscodeEnabled = true
        }

        if showNotices, passcode == .adoptedFromICloud(replacedDifferentValue: true) {
            let alert = NSAlert()
            alert.messageText = "Space Lock passcode updated"
            alert.informativeText = "Space Lock on this Mac now uses the same passcode as your other Mac, synced through iCloud Keychain."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    /// API-ключи встроенного AI (до 1.7) больше не нужны — стираем копии на этом Mac.
    /// Копии в iCloud Keychain остаются: удаление ушло бы на все устройства, а ими ещё
    /// пользуется Thoughts для iPhone. Не в Debug: ключи общие с установленной версией.
    static func removeOldAIKeys() {
        #if !DEBUG
        DispatchQueue.global(qos: .utility).async {
            for account in ["openAI", "anthropic", "gemini", "openRouter", "groq", "mistral"] {
                SecItemDelete([
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: "com.alxeu.Thoughts.aikeys",
                    kSecAttrAccount as String: account
                ] as CFDictionary)
            }
        }
        #endif
    }
}
