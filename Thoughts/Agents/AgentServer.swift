import Foundation

/// Принимает запросы агентов от thoughts-mcp (см. ThoughtsMCP/main.swift) через сокет в
/// контейнере App Group: одно соединение — одна строка JSON-RPC и одна строка ответа.
/// Сокет существует, только пока включено «Allow agents» в Settings → Agents.
final class AgentServer {
    static let shared = AgentServer()

    // Те же имена — в ThoughtsMCP/main.swift.
    private static let appGroup = "QHST33HHWS.com.alxeu.Thoughts"
    #if DEBUG
    private static let socketName = "mcp-debug.sock"
    #else
    private static let socketName = "mcp.sock"
    #endif

    private static var socketPath: String? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(socketName).path
    }

    private static let isEnabledKey = "agents.isEnabled"

    private var viewModel: BoardViewModel?
    private var source: DispatchSourceRead?

    func start(viewModel: BoardViewModel) {
        self.viewModel = viewModel
        if Self.isEnabled { listen() }
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: isEnabledKey) }

    /// false — сокет открыть не удалось, доступ остаётся выключенным.
    @discardableResult
    func setEnabled(_ isEnabled: Bool) -> Bool {
        source?.cancel()
        source = nil
        if let path = Self.socketPath { unlink(path) }
        let result = !isEnabled || listen()
        UserDefaults.standard.set(isEnabled && result, forKey: Self.isEnabledKey)
        return result
    }

    @discardableResult
    private func listen() -> Bool {
        guard let path = Self.socketPath else { return false }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }

        unlink(path) // остался от прошлого запуска
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 8) == 0 else {
            print("Agent socket failed: \(String(cString: strerror(errno)))")
            close(fd)
            return false
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            DispatchQueue.global(qos: .userInitiated).async { self?.serve(client) }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        self.source = source
        return true
    }

    /// Вне главного потока: чтение ждёт программу на той стороне.
    nonisolated private func serve(_ fd: Int32) {
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        guard let agent = AgentProgram.behind(socket: fd) else { return }

        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while request.last != 10 {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0, request.count < 4_000_000 else { return }
            request.append(contentsOf: buffer[0..<count])
        }

        let reply: Data? = DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                // Тумблер могли выключить, пока запрос был в пути.
                guard Self.isEnabled, let viewModel = self.viewModel else { return nil }
                let refusal = AgentAccess.shared.refusal(for: agent, name: AgentTools.clientName(in: request))
                return AgentTools(viewModel: viewModel, refusal: refusal).reply(to: request)
            }
        }
        guard let reply else { return }
        try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: reply + Data([10]))
    }
}
