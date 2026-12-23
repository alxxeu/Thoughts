import AppKit
import Testing
@testable import Thoughts

@MainActor
struct KanbanBoardViewTests {
    private static let sample = "::: board\n## Plan\n- a\n- b\n||\n## Done\n- c"

    @MainActor private final class Fixture {
        let view = KanbanBoardView(typography: CardTypography(font: .systemFont(ofSize: 15), color: .white))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 360), styleMask: .borderless, backing: .buffered, defer: true)
        var text: String

        init(_ text: String) {
            self.text = text
            window.isReleasedWhenClosed = false
            view.onChange = { [unowned self] in self.text = $0 }
            view.frame = window.contentView!.bounds
            window.contentView!.addSubview(view)
            load(text)
        }

        func load(_ text: String) {
            view.load(text, typography: CardTypography(font: .systemFont(ofSize: 15), color: .white))
            view.layoutSubtreeIfNeeded()
        }
        func id(_ column: Int, _ index: Int) -> UUID { view.board.columns[column].items[index].id }
        var editor: NSTextView? { window.firstResponder as? NSTextView }
        func command(_ selector: Selector) { editor?.doCommand(by: selector) }
        func type(_ string: String) { editor?.insertText(string, replacementRange: editor!.selectedRange()) }
        /// В приложении группу отмены закрывает конец события, в тесте событий нет.
        func undoable(_ edit: () -> Void) {
            window.undoManager?.groupsByEvent = false
            window.undoManager?.beginUndoGrouping()
            edit()
            window.undoManager?.endUndoGrouping()
        }
        /// О фокусе доска сообщает на следующем проходе цикла.
        func settle() async { try? await Task.sleep(for: .milliseconds(30)) }
    }

    @Test func loadingDoesNotRewriteTheText() {
        let f = Fixture(Self.sample)
        #expect(f.text == Self.sample)
        #expect(f.view.titles.map(\.stringValue) == ["Plan", "Done"])
        #expect(f.view.tiles.count == 3)
    }

    @Test func typingGoesIntoTheCardText() {
        let f = Fixture(Self.sample)
        f.view.focusFirstItem()
        f.type("!")
        #expect(f.text == "::: board\n## Plan\n- a!\n- b\n||\n## Done\n- c")
        f.window.makeFirstResponder(f.view.titles[1])
        f.editor?.selectAll(nil)
        f.type("Ready")
        #expect(f.text == "::: board\n## Plan\n- a!\n- b\n||\n## Ready\n- c")
    }

    @Test func returnAddsAnItemAndBackspaceRemovesIt() {
        let f = Fixture(Self.sample)
        f.view.focusFirstItem()
        f.command(#selector(NSResponder.insertNewline(_:)))
        f.type("new")
        #expect(f.text == "::: board\n## Plan\n- new\n- a\n- b\n||\n## Done\n- c")
        f.editor?.selectAll(nil)
        f.command(#selector(NSResponder.deleteBackward(_:)))
        f.command(#selector(NSResponder.deleteBackward(_:)))
        #expect(f.text == Self.sample)
        // Плиток выше нет — курсор уходит в имя колонки.
        #expect(f.editor?.delegate === f.view.titles[0])
    }

    @Test func structuralEditsUndoAndRedo() {
        let f = Fixture(Self.sample)
        f.undoable { f.view.toggleDone(f.id(0, 0)) }
        #expect(f.text == "::: board\n## Plan\n- b\n- [x] a\n||\n## Done\n- c")
        f.undoable { f.view.move(f.id(0, 0), toColumn: 1, at: 0) }
        #expect(f.text == "::: board\n## Plan\n- [x] a\n||\n## Done\n- b\n- c")
        f.undoable { f.view.delete(f.id(1, 1)) }
        #expect(f.text == "::: board\n## Plan\n- [x] a\n||\n## Done\n- b")
        f.undoable { f.view.addColumn() }
        #expect(f.view.titles.count == 3)
        for _ in 0..<4 { f.window.undoManager?.undo() }
        #expect(f.text == Self.sample)
        f.window.undoManager?.redo()
        #expect(f.text == "::: board\n## Plan\n- b\n- [x] a\n||\n## Done\n- c")
    }

    @Test func outsideChangeReplacesTheBoard() {
        let f = Fixture(Self.sample)
        f.load("::: board\n## Only\n- z")
        #expect(f.view.titles.map(\.stringValue) == ["Only"])
        #expect(f.view.tiles.values.map(\.text) == ["z"])
        #expect(f.text == Self.sample) // чужую правку доска не записывает обратно
    }

    @Test func firstItemAdoptsTheHintedTitle() {
        let f = Fixture("::: board\n||")
        f.view.addItem(toColumn: 1, at: 0)
        #expect(f.view.board.columns.map(\.title) == ["", "To go"])
    }

    @Test func longTextMakesTheTileTaller() {
        let f = Fixture("::: board\n- a\n- " + String(repeating: "word ", count: 60))
        let short = f.view.tiles[f.id(0, 0)]!, long = f.view.tiles[f.id(0, 1)]!
        #expect(short.frame.height < 50)
        #expect(long.frame.height > 100)
        #expect(long.frame.minY == short.frame.maxY + 8)
    }

    @Test func focusIsReportedOnceForTheWholeBoard() async {
        let f = Fixture(Self.sample)
        var events: [Bool] = []
        f.view.onFocusChange = { events.append($0) }
        f.view.focusFirstItem()
        await f.settle()
        f.window.makeFirstResponder(f.view.tiles[f.id(1, 0)]!.field)
        await f.settle()
        f.view.endEditing()
        await f.settle()
        #expect(events == [true, false])
    }

    /// Одни кнопки на доску: стоят у плитки под курсором, прячутся вместе с ним.
    @Test func buttonsFollowThePointer() {
        let f = Fixture(Self.sample)
        func center(_ index: Int) -> CGPoint {
            let tile = f.view.tiles[f.id(0, index)]!
            return tile.convert(CGPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: f.view)
        }
        f.view.hover(at: center(0))
        let first = f.view.doneButton.frame
        f.view.hover(at: center(1))
        #expect(f.view.doneButton.frame.minY > first.minY)
        #expect(!f.view.doneButton.isHidden && !f.view.deleteButton.isHidden)
        // Плитка ушла в конец, курсор на месте — кнопки уже у той, что встала под него.
        f.view.hover(at: center(0))
        f.view.toggleDone(f.id(0, 0))
        #expect(f.view.doneButton.frame == first)
        #expect(!f.view.doneButton.isOn)
        f.view.hover(at: nil)
        #expect(f.view.doneButton.isHidden && f.view.deleteButton.isHidden)
    }

    /// Колонки не уже 80 pt: карточка растёт под них и не выходит за край канвы.
    @Test func cardGrowsWithItsColumns() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kanban-tests-\(UUID().uuidString).json")
        let model = BoardViewModel(store: BoardStore(fileURL: url), archive: CardArchive(fileURL: nil))
        let canvas = CGSize(width: 1000, height: 700)
        let card = model.addCard(at: CGPoint(x: 700, y: 100), size: CGSize(width: 224, height: 224), slot: 2, text: "::: board\n||")
        model.widenToFitBoard(card, canvasSize: canvas)
        #expect(card.size.width == 224) // две колонки помещаются
        for columns in 3...KanbanBoard.maxColumns {
            card.text = "::: board" + String(repeating: "\n||", count: columns - 1)
            model.widenToFitBoard(card, canvasSize: canvas)
            #expect(card.size.width >= CGFloat(columns) * 80 + 20)
            #expect(card.position.x + card.size.width <= canvas.width)
        }
        let widest = card.size.width
        card.text = "::: board"
        model.widenToFitBoard(card, canvasSize: canvas)
        #expect(card.size.width == widest)
        #expect(card.size.height == 224)
    }
}
