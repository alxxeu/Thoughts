import Foundation
import Security

/// Хранит 4-значный passcode для Space Lock в Keychain — никогда в
/// UserDefaults/JSON/plaintext. Keychain уже шифрует данные на диске и
/// привязан к учётке пользователя, поэтому хранить сам код (а не хэш)
/// здесь допустимо и проще.
enum PasscodeStore {
    /// При включённом синке с iCloud код ещё и в iCloud Keychain — один
    /// passcode на всех Mac пользователя (см. SyncableKeychainItem).
    static let item = SyncableKeychainItem(service: "com.alxeu.Thoughts.spacelock", account: "space-lock-passcode")

    static let throttle = PasscodeThrottle()

    static var hasPasscode: Bool {
        item.read() != nil
    }

    /// Возвращает false при неудаче записи в Keychain — вызывающая сторона
    /// не должна считать passcode сохранённым, если это не так (иначе
    /// isPasscodeEnabled=true при фактически несохранённом коде намертво
    /// заблокирует пользователя от собственных карточек).
    @discardableResult
    static func set(_ passcode: String) -> Bool {
        guard item.write(passcode) else { return false }
        throttle.reset()
        return true
    }

    static func verify(_ passcode: String) -> Bool {
        guard throttle.remaining() == 0, let stored = item.read() else { return false }
        guard stored == passcode else {
            throttle.recordFailure()
            return false
        }
        throttle.reset()
        return true
    }

    /// errSecItemNotFound тоже считается успехом — конечное состояние
    /// ("код отсутствует в Keychain"), к которому стремится этот вызов,
    /// уже достигнуто.
    @discardableResult
    static func remove() -> Bool {
        item.remove()
    }
}

/// Пауза после неверных passcode подряд: каждая пятая ошибка — 30 с, дальше дольше.
/// Хранится в UserDefaults, чтобы перезапуск приложения не обнулял счёт.
struct PasscodeThrottle {
    private static let failuresKey = "security.passcodeFailures"
    private static let blockedUntilKey = "security.passcodeBlockedUntil"
    private static let attemptsPerPause = 5
    private static let pauses: [TimeInterval] = [30, 60, 300, 900]

    var defaults: UserDefaults = .standard

    /// Сколько секунд ещё ждать; 0 — вводить можно.
    func remaining(now: Date = Date()) -> TimeInterval {
        let left = defaults.double(forKey: Self.blockedUntilKey) - now.timeIntervalSince1970
        // Часы перевели назад — ждать не дольше самой длинной паузы.
        return min(max(left, 0), Self.pauses.last!)
    }

    func recordFailure(now: Date = Date()) {
        let failures = defaults.integer(forKey: Self.failuresKey) + 1
        defaults.set(failures, forKey: Self.failuresKey)
        guard failures.isMultiple(of: Self.attemptsPerPause) else { return }
        let pause = Self.pauses[min(failures / Self.attemptsPerPause, Self.pauses.count) - 1]
        defaults.set(now.timeIntervalSince1970 + pause, forKey: Self.blockedUntilKey)
    }

    func reset() {
        defaults.removeObject(forKey: Self.failuresKey)
        defaults.removeObject(forKey: Self.blockedUntilKey)
    }
}
