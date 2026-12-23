import Foundation

/// thoughts-mcp — программа, которую запускает агент (Claude, Cursor…). Говорит с ним по
/// MCP через stdin/stdout и пересылает каждый запрос в Thoughts через сокет в общем
/// контейнере App Group. Карточек не хранит, вся логика — в Thoughts/Agents.
/// Одно соединение на запрос, поэтому перезапуск Thoughts агенту не мешает.
/// Сам Thoughts не запускает (решение автора): агенты подключаются при каждом своём старте,
/// и приложение открывалось бы без спроса.

// Те же имена — в AgentServer.swift.
private let appGroup = "QHST33HHWS.com.alxeu.Thoughts"
#if DEBUG
private let socketName = "mcp-debug.sock"
#else
private let socketName = "mcp.sock"
#endif

private let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)

private func connectToApp() -> Int32? {
    guard let path = container?.appendingPathComponent(socketName).path else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    let result = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard result == 0 else { close(fd); return nil }
    return fd
}

private func ask(_ request: Data) -> Data? {
    guard let fd = connectToApp() else { return nil }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard (try? handle.write(contentsOf: request + Data([10]))) != nil,
          let reply = try? handle.readToEnd(), !reply.isEmpty else { return nil }
    return reply
}

/// Ответы на знакомство и список инструментов помним: без них агент, открытый раньше Thoughts,
/// счёл бы сервер сломанным и не вернулся бы к нему до своего перезапуска.
private func rememberedReply(to method: String) -> URL? {
    guard ["initialize", "tools/list"].contains(method) else { return nil }
    return container?.appendingPathComponent("\(socketName).\(method.replacingOccurrences(of: "/", with: "-")).json")
}

while let line = readLine() {
    // Уведомления (без id) ответа не ждут, и приложению они не нужны.
    guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
          let id = message["id"] else { continue }
    let remembered = rememberedReply(to: message["method"] as? String ?? "")
    let reply: Data
    if let answer = ask(Data(line.utf8)) {
        reply = answer
        if let remembered { try? answer.write(to: remembered, options: .atomic) }
    } else {
        var answer = remembered.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? ["jsonrpc": "2.0", "error": [
                "code": -32000,
                "message": "Thoughts is closed or doesn\u{2019}t allow agents. Ask the user to open Thoughts and check Settings \u{2192} Agents, then try again."
            ] as [String: Any]]
        answer["id"] = id
        reply = ((try? JSONSerialization.data(withJSONObject: answer)) ?? Data()) + Data([10])
    }
    try? FileHandle.standardOutput.write(contentsOf: reply)
}
