import CoreGraphics
import Foundation
import Testing
@testable import Thoughts

@MainActor
struct AgentToolsTests {
    /// Своя доска во временной папке: доска пользователя тестам не видна.
    private func makeBoard() -> BoardViewModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-tests-\(UUID().uuidString).json")
        return BoardViewModel(store: BoardStore(fileURL: url), archive: CardArchive(fileURL: nil))
    }

    private func send(_ board: BoardViewModel, _ request: [String: Any]) throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: request)
        let reply = try #require(AgentTools(viewModel: board).reply(to: data))
        #expect(!reply.contains(10)) // одна строка — одно сообщение
        return try #require(try JSONSerialization.jsonObject(with: reply) as? [String: Any])
    }

    private func call(_ board: BoardViewModel, _ tool: String, _ arguments: [String: Any] = [:]) throws -> (text: String, isError: Bool) {
        let reply = try send(board, ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                     "params": ["name": tool, "arguments": arguments]])
        let result = try #require(reply["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (content[0]["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func handshakeAndErrors() throws {
        let board = makeBoard()
        let hello = try send(board, ["id": "a", "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])
        #expect(hello["id"] as? String == "a")
        #expect((hello["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        let newer = try send(board, ["id": 1, "method": "initialize", "params": ["protocolVersion": "2099-01-01"]])
        #expect((newer["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-11-25")

        let tools = try send(board, ["id": 2, "method": "tools/list"])
        #expect(((tools["result"] as? [String: Any])?["tools"] as? [Any])?.count == 6)
        let unknown = try send(board, ["id": 3, "method": "server/discover"])
        #expect((unknown["error"] as? [String: Any])?["code"] as? Int == -32601)

        #expect(AgentTools(viewModel: board).reply(to: Data(#"{"method":"notifications/initialized"}"#.utf8)) == nil)
        let broken = try #require(AgentTools(viewModel: board).reply(to: Data("not json".utf8)))
        #expect(String(decoding: broken, as: UTF8.self).contains("-32700"))
        #expect(try call(board, "drop_everything").isError)
    }

    @Test func createUpdateMoveArchive() throws {
        let board = makeBoard()
        #expect(try !call(board, "create_card", ["text": "First\n[] task", "space": 3]).isError)
        let card = try #require(board.cards(inSlot: 3).first)
        #expect(card.text == "First\n- [ ] task")
        #expect(card.isAIGenerated)
        let id = card.id.uuidString

        #expect(try !call(board, "update_card", ["id": id, "text": "Second"]).isError)
        #expect(try !call(board, "update_card", ["id": id, "text": "Third"]).isError)
        #expect(card.text == "Third")
        // Обе прежние версии — в архиве, под своими id.
        #expect(board.archive.items.map(\.record.text) == ["Second", "First\n- [ ] task"])
        #expect(Set(board.archive.items.map(\.id) + [card.id]).count == 3)

        #expect(try !call(board, "move_card", ["id": id, "space": 4]).isError)
        #expect(board.cards(inSlot: 3).isEmpty)
        #expect(board.cards(inSlot: 4).map(\.id) == [card.id])

        // Активен Space 1, карточка — в 4-м.
        #expect(try !call(board, "archive_card", ["id": id]).isError)
        #expect(board.cards(inSlot: 4).isEmpty)
        #expect(board.archive.items.first?.slot == 4)
    }

    @Test func listFiltersBySpaceAndText() throws {
        let board = makeBoard()
        board.addAgentCard(text: "Buy tea", slot: 2)
        board.addAgentCard(text: "Buy milk", slot: 5)
        #expect(try call(board, "list_cards", ["query": "TEA"]).text.contains("Buy tea"))
        #expect(try !call(board, "list_cards", ["query": "TEA"]).text.contains("milk"))
        #expect(try !call(board, "list_cards", ["space": 2]).text.contains("milk"))
        #expect(try call(board, "list_cards", ["space": "2"]).isError)
        #expect(try call(board, "list_cards", ["space": 10]).isError)
    }

    @Test(arguments: ["protected", "spoiler", "lock"])
    func privateCardsDoNotExistForAgents(kind: String) throws {
        let board = makeBoard()
        let card = board.addAgentCard(text: "Secret", slot: 2)
        switch kind {
        case "protected":
            let index = try #require(board.workspaces.firstIndex { $0.slot == 2 })
            board.workspaces[index].isProtected = true
            #expect(try call(board, "list_cards", ["space": 2]).isError)
            #expect(try call(board, "create_card", ["text": "x", "space": 2]).isError)
            #expect(try !call(board, "list_spaces").text.contains("\"space\":2"))
        case "spoiler": card.privacyMode = .spoiler
        default: card.privacyMode = .lock
        }

        #expect(try !call(board, "list_cards").text.contains("Secret"))
        let id = card.id.uuidString
        let missing = try call(board, "archive_card", ["id": UUID().uuidString])
        for (tool, arguments) in [("update_card", ["id": id, "text": "x"]), ("move_card", ["id": id, "space": 3]),
                                  ("archive_card", ["id": id])] as [(String, [String: Any])] {
            // Тот же ответ, что и на несуществующую карточку.
            #expect(try call(board, tool, arguments) == missing)
        }
        #expect(card.text == "Secret")
        #expect(board.cards(inSlot: 2).count == 1)
    }

    @Test func protectedSpaceIsNotATarget() throws {
        let board = makeBoard()
        let card = board.addAgentCard(text: "Note", slot: 2)
        board.workspaces[0].isProtected = true // активный Space 1
        #expect(try call(board, "move_card", ["id": card.id.uuidString, "space": 1]).isError)
        #expect(try call(board, "create_card", ["text": "x"]).isError)
        #expect(board.cards(inSlot: 1).isEmpty)
    }

    @Test func cardBeingEditedIsLeftAlone() throws {
        let board = makeBoard()
        let card = board.addAgentCard(text: "Typing", slot: 1)
        board.editingCardID = card.id
        #expect(try call(board, "update_card", ["id": card.id.uuidString, "text": "x"]).isError)
        #expect(try call(board, "archive_card", ["id": card.id.uuidString]).isError)
        #expect(card.text == "Typing")
        #expect(try call(board, "create_card", ["text": "  \n"]).isError)
    }

    /// Тесты идут внутри песочницы приложения — заодно проверяется, что ditto в ней работает.
    @Test func claudeExtensionPackage() throws {
        let file = try ClaudeExtension.makePackage(helperPath: "/Applications/My \"T\".app/thoughts-mcp")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(try Data(contentsOf: file).starts(with: Data("PK".utf8)))
        let content = file.deletingLastPathComponent().appendingPathComponent("content")
        let manifest = try #require(try JSONSerialization.jsonObject(
            with: Data(contentsOf: content.appendingPathComponent("manifest.json"))) as? [String: Any])
        let config = (manifest["server"] as? [String: Any])?["mcp_config"] as? [String: Any]
        #expect(config?["command"] as? String == "/Applications/My \"T\".app/thoughts-mcp")
        #expect(try Data(contentsOf: content.appendingPathComponent("icon.png")).count > 1000)
    }

    @Test func newAgentIsAskedOnceAndTheAnswerIsRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "agent-tests-\(UUID().uuidString)"))
        let access = AgentAccess(defaults: defaults)
        var answers: [(Bool) -> Void] = []
        access.ask = { _, _, answer in answers.append(answer) }
        let agent = AgentProgram(id: "TEAM:agent", path: "/Applications/Agent.app")

        #expect(access.refusal(for: agent, name: "Agent") != nil)
        #expect(access.refusal(for: agent, name: "Agent") != nil)
        #expect(answers.count == 1)
        answers[0](false)
        #expect(access.refusal(for: agent, name: "Agent")?.contains("did not allow") == true)
        access.setAllowed(true, program: agent.id)
        #expect(AgentAccess(defaults: defaults).refusal(for: agent, name: nil) == nil)
        // Другая программа с тем же именем — новый вопрос.
        #expect(access.refusal(for: AgentProgram(id: "OTHER:agent", path: "/tmp/x"), name: "Agent") != nil)
        #expect(answers.count == 2)
        access.forget(agent.id)
        #expect(access.refusal(for: agent, name: nil) != nil)
        #expect(answers.count == 3)
    }

    @Test func refusedAgentCannotTouchCards() throws {
        let board = makeBoard()
        board.addAgentCard(text: "Note", slot: 2)
        let request = try JSONSerialization.data(withJSONObject: ["id": 1, "method": "tools/call",
                                                                 "params": ["name": "list_cards"]] as [String: Any])
        let reply = try #require(AgentTools(viewModel: board, refusal: "Not allowed").reply(to: request))
        let text = String(decoding: reply, as: UTF8.self)
        #expect(text.contains("Not allowed") && !text.contains("Note"))
    }

    private let kanban = "::: board\n## Plan\n- One\n- Two\n||\n## Doing\n- Three\n||\n## Ready\n- Four\n||\n## Done\n- [x] Five"

    @Test func agentCardsUseTemplateSizesAndFreeSpots() throws {
        let board = makeBoard()
        board.lastCanvasSize = CGSize(width: 1800, height: 1100)
        let long = String(repeating: "Some longer sentence about the project. ", count: 60)
        for text in [kanban, "Buy tea", long, kanban] {
            #expect(try !call(board, "create_card", ["text": text, "space": 2]).isError)
        }
        let cards = board.cards(inSlot: 2)
        #expect(cards.map(\.size) == [CardTemplate.all[3].size, CardTemplate.blank.size, CardTemplate.blank.size, CardTemplate.all[3].size])
        for card in cards {
            for other in cards where other.id != card.id {
                let area = CGRect(origin: card.position, size: card.size).insetBy(dx: -15, dy: -15)
                #expect(!area.intersects(CGRect(origin: other.position, size: other.size)))
            }
        }
        // Больше четырёх колонок своего шаблона не имеют, но и 10 не вылезают за карточку.
        let wide = "::: board" + String(repeating: "\n||", count: 9)
        #expect(CardTemplate.matching(wide).size.width >= KanbanBoard.minimumCardWidth(for: wide))
    }

    @Test func cardLandsInTheRequestedSpaceEvenWhenItIsFull() throws {
        let board = makeBoard()
        board.lastCanvasSize = CGSize(width: 900, height: 500)
        for _ in 0..<3 {
            #expect(try !call(board, "create_card", ["text": kanban, "space": 2]).isError)
        }
        #expect(board.cards(inSlot: 2).count == 3)
        let other = board.addAgentCard(text: kanban, slot: 3)
        #expect(try !call(board, "move_card", ["id": other.id.uuidString, "space": 2]).isError)
        #expect(board.cards(inSlot: 2).count == 4)
        for card in board.cards(inSlot: 2) {
            #expect(CGRect(origin: .zero, size: board.lastCanvasSize).contains(CGRect(origin: card.position, size: card.size)))
        }
    }

    @Test func cardGrowsWhenItsTextBecomesAWiderBoard() throws {
        let board = makeBoard()
        board.lastCanvasSize = CGSize(width: 1800, height: 1100)
        let card = board.addAgentCard(text: "Note", slot: 2)
        let size = card.size
        #expect(try !call(board, "update_card", ["id": card.id.uuidString, "text": "Another note"]).isError)
        #expect(card.size == size)
        #expect(try !call(board, "update_card", ["id": card.id.uuidString, "text": kanban]).isError)
        #expect(card.size.width == CardTemplate.all[3].size.width)
    }
}
