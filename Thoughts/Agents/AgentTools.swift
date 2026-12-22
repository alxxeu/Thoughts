import Foundation

/// MCP: разбирает запрос агента и выполняет его над доской. Защищённые Spaces и карточки
/// со Spoiler/Lock для агента не существуют — как и для Spotlight (reindexSpotlight).
/// shortcut: только протокол с `initialize` (до 2025-11-25) — клиенты новее сами переходят
/// на него; когда начнут от него отказываться, добавить server/discover и resultType.
struct AgentTools {
    let viewModel: BoardViewModel
    /// Почему агенту нельзя к карточкам; nil — можно (см. AgentAccess).
    var refusal: String?

    private static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    // MARK: - JSON-RPC

    /// nil — на уведомление (без id) не отвечают.
    func reply(to data: Data) -> Data? {
        guard let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.encode(["id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let id = request["id"] else { return nil }
        let params = request["params"] as? [String: Any] ?? [:]

        switch request["method"] as? String {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? ""
            return Self.encode(["id": id, "result": [
                "protocolVersion": Self.protocolVersions.contains(requested) ? requested : Self.protocolVersions[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": [
                    "name": "Thoughts",
                    "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
                ],
                "instructions": Self.instructions
            ]])
        case "ping":
            return Self.encode(["id": id, "result": [String: Any]()])
        case "tools/list":
            return Self.encode(["id": id, "result": ["tools": Self.tools]])
        case "tools/call":
            let result: [String: Any]
            do {
                if let refusal { throw Failure(refusal) }
                let value = try call(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:])
                let json = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
                result = ["content": [["type": "text", "text": String(decoding: json, as: UTF8.self)]]]
            } catch {
                let message = (error as? Failure)?.message ?? error.localizedDescription
                result = ["content": [["type": "text", "text": message]], "isError": true]
            }
            return Self.encode(["id": id, "result": result])
        default:
            return Self.encode(["id": id, "error": ["code": -32601, "message": "Method not found"]])
        }
    }

    /// Имя, которым агент назвался при подключении, — только чтобы показать пользователю.
    static func clientName(in data: Data) -> String? {
        let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let client = (request?["params"] as? [String: Any])?["clientInfo"] as? [String: Any]
        let name = (client?["title"] as? String ?? client?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : String(name.prefix(60))
    }

    private static func encode(_ message: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: message.merging(["jsonrpc": "2.0"]) { $1 }, options: .withoutEscapingSlashes)
    }

    // MARK: - Tools

    /// Правила для агентов. Размер и место карточки в них не входят: их выбирает Thoughts.
    private static let instructions = """
    Thoughts keeps short notes as cards on a canvas, in 9 Spaces numbered 1\u{2013}9. \
    Protected Spaces and private cards are not listed.

    Writing cards:
    - One idea per card, about 10 short lines at most. Never paste a whole document: summarize it, or split it into a few cards.
    - Text is Markdown. Give a longer card a "# Title" of a few words. Checklists use "- [ ] ".
    - Write in the language of the user's cards.
    - Thoughts picks the size and the place of a card itself.
    - Call list_cards first, and update an existing card instead of creating a duplicate.
    - Change, move or archive only the cards the user asked about.

    \(kanbanFormat)
    """

    private static let kanbanFormat = """
    Kanban card: the first line is "::: board"; a line "||" separates columns; "## Title" names a column; \
    "- text" is a tile, "- [x] text" a done one. Use 1\u{2013}4 columns, titles of one or two words, tiles of up to 8 words. \
    Keep this format when you edit a board.
    """

    private static let tools: [[String: Any]] = [
        tool("list_spaces", "List the Spaces with their number, name and card count.", readOnly: true),
        tool("list_cards", "List cards with their id, Space, text and tag. Without arguments, lists every Space.",
             ["space": spaceSchema, "query": ["type": "string", "description": "Only cards whose text contains this."]],
             readOnly: true),
        tool("create_card", "Create a card in a Space. Keep it short: one idea per card. " + kanbanFormat,
             ["text": textSchema, "space": spaceSchema], required: ["text"]),
        tool("update_card", "Replace the whole text of a card. The previous version goes to the Archive for 30 days.",
             ["id": idSchema, "text": textSchema], required: ["id", "text"]),
        tool("move_card", "Move a card to another Space.",
             ["id": idSchema, "space": spaceSchema], required: ["id", "space"]),
        tool("archive_card", "Take a card off the canvas. It stays in the Archive for 30 days.",
             ["id": idSchema], required: ["id"], destructive: true)
    ]

    private static let idSchema: [String: Any] = ["type": "string", "description": "Card id from list_cards."]
    private static let textSchema: [String: Any] = ["type": "string", "description": "Markdown."]
    private static let spaceSchema: [String: Any] = [
        "type": "integer", "minimum": 1, "maximum": 9, "description": "Space number."
    ]

    private static func tool(
        _ name: String, _ description: String, _ properties: [String: Any] = [:],
        required: [String] = [], readOnly: Bool = false, destructive: Bool = false
    ) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required],
            "annotations": ["readOnlyHint": readOnly, "destructiveHint": destructive, "openWorldHint": false]
        ]
    }

    private func call(_ name: String, _ arguments: [String: Any]) throws -> Any {
        switch name {
        case "list_spaces":
            return visibleSpaces.map { ["space": $0.slot, "name": $0.name, "cards": visibleCards(in: $0.slot).count] as [String: Any] }
        case "list_cards":
            let slots = arguments["space"] == nil ? visibleSpaces.map(\.slot) : [try slot(arguments)]
            let query = arguments["query"] as? String ?? ""
            return slots.flatMap { slot in
                visibleCards(in: slot)
                    .filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
                    .map { describe($0, slot: slot) }
            }
        case "create_card":
            // Без Space — в активный, если он не защищён.
            let slot = try slot(arguments, fallback: viewModel.activeSlot)
            return describe(viewModel.addAgentCard(text: try text(arguments), slot: slot), slot: slot)
        case "update_card":
            let (card, slot) = try editableCard(arguments)
            viewModel.replaceText(of: card, with: try text(arguments), slot: slot)
            return describe(card, slot: slot)
        case "move_card":
            let (card, from) = try editableCard(arguments)
            let to = try slot(arguments)
            if from != to { viewModel.moveCard(card, from: from, to: to) }
            return describe(card, slot: to)
        case "archive_card":
            let (card, slot) = try editableCard(arguments)
            viewModel.deleteCard(card, slot: slot)
            return ["archived": card.id.uuidString]
        default:
            throw Failure("Unknown tool: \(name)")
        }
    }

    private var visibleSpaces: [Workspace] {
        viewModel.workspaces.filter { !$0.isProtected }
    }

    private func visibleCards(in slot: Int) -> [Card] {
        viewModel.cards(inSlot: slot).filter { $0.privacyMode == .none }
    }

    private func describe(_ card: Card, slot: Int) -> [String: Any] {
        var result: [String: Any] = ["id": card.id.uuidString, "space": slot, "text": card.text]
        result["tag"] = card.tagColor?.rawValue
        return result
    }

    // MARK: - Arguments

    private func slot(_ arguments: [String: Any], fallback: Int? = nil) throws -> Int {
        guard let slot = arguments["space"] as? Int ?? (arguments["space"] == nil ? fallback : nil) else {
            throw Failure("\"space\" must be a number from 1 to 9.")
        }
        guard visibleSpaces.contains(where: { $0.slot == slot }) else { throw Failure("Space \(slot) is not available.") }
        return slot
    }

    private func text(_ arguments: [String: Any]) throws -> String {
        guard let text = arguments["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("\"text\" is empty.") }
        return MarkdownFormatting.standardizingTaskMarkers(text, atLineStart: true)
    }

    private func editableCard(_ arguments: [String: Any]) throws -> (Card, Int) {
        guard let id = (arguments["id"] as? String).flatMap(UUID.init),
              let (space, card) = viewModel.locateCard(id: id),
              !space.isProtected, card.privacyMode == .none else { throw Failure("Card not found.") }
        guard viewModel.editingCardID != id else { throw Failure("The user is editing this card right now. Try again later.") }
        return (card, space.slot)
    }
}
