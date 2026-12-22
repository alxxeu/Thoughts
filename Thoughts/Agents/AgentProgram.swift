import Foundation
import Security

/// Программа-агент, запустившая thoughts-mcp. Имени, которым агент назвался, верить нельзя
/// (назваться можно как угодно), поэтому программу узнаём по подписи.
nonisolated struct AgentProgram: Equatable {
    static let claudeDesktop = "Q6L2SF6YDW:com.anthropic.claudefordesktop"

    /// «Team ID:идентификатор» — у программ с проверенной подписью, иначе папка с программой.
    let id: String
    let path: String

    /// nil — на той стороне сокета не наш thoughts-mcp или агента определить не удалось.
    static func behind(socket fd: Int32) -> AgentProgram? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return nil }
        let tokenData = withUnsafeBytes(of: &token) { Data($0) }
        // Сравниваем Team ID, а не сертификат: сборку из App Store переподписывает Apple.
        var myself: SecCode?
        guard let helper = code([kSecGuestAttributeAudit: tokenData]), satisfies(helper, "anchor apple generic"),
              SecCodeCopySelf([], &myself) == errSecSuccess, let myself,
              let team = identity(of: helper)?.team, team == identity(of: myself)?.team else { return nil }

        var pid: pid_t = 0
        size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 else { return nil }

        // shortcut: предков ищем по pid, а не по audit token — подмена процесса за доли секунды
        // между проверками возможна; от поддельного имени защищает.
        var systemProgram: AgentProgram?
        var next = parent(of: pid)
        for _ in 0..<8 {
            guard let current = next, let path = path(of: current) else { break }
            next = parent(of: current)
            guard let code = code([kSecGuestAttributePid: current]), SecCodeCheckValidity(code, [], nil) == errSecSuccess,
                  let identity = identity(of: code) else {
                // Из песочницы подпись программ в домашней папке не прочитать. Папка, а не файл:
                // у Claude Code имя файла — номер версии, и каждое обновление спрашивало бы заново.
                return AgentProgram(id: (path as NSString).deletingLastPathComponent, path: path)
            }
            // Через disclaimer Claude Desktop запускает расширения: агент — сам Claude, он выше.
            if satisfies(code, "anchor apple generic and identifier disclaimer and certificate leaf[subject.OU] = Q6L2SF6YDW") { continue }
            let program = AgentProgram(id: identity.team.map { "\($0):\(identity.name)" } ?? (path as NSString).deletingLastPathComponent, path: path)
            // Оболочка (sh -c …, env) между агентом и нами — не агент.
            guard satisfies(code, "anchor apple") else { return program }
            systemProgram = systemProgram ?? AgentProgram(id: path, path: path)
        }
        return systemProgram
    }

    private static func code(_ attributes: [CFString: Any]) -> SecCode? {
        var code: SecCode?
        return SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code) == errSecSuccess ? code : nil
    }

    private static func satisfies(_ code: SecCode, _ text: String) -> Bool {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess
            && SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private static func identity(of code: SecCode) -> (team: String?, name: String)? {
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [CFString: Any], let name = info[kSecCodeInfoIdentifier] as? String else { return nil }
        // Без цепочки до Apple Team ID ничего не доказывает.
        let team = satisfies(code, "anchor apple generic") ? info[kSecCodeInfoTeamIdentifier] as? String : nil
        return (team, name)
    }

    private static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_eproc.e_ppid > 1 else { return nil }
        return info.kp_eproc.e_ppid
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }
}
