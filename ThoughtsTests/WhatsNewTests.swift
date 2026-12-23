import Foundation
import Testing
@testable import Thoughts

@MainActor
struct WhatsNewTests {
    private func freshDefaults() -> UserDefaults {
        let name = "WhatsNewTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func firstInstallShowsNothingAndRemembersVersion() {
        let defaults = freshDefaults()
        #expect(WhatsNew.pendingNote(defaults: defaults, version: "1.4", hasCompletedTour: false) == nil)
        #expect(WhatsNew.pendingNote(defaults: defaults, version: "1.4", hasCompletedTour: true) == nil)
    }

    @Test func updateShowsNoteUntilSeen() {
        let defaults = freshDefaults()
        // Пользователь прошлой версии: тур пройден, версии плашка не помнит.
        #expect(WhatsNew.pendingNote(defaults: defaults, version: "1.4", hasCompletedTour: true)?.version == "1.4")
        WhatsNew.markSeen(defaults: defaults, version: "1.4")
        #expect(WhatsNew.pendingNote(defaults: defaults, version: "1.4", hasCompletedTour: true) == nil)
        // Версии без заметки — без плашки.
        #expect(WhatsNew.pendingNote(defaults: defaults, version: "9.9", hasCompletedTour: true) == nil)
    }

    @Test func noteBecomesMarkdown() {
        let note = ReleaseNote(version: "2.0", sections: [
            .init(title: "New", items: ["**A**", "B"]),
            .init(title: "Note", items: ["C", "D"])
        ])
        #expect(WhatsNew.markdown(for: note) == "# What\u{2019}s new in 2.0\n\n## New\n- **A**\n- B\n\n--\n\n> C\n>\n> D")
    }

    @Test func plainSectionHasNoBullets() {
        let note = ReleaseNote(version: "2.0", sections: [
            .init(title: "Note", items: ["A"]),
            .init(title: "Snow", items: ["B"], isPlain: true),
            .init(title: "New", items: ["C"])
        ])
        #expect(WhatsNew.markdown(for: note) == "# What\u{2019}s new in 2.0\n\n> A\n\n## Snow\nB\n\n--\n\n## New\n- C")
    }

    @Test func noteWithBoardBecomesKanban() throws {
        let note = ReleaseNote(version: "2.0", sections: [], board: [
            .init(title: "New", items: ["A", "B"]),
            .init(title: "Fixed", items: ["C"])
        ])
        let text = WhatsNew.cardText(for: note)
        #expect(text == "::: board\n## New\n- A\n- B\n||\n## Fixed\n- C")
        let board = try #require(KanbanBoard.parse(text))
        #expect(board.columns.map(\.title) == ["New", "Fixed"])
        #expect(board.columns.map { $0.items.count } == [2, 1])
    }

    @Test func currentReleaseHasANote() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        #expect(ReleaseNotes.all.first?.version == version)
    }

    @Test func surveyCardHasTheLink() throws {
        let note = ReleaseNotes.all.first { $0.version == "1.6" }
        #expect(note?.board == nil)
        #expect(note?.sections.map(\.title) == ["Note", "New", "Improved", "Fixed"])
        // Опрос — ссылкой Markdown на двух языках, в карточке она кликабельна.
        let card = WhatsNew.markdown(for: try #require(note))
        #expect(card.contains("[Take the survey](\(ReleaseNotes.surveyURL))"))
        #expect(card.contains("[Пройти опрос](\(ReleaseNotes.surveyURL))\n\n## New"), "без разделителя после цитаты")
    }
}
