import AppKit

/// Подключение к Claude Desktop одной кнопкой: пакет `.mcpb` (zip с манифестом) открывается
/// в Claude, а установку пользователь подтверждает там. Так же сделано в Holoholo.
enum ClaudeExtension {
    static var claudeURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
    }

    static func install(helperPath: String, in claude: URL) async throws {
        let file = try makePackage(helperPath: helperPath)
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration())
    }

    static func manifest(helperPath: String) -> [String: Any] {
        [
            "manifest_version": "0.2",
            "name": "thoughts",
            "display_name": "Thoughts",
            "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            "description": "Lets Claude read, create and organize your cards in Thoughts.",
            "author": ["name": "Aleksei Trofimov"],
            "icon": "icon.png",
            // Программа лежит не в пакете, а в Thoughts.app; entry_point обязателен по схеме.
            "server": ["type": "binary", "entry_point": "manifest.json",
                       "mcp_config": ["command": helperPath, "args": [String]()]] as [String: Any],
            "tools_generated": true,
            "compatibility": ["platforms": ["darwin"]]
        ]
    }

    /// Пакет остаётся во временной папке: Claude читает его ещё раз при нажатии «Install».
    static func makePackage(helperPath: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("claude-extension-\(UUID().uuidString)")
        let content = folder.appendingPathComponent("content")
        let file = folder.appendingPathComponent("Thoughts.mcpb")
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: manifest(helperPath: helperPath), options: .withoutEscapingSlashes)
            .write(to: content.appendingPathComponent("manifest.json"))
        try icon().write(to: content.appendingPathComponent("icon.png"))

        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--norsrc", "--noextattr", content.path, file.path]
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    private static func icon() throws -> Data {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath).draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}
