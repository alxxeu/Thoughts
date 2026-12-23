import AppKit
import Security

/// Ответ пользователя на вопрос о доступе агента.
struct AgentGrant: Codable, Identifiable, Equatable {
    /// AgentProgram.id — проверенная программа, а не имя, которым агент назвался.
    let program: String
    var name: String
    var isAllowed: Bool
    var id: String { program }
}

/// Кому из агентов можно к карточкам. Новый агент — вопрос пользователю; ответ
/// запоминается и меняется в Settings → Agents.
@Observable
final class AgentAccess {
    static let shared = AgentAccess()
    private static let key = "agents.grants"

    private(set) var grants: [AgentGrant] {
        didSet { save(try? JSONEncoder().encode(grants)) }
    }
    @ObservationIgnored private let save: (Data?) -> Void
    @ObservationIgnored private var asking: [String: String] = [:] // программа → имя в открытом вопросе
    /// Вопрос пользователю (в тестах — свой).
    @ObservationIgnored var ask: @MainActor (AgentProgram, String, @escaping (Bool) -> Void) -> Void = { AgentAccess.showAlert(agent: $0, name: $1, answer: $2) }

    /// Ответы — в Keychain приложения, а не в UserDefaults: туда другая программа могла бы
    /// вписать разрешение сама себе. Своё хранилище передают тесты.
    init(load: (() -> Data?)? = nil, save: ((Data?) -> Void)? = nil) {
        self.save = save ?? { Self.saveGrants($0) }
        grants = (load ?? { Self.loadGrants() })().flatMap { try? JSONDecoder().decode([AgentGrant].self, from: $0) } ?? []
    }

    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.alxeu.Thoughts.agents",
        kSecAttrAccount: key,
        kSecUseDataProtectionKeychain: true
    ]

    static func loadGrants() -> Data? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
        return status == errSecSuccess ? item as? Data : nil
    }

    static func saveGrants(_ data: Data?) {
        guard let data else { return }
        let attributes: [CFString: Any] = [
            kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { print("Couldn't save agent permissions: \(status)") }
    }

    func isAllowed(_ program: String) -> Bool {
        grants.first { $0.program == program }?.isAllowed == true
    }

    /// nil — доступ есть; иначе текст для агента, почему нет. Агент не ждёт ответа
    /// пользователя: его запрос мог бы за это время истечь.
    func refusal(for agent: AgentProgram, name: String?) -> String? {
        let name = agent.id == AgentProgram.claudeDesktop ? "Claude" : name ?? (agent.path as NSString).lastPathComponent
        if let grant = grants.first(where: { $0.program == agent.id }) {
            return grant.isAllowed ? nil : "The user did not allow \(grant.name) to use Thoughts. They can change it in Thoughts \u{2192} Settings \u{2192} Agents."
        }
        if asking[agent.id] == nil {
            asking[agent.id] = name
            ask(agent, name) { [weak self] isAllowed in
                self?.asking[agent.id] = nil
                self?.grants.append(AgentGrant(program: agent.id, name: name, isAllowed: isAllowed))
            }
        }
        return "Thoughts is asking the user to allow \(asking[agent.id] ?? name). Ask them to answer in Thoughts, then try again."
    }

    func setAllowed(_ isAllowed: Bool, program: String) {
        guard let index = grants.firstIndex(where: { $0.program == program }) else { return }
        grants[index].isAllowed = isAllowed
    }

    /// Забыть ответ: в следующий раз Thoughts спросит снова.
    func forget(_ program: String) {
        grants.removeAll { $0.program == program }
    }

    /// Имя агент называет сам, а ответ без Team ID относится ко всей папке — говорим об этом прямо.
    static func details(for agent: AgentProgram) -> String {
        var text = "It will be able to read, create, edit, move and archive your cards, except protected Spaces and cards with Spoiler or Lock. What it reads goes to its AI provider."
        if agent.id != AgentProgram.claudeDesktop {
            text += "\n\nThe agent chose this name itself. Check the program: \(agent.path)"
        } else {
            text += "\n\n\(agent.path)"
        }
        if agent.id == agent.path {
            text += "\n\nYour answer applies to everything run by this program."
        } else if !agent.id.hasPrefix("/"), agent.id != AgentProgram.claudeDesktop {
            text += "\n\nYour answer also applies to any script or tool this program runs."
        } else if agent.id.hasPrefix("/") {
            text += "\n\nYour answer applies to every program in the folder \(agent.id), and to everything they run."
        }
        return text
    }

    private static func showAlert(agent: AgentProgram, name: String, answer: @escaping (Bool) -> Void) {
        // Из цикла событий, а не из блока главной очереди: пока открыт алерт, она должна работать.
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                let alert = NSAlert()
                alert.messageText = "Allow \u{201C}\(name)\u{201D} to use your cards?"
                alert.informativeText = details(for: agent)
                // Без Return: вопрос появляется сам и может прервать набор текста в карточке.
                alert.addButton(withTitle: "Allow").keyEquivalent = ""
                alert.addButton(withTitle: "Don\u{2019}t Allow").keyEquivalent = "\u{1b}"
                NSApp.activate(ignoringOtherApps: true)
                answer(alert.runModal() == .alertFirstButtonReturn)
            }
        }
    }
}
