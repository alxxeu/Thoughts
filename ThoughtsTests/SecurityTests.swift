import AppKit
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

    @Test func archivedVersionIsHiddenOnceTheCardIsLocked() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("security-tests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let board = BoardViewModel(store: BoardStore(fileURL: url), archive: CardArchive(fileURL: nil))
        let card = board.addCard(at: .zero, size: CGSize(width: 104, height: 104), slot: 2, text: "old")
        board.replaceText(of: card, with: "new", slot: 2)
        let version = try #require(board.archive.items.first)
        #expect(!board.isHidden(version))
        card.privacyMode = .lock
        #expect(board.isHidden(version))
    }

    @Test func importNeitherUnlocksCardsNorMovesThemOutOfProtectedSpaces() {
        let id = UUID()
        var local = makeCardRecord(id: id, slot: 2, text: "secret", metaAt: 100)
        local.privacyMode = CardPrivacyMode.lock.rawValue
        let crafted = makeCardRecord(id: id, slot: 1, text: "x", contentAt: 1, metaAt: 900)
        let merged = BoardMerger.merge(
            local: BoardSnapshot(workspaces: [WorkspaceRecord(slot: 2, name: "S", isProtected: true, modifiedAt: .distantPast)], cards: [local]),
            incoming: BoardSnapshot(workspaces: [], cards: [crafted])
        ).cards[0]
        #expect(merged.text == "secret" && merged.workspaceSlot == 2)
        #expect(merged.privacyMode == CardPrivacyMode.lock.rawValue)
    }

    @Test func unrelatedEditKeepsTheLockButDeliberateUnlockWins() {
        func space(_ name: String, _ isProtected: Bool, _ at: TimeInterval) -> WorkspaceRecord {
            WorkspaceRecord(slot: 1, name: name, isProtected: isProtected, modifiedAt: Date(timeIntervalSince1970: at))
        }
        // Обе стороны приходят к одному: замок цел, имя новое, время новее обеих версий.
        for (a, b) in [(space("Old", true, 1), space("New", false, 2)), (space("New", false, 2), space("Old", true, 1))] {
            let merged = BoardMerger.merge(a, b, keepProtection: false)
            #expect(merged.isProtected && merged.name == "New" && merged.modifiedAt > b.modifiedAt && merged.modifiedAt > a.modifiedAt)
        }
        #expect(!BoardMerger.merge(space("Same", true, 1), space("Same", false, 2), keepProtection: false).isProtected)

        let id = UUID()
        var locked = makeCardRecord(id: id, metaAt: 1)
        locked.privacyMode = CardPrivacyMode.lock.rawValue
        var retagged = makeCardRecord(id: id, metaAt: 2)
        #expect(BoardMerger.merge(locked, retagged).privacyMode == CardPrivacyMode.none.rawValue)
        retagged.tagColor = CardTagColor.red.rawValue
        let merged = BoardMerger.merge(locked, retagged)
        #expect(merged.privacyMode == CardPrivacyMode.lock.rawValue && merged.tagColor == CardTagColor.red.rawValue)
        #expect(merged.metaModifiedAt > retagged.metaModifiedAt)
    }

    @Test func importedValuesAreBounded() throws {
        let now = Date()
        var card = makeCardRecord(x: -1e300, width: 1e300)
        card.metaModifiedAt = .distantFuture
        let safe = try #require(card.sanitized(now: now))
        #expect(safe.width == 10_000 && safe.x == -100_000 && safe.metaModifiedAt == now)
        card.y = .nan
        #expect(card.sanitized() == nil)
        let space = WorkspaceRecord(slot: 3, name: String(repeating: "x", count: 5_000), isProtected: false, modifiedAt: .distantFuture)
        #expect(space.sanitized(now: now).name.count == BoardViewModel.maxWorkspaceNameLength && space.sanitized(now: now).modifiedAt == now)

        let huge = Card(position: .zero, size: CGSize(width: 1e300, height: 1e300), text: "x")
        #expect(try JSONDecoder().decode(Card.self, from: JSONEncoder().encode(huge)).size.width == 10_000)
        #expect(TidyGeometry.normalizedSizes([.init(id: huge.id, size: huge.size)])[huge.id] != nil)
        let many = BoardSnapshot(workspaces: [], cards: (0...BoardLimits.cardCount).map { _ in makeCardRecord() })
        #expect(throws: BackupCodec.BackupError.tooManyCards) { try BackupCodec.decode(BackupCodec.encode(many, password: nil), password: nil) }
    }

    @Test func hostileTextNeitherCrashesNorHangs() {
        let storage = NSTextStorage(string: "# \u{301}x\n## \u{301}y")
        MarkdownRenderer.style(storage, typography: AppearanceSettings.shared.cardTypography)
        let item = "\(Int.max). text"
        #expect(LiveMarkdown.newline(at: (item as NSString).length, text: item) == nil)
        #expect(CardTextView.listPrefixLength(in: item) == nil)

        let start = ContinuousClock.now
        _ = MarkdownStyler.parse(String(repeating: "[", count: 10_000))
        #expect(MarkdownStyler.parse(String(repeating: "**a**\n", count: 50_000)).count == 1)
        #expect(ContinuousClock.now - start < .seconds(10))

        #expect(KanbanBoard.parse("::: board\n" + String(repeating: "||\n", count: 50))?.columns.count == KanbanBoard.maxColumns)
        #expect(!KanbanBoard.isBoard("::: board\n" + String(repeating: "- a\n", count: 5_000)))
        #expect((MarkdownStyler.parse(String(repeating: "||\n", count: 50)).map(\.column).max() ?? 0) < KanbanBoard.maxColumns)
    }

    @Test func oldSafetyCopiesAreRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("copies-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["before-import-1.thoughtsbackup", "before-markdown-1.json", "other.json"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
        AutomaticBackups.pruneOldBackups(in: folder)
        #expect(try names().count == 3)
        AutomaticBackups.pruneOldBackups(in: folder, now: Date().addingTimeInterval(31 * 24 * 3600))
        #expect(try names() == ["other.json"])
    }

    @Test func launchArgumentsCannotTouchLocks() {
        let arguments: [String: Any] = ["security.isPasscodeEnabled": "NO", "sync.keepsLocks": "NO", "agents.isEnabled": "YES", "fastTips": "YES"]
        #expect(Array(LaunchArguments.withoutProtected(arguments).keys) == ["fastTips"])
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
        #expect(signed.contains("any script or tool this program runs") && signed.contains("chose this name itself"))
        #expect(!AgentAccess.details(for: AgentProgram(id: AgentProgram.claudeDesktop, path: "/x")).contains("chose this name"))
    }
}
