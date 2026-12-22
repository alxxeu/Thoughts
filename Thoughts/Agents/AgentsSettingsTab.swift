import SwiftUI

/// Settings → Agents: доступ агентов через MCP (см. AgentServer) и готовые настройки для них.
struct AgentsSettingsTab: View {
    @State private var isEnabled = AgentServer.isEnabled
    @State private var hasFailed = false
    @State private var claudeError: String?
    private let access = AgentAccess.shared

    private static let helperPath = Bundle.main.bundleURL
        .appendingPathComponent("Contents/Helpers/thoughts-mcp").path

    private static var claudeCommand: String {
        "claude mcp add --scope user thoughts -- '\(helperPath.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static var jsonConfig: String {
        let config = ["mcpServers": ["thoughts": ["command": helperPath]]]
        let data = try? JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Allow agents", isOn: Binding(get: { isEnabled }, set: { newValue in
                    hasFailed = !AgentServer.shared.setEnabled(newValue)
                    isEnabled = AgentServer.isEnabled
                }))
                .toggleStyle(.switch)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if hasFailed {
                        Text("Couldn\u{2019}t open the connection for agents. Restart Thoughts and try again.")
                            .foregroundStyle(.red)
                    }
                    Text("Claude, Cursor and other AI agents on this Mac can read, create, edit, move and archive your cards. Each new agent asks for your permission first. What an agent reads goes to its AI provider.")
                    Text("Agents never see protected Spaces or cards with Spoiler or Lock. Edited and archived cards stay in the Archive for 30 days.")
                }
            }

            if isEnabled {
                if !access.grants.isEmpty {
                    Section("Your agents") {
                        ForEach(access.grants) { grant in
                            HStack {
                                Toggle(grant.name, isOn: Binding(
                                    get: { grant.isAllowed },
                                    set: { access.setAllowed($0, program: grant.program) }
                                ))
                                .toggleStyle(.switch)
                                .help(grant.program)
                                Button {
                                    access.forget(grant.program)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .help("Remove. Thoughts will ask again next time.")
                                .accessibilityLabel("Remove \(grant.name)")
                            }
                        }
                    }
                }
                let claude = ClaudeExtension.claudeURL
                if let claude {
                    Section {
                        LabeledContent("Claude Desktop") {
                            if access.isAllowed(AgentProgram.claudeDesktop) {
                                Text("Connected")
                            } else {
                                Button("Connect") { connect(claude) }
                            }
                        }
                    } footer: {
                        Text("Claude asks you to install Thoughts and warns that it can access everything on your computer. It says so about any extension installed from a file; Thoughts gives Claude only your cards. Then Thoughts asks for your permission.")
                    }
                }
                snippet("Claude Code", footer: "Run once in Terminal.", text: Self.claudeCommand)
                snippet(claude == nil ? "Claude Desktop, Cursor and others" : "Cursor and others", footer: "Add to the MCP settings of your agent.", text: Self.jsonConfig)
            }
        }
        .formStyle(.grouped)
        .alert("Couldn\u{2019}t open Claude", isPresented: Binding(get: { claudeError != nil }, set: { if !$0 { claudeError = nil } })) {
            Button("OK") {}
        } message: {
            Text(claudeError ?? "")
        }
    }

    private func connect(_ claude: URL) {
        access.forget(AgentProgram.claudeDesktop) // прежний отказ: иначе Claude молча получил бы его снова
        Task {
            do {
                try await ClaudeExtension.install(helperPath: Self.helperPath, in: claude)
            } catch {
                claudeError = error.localizedDescription
            }
        }
    }

    private func snippet(_ title: String, footer: String, text: String) -> some View {
        Section {
            HStack(alignment: .top) {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CopyButton(text: text)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }
}

private struct CopyButton: View {
    let text: String
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copied" : "Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            isCopied = true
        }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }
}
