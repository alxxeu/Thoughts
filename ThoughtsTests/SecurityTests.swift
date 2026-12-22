import CoreGraphics
import Foundation
import Testing
@testable import Thoughts

@MainActor
struct SecurityTests {
    @Test func archiveHidesPrivateCardsAndCardsOfLockedSpaces() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("security-tests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let board = BoardViewModel(store: BoardStore(fileURL: url), archive: CardArchive(fileURL: nil))
        func archived(_ slot: Int, _ mode: CardPrivacyMode = .none) -> ArchivedCard {
            var record = makeCardRecord(slot: slot)
            record.privacyMode = mode.rawValue
            return ArchivedCard(record: record, archivedAt: Date())
        }
        let index = try #require(board.workspaces.firstIndex { $0.slot == 3 })
        board.workspaces[index].isProtected = true

        #expect(!board.isHidden(archived(2)))
        #expect(board.isHidden(archived(2, .lock)))
        // Включён ли Space Lock, решают настройки этого Mac — менять их в тесте нельзя.
        #expect(board.isHidden(archived(3)) == board.isSpaceLockEnforced)
    }

    @Test func replacingImportNoticesLostProtection() {
        let current = [Workspace(slot: 1, name: "Open"), Workspace(slot: 2, name: "Secret", isProtected: true)]
        func backup(_ workspaces: [Workspace]) -> BoardSnapshot {
            BoardSnapshot(workspaces: workspaces.map { WorkspaceRecord($0) }, cards: [])
        }
        #expect(!backup(current).removesProtection(from: current))
        #expect(!backup([]).removesProtection(from: current))
        #expect(backup([Workspace(slot: 2, name: "Secret")]).removesProtection(from: current))
    }

    @Test func passcodePausesAfterEveryFifthFailure() throws {
        let suite = "throttle-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let throttle = PasscodeThrottle(defaults: defaults)
        let now = Date(timeIntervalSince1970: 1_000_000)

        for _ in 0..<4 { throttle.recordFailure(now: now) }
        #expect(throttle.remaining(now: now) == 0)
        throttle.recordFailure(now: now)
        #expect(throttle.remaining(now: now) == 30)
        // Перезапуск приложения счёт не обнуляет.
        #expect(PasscodeThrottle(defaults: defaults).remaining(now: now) == 30)
        #expect(throttle.remaining(now: now.addingTimeInterval(30)) == 0)
        for _ in 0..<5 { throttle.recordFailure(now: now) }
        #expect(throttle.remaining(now: now) == 60)
        for _ in 0..<50 { throttle.recordFailure(now: now) }
        #expect(throttle.remaining(now: now) == 900)
        #expect(throttle.remaining(now: now.addingTimeInterval(-86_400)) == 900)
        throttle.reset()
        #expect(throttle.remaining(now: now) == 0)
    }

    @Test func onlyWebMailAndPhoneLinksOpenWithoutAsking() throws {
        for address in ["https://example.com", "HTTP://example.com", "mailto:a@example.com", "tel:123", "example.com"] {
            #expect(MarkdownRenderer.opensWithoutAsking(try #require(MarkdownRenderer.linkTarget(address))))
        }
        for address in ["file:///Applications/Calculator.app", "smb://host/share", "shortcuts://run-shortcut?name=x"] {
            #expect(!MarkdownRenderer.opensWithoutAsking(try #require(MarkdownRenderer.linkTarget(address))))
        }
    }

    @Test func agentQuestionNamesWhatTheAnswerCovers() {
        let folder = AgentAccess.details(for: AgentProgram(id: "/opt/node/bin", path: "/opt/node/bin/node"))
        #expect(folder.contains("every program in the folder /opt/node/bin"))
        let system = AgentAccess.details(for: AgentProgram(id: "/bin/zsh", path: "/bin/zsh"))
        #expect(system.contains("everything run by this program"))
        let signed = AgentAccess.details(for: AgentProgram(id: "TEAM:agent", path: "/Applications/Agent.app"))
        #expect(!signed.contains("Your answer applies") && signed.contains("chose this name itself"))
        #expect(!AgentAccess.details(for: AgentProgram(id: AgentProgram.claudeDesktop, path: "/x")).contains("chose this name"))
    }
}
