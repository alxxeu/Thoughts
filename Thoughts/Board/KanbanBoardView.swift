import AppKit
import SwiftUI

/// Карточка-виджет «канбан» (см. KanbanBoard), пока текст карточки начинается с метки
/// `::: board`. Источник истины — текст карточки: каждая правка сразу пишется в него, внешние
/// изменения (синк, агент) перерисовывают доску. На AppKit, а не на SwiftUI: полей на доске
/// десятки, и SwiftUI-поля заметно задерживали открытие Space.
struct KanbanBoardCard: View {
    @Binding var text: String
    @Binding var isFocused: Bool
    var typography: CardTypography
    /// Карточка едет в Focus Mode или обратно: доска скрыта, раскладывать её на каждый кадр незачем.
    var isLayoutPaused: Bool
    var onTextChange: () -> Void
    var onFocusChange: (Bool) -> Void
    /// Escape в поле доски. nil — обычное поведение поля.
    var onEscape: (() -> Void)?

    @State private var link = KanbanBoardLink()

    var body: some View {
        KanbanBoardRepresentable(card: self, link: link)
            // Курсор ловит SwiftUI, как у кнопок самой карточки: внутри его иерархии видимая
            // область NSView не обрезана карточкой, и NSTrackingArea доски врёт о входе и выходе.
            .onContinuousHover { phase in
                if case .active(let point) = phase { link.view?.hover(at: point) } else { link.view?.hover(at: nil) }
            }
    }
}

private final class KanbanBoardLink { weak var view: KanbanBoardView? }

private struct KanbanBoardRepresentable: NSViewRepresentable {
    let card: KanbanBoardCard
    let link: KanbanBoardLink

    final class Coordinator { var wasFocused = false }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> KanbanBoardView {
        let view = KanbanBoardView(typography: card.typography)
        link.view = view
        return view
    }

    func updateNSView(_ view: KanbanBoardView, context: Context) {
        let card = card, isFocused = card.isFocused
        view.onChange = { card.text = $0; card.onTextChange() }
        view.onFocusChange = { card.isFocused = $0; card.onFocusChange($0) }
        view.onEscape = card.onEscape
        view.isLayoutPaused = card.isLayoutPaused
        view.load(card.text, typography: card.typography)
        // Только на смену: между кликом в поле и приходом isFocused = true карточка ещё
        // считается несфокусированной, и сравнение «как есть» выбивало бы курсор.
        guard context.coordinator.wasFocused != isFocused else { return }
        context.coordinator.wasFocused = isFocused
        let wantsFocus = isFocused
        DispatchQueue.main.async {
            if wantsFocus { if !view.isEditing { view.focusFirstItem() } } else { view.endEditing() }
        }
    }
}

final class KanbanBoardView: NSView, NSTextFieldDelegate {
    var onChange: (String) -> Void = { _ in }
    var onFocusChange: (Bool) -> Void = { _ in }
    var onEscape: (() -> Void)?
    var isLayoutPaused = false { didSet { if oldValue, !isLayoutPaused { needsLayout = true } } }

    private(set) var board = KanbanBoard(columns: [])
    private var lastText: String?
    private var typography: CardTypography
    private var ink: NSColor { typography.color }

    private let scroll = NSScrollView()
    private let content = KanbanContentView()
    private let fade = CAGradientLayer()
    private(set) var titles: [KanbanField] = []
    private(set) var tiles: [UUID: KanbanTileView] = [:]
    /// Куда плитки встанут: пока они едут, наведение и кнопки уже считаются по новым местам.
    private var tileFrames: [UUID: CGRect] = [:]
    /// Кнопки создаются, когда на карточку впервые навели курсор: × и ✓ — одни на доску,
    /// встают к плитке под курсором.
    private var plusButtons: [KanbanGlyphButton] = []
    private(set) lazy var deleteButton = KanbanHoldButton { [weak self] in self?.deleteHovered() }
    private(set) lazy var doneButton = KanbanGlyphButton(glyph: .check) { [weak self] in self?.toggleHovered() }
    private lazy var ghost = KanbanGhostView()

    private(set) var isEditing = false
    /// Где курсор над доской; nil — не над ней.
    private var pointer: CGPoint?
    private var hovered: UUID?
    private var drag: (id: UUID, column: Int, index: Int)?
    /// Для какого размера плитки уже разложены: повторный layout не сбивает идущую анимацию.
    private var laidSize = CGSize.zero

    private static let sidePadding: CGFloat = 10
    private static let topInset: CGFloat = 20 // как у текстовой карточки; низ такой же
    /// Зона затухания плиток под шапкой; первая плитка в покое стоит под ней.
    private static let fadeInset: CGFloat = 10
    private static let tileInset: CGFloat = 12
    private static let tileGap: CGFloat = 8
    /// Подсказки имён первых колонок — «намёк», что их можно переименовать.
    private static let titleHints = ["Plan", "To go", "Ready", "Done"]

    override var isFlipped: Bool { true }

    init(typography: CardTypography) {
        self.typography = typography
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        content.board = self
        scroll.wantsLayer = true
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.horizontalScrollElasticity = .none
        scroll.documentView = content
        // Мягкая граница под шапкой — плитки тают, уходя под заголовки (как кромка карточки).
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor]
        scroll.layer?.mask = fade
        addSubview(scroll)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(contentScrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView
        )
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { undoManager?.removeAllActions(withTarget: self) }
    }

    // MARK: - Содержимое

    /// Текст карточки: свой же, только что записанный, или пришедший снаружи.
    func load(_ text: String, typography newTypography: CardTypography) {
        if newTypography != typography {
            typography = newTypography
            titles.forEach { $0.removeFromSuperview() }
            tiles.values.forEach { $0.removeFromSuperview() }
            titles = []
            tiles = [:]
            lastText = nil
        }
        guard text != lastText, let parsed = KanbanBoard.parse(text) else { return }
        lastText = text
        // Записи отмен относятся к прежней доске.
        undoManager?.removeAllActions(withTarget: self)
        board = parsed
        rebuild()
        laidSize = .zero
        needsLayout = true
    }

    private var titleFont: NSFont {
        let size = typography.font.pointSize * 1.3 // как заголовок второго уровня
        let font = NSFont(descriptor: typography.font.fontDescriptor, size: size) ?? typography.font
        return NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
    }

    private func titleHint(_ column: Int) -> String? {
        Self.titleHints.indices.contains(column) ? Self.titleHints[column] : nil
    }

    /// Поля и плитки — под текущую доску; уже созданные остаются на месте.
    private func rebuild() {
        while titles.count > board.columns.count { titles.removeLast().removeFromSuperview() }
        while titles.count < board.columns.count {
            let field = KanbanField(font: titleFont, color: ink, board: self)
            field.cell?.usesSingleLineMode = true
            field.lineBreakMode = .byTruncatingTail
            addSubview(field)
            titles.append(field)
        }
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail // подсказку поле само не сокращает
        for (index, column) in board.columns.enumerated() {
            let field = titles[index]
            if field.stringValue != column.title { field.stringValue = column.title }
            field.placeholderAttributedString = NSAttributedString(
                string: titleHint(index) ?? "Title", attributes: [.font: titleFont, .foregroundColor: ink.faded(0.32), .paragraphStyle: truncating]
            )
        }

        let items = board.columns.flatMap(\.items)
        let ids = Set(items.map(\.id))
        for (id, tile) in tiles where !ids.contains(id) {
            tile.removeFromSuperview()
            tiles[id] = nil
        }
        for item in items {
            let tile = tiles[item.id] ?? makeTile(item.id)
            tile.text = item.text
            tile.isDone = item.isDone
        }
        plusButtons.forEach { $0.removeFromSuperview() }
        plusButtons = []
        updatePlusButtons()
        needsDisplay = true
    }

    private func makeTile(_ id: UUID) -> KanbanTileView {
        let tile = KanbanTileView(id: id, board: self, font: typography.font, ink: ink)
        content.addSubview(tile)
        tiles[id] = tile
        return tile
    }

    // MARK: - Раскладка

    private var columnWidth: CGFloat {
        max((bounds.width - Self.sidePadding * 2) / CGFloat(max(board.columns.count, 1)), 80)
    }
    private var headerHeight: CGFloat { max(ceil(titleFont.boundingRectForFont.height), 26) }

    private func column(atX x: CGFloat) -> Int {
        min(max(Int(((x - Self.sidePadding) / columnWidth).rounded(.down)), 0), max(board.columns.count - 1, 0))
    }

    override func layout() {
        super.layout()
        guard !isLayoutPaused, bounds.width > 0 else { return }
        layoutHeader()
        guard laidSize != bounds.size else { return }
        layoutTiles(animated: false)
    }

    private func layoutHeader() {
        let width = columnWidth
        for (index, field) in titles.enumerated() {
            let height = ceil(field.fittingSize.height)
            field.frame = CGRect(x: Self.sidePadding + CGFloat(index) * width + 14, y: Self.topInset + (headerHeight - height) / 2,
                                 width: max(width - 50, 10), height: height)
        }
        for (index, button) in plusButtons.enumerated() {
            button.frame = CGRect(x: Self.sidePadding + CGFloat(index + 1) * width - 38, y: Self.topInset + (headerHeight - 26) / 2,
                                  width: 26, height: 26)
        }
        let y = Self.topInset + headerHeight
        scroll.frame = CGRect(x: 0, y: y, width: bounds.width, height: max(bounds.height - y, 0))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = CGRect(origin: .zero, size: scroll.frame.size)
        let edge = Self.fadeInset / max(scroll.frame.height, 1)
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: edge)
        CATransaction.commit()
        needsDisplay = true
    }

    private func layoutTiles(animated: Bool) {
        laidSize = bounds.size
        let width = columnWidth
        var bottom: CGFloat = 0
        var frames: [(tile: KanbanTileView, frame: CGRect)] = []
        for (index, column) in board.columns.enumerated() {
            var y = Self.fadeInset
            for item in column.items {
                guard let tile = tiles[item.id] else { continue }
                let tileWidth = width - Self.tileInset * 2
                let height = tile.height(forWidth: tileWidth)
                frames.append((tile, CGRect(x: Self.sidePadding + CGFloat(index) * width + Self.tileInset, y: y, width: tileWidth, height: height)))
                y += height + Self.tileGap
            }
            bottom = max(bottom, y - Self.tileGap)
        }
        tileFrames = Dictionary(uniqueKeysWithValues: frames.map { ($0.tile.id, $0.frame) })
        content.setFrameSize(CGSize(width: bounds.width, height: max(bottom + Self.topInset, scroll.frame.height)))

        guard animated else {
            for (tile, frame) in frames { tile.frame = frame }
            updateHover()
            return
        }
        // Новая плитка проявляется сразу на своём месте, остальные плавно расступаются.
        for (tile, frame) in frames where tile.frame.isEmpty {
            tile.frame = frame
            tile.alphaValue = 0
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for (tile, frame) in frames {
                if tile.frame != frame { tile.animator().frame = frame }
                if tile.alphaValue != 1 { tile.animator().alphaValue = 1 }
            }
        }
        updateHover()
    }

    /// Линии между колонками — на всю высоту, без стыков шапка/тело.
    override func draw(_ dirtyRect: NSRect) {
        guard board.columns.count > 1 else { return }
        ink.faded(0.22).setFill()
        for index in 1..<board.columns.count {
            CGRect(x: Self.sidePadding + CGFloat(index) * columnWidth - 0.5, y: Self.topInset,
                   width: 1, height: bounds.height - Self.topInset * 2).fill()
        }
    }

    // MARK: - Правки

    /// Структурная правка (добавить, удалить, перенести) — плавно и с отменой.
    private func change(_ edit: (inout KanbanBoard) -> Void) {
        let before = board
        edit(&board)
        guard board.serialized() != before.serialized() else { return }
        registerUndo(restoring: before)
        applyChange()
    }

    private func applyChange() {
        save()
        rebuild()
        layoutHeader()
        layoutTiles(animated: true)
    }

    private func save() {
        let text = board.serialized()
        lastText = text
        onChange(text)
    }

    /// ⌘Z / ⇧⌘Z: вернуть доску целиком (и записать обратную правку для повтора).
    private func registerUndo(restoring previous: KanbanBoard) {
        undoManager?.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated {
                view.endEditing()
                view.registerUndo(restoring: view.board)
                view.board = previous
                view.applyChange()
            }
        }
    }

    func addItem(toColumn column: Int, at index: Int) {
        var id: UUID?
        change {
            adoptHint(&$0, column: column)
            id = $0.addItem(toColumn: column, at: index)
        }
        if let id { edit(tiles[id]?.field) }
    }

    func delete(_ id: UUID) {
        endEditing()
        change { $0.removeItem(id) }
    }

    func toggleDone(_ id: UUID) {
        endEditing()
        change { $0.toggleDone(id) }
    }

    func addColumn() {
        endEditing()
        change { $0.addColumn() }
        edit(titles.last)
    }

    func removeColumn(_ column: Int) {
        endEditing()
        change { $0.removeColumn(column) }
    }

    func move(_ id: UUID, toColumn column: Int, at index: Int) {
        endEditing()
        change {
            adoptHint(&$0, column: column)
            $0.moveItem(id, toColumn: column, at: index)
        }
    }

    /// В колонке без имени появляется первый пункт — подсказка становится именем.
    private func adoptHint(_ board: inout KanbanBoard, column: Int) {
        guard board.columns.indices.contains(column), board.columns[column].title.isEmpty,
              board.columns[column].items.isEmpty, let hint = titleHint(column) else { return }
        board.setTitle(hint, ofColumn: column)
    }

    // MARK: - Фокус и ввод

    /// Фокус — в первый пункт первой колонки (или в её имя, если пунктов нет).
    func focusFirstItem() {
        guard let first = board.columns.first else { return }
        edit(first.items.first.flatMap { tiles[$0.id]?.field } ?? titles.first)
    }

    func endEditing() {
        if editorField != nil { window?.makeFirstResponder(nil) }
    }

    /// Поле этой доски, в котором сейчас курсор.
    private var editorField: NSView? {
        guard let field = (window?.firstResponder as? NSTextView)?.delegate as? NSView, field.isDescendant(of: self) else { return nil }
        return field
    }

    private func edit(_ field: KanbanField?) {
        guard let field, window?.makeFirstResponder(field) == true else { return }
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        if let tile = field.superview as? KanbanTileView { tile.scrollToVisible(tile.bounds.insetBy(dx: 0, dy: -Self.fadeInset)) }
    }

    /// Переход между полями доски — не потеря фокуса, поэтому решаем, когда всё улеглось.
    fileprivate func fieldFocusChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isEditing != (editorField != nil) else { return }
            isEditing.toggle()
            updatePlusButtons()
            onFocusChange(isEditing)
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) { fieldFocusChanged() }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? KanbanField else { return }
        if let tile = field.superview as? KanbanTileView {
            board.setText(field.stringValue, of: tile.id)
            layoutTiles(animated: false)
        } else if let column = titles.firstIndex(of: field) {
            board.setTitle(field.stringValue, ofColumn: column)
        }
        save()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let field = control as? KanbanField else { return false }
        let id = (field.superview as? KanbanTileView)?.id
        let place = id.flatMap { board.location(of: $0) }
        switch selector {
        case #selector(insertNewline(_:)):
            // ⇧Return — перенос строки внутри пункта, Return — новый пункт на этом месте.
            if place != nil, NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                addItem(toColumn: place?.column ?? titles.firstIndex(of: field) ?? 0, at: place?.index ?? 0)
            }
            return true
        case #selector(deleteBackward(_:)):
            // Backspace в пустой плитке: удалить её, курсор — в предыдущую.
            guard textView.string.isEmpty, let id, let place else { return false }
            let previous = place.index > 0 ? board.columns[place.column].items[place.index - 1].id : nil
            delete(id)
            edit(previous.flatMap { tiles[$0]?.field } ?? titles[place.column])
            return true
        case #selector(cancelOperation(_:)):
            guard let onEscape else { return false }
            onEscape()
            return true
        default:
            return false
        }
    }

    // MARK: - Наведение

    /// Курсор над доской (в её координатах); nil — ушёл.
    func hover(at point: CGPoint?) {
        let wasHovered = pointer != nil
        pointer = point
        if wasHovered != (point != nil) { updatePlusButtons() }
        plusButtons.forEach { $0.isHovering = point.map($0.frame.contains) ?? false }
        updateHover()
    }

    @objc private func contentScrolled() { updateHover() }

    private func updateHover() {
        guard drag == nil, !deleteButton.isHolding else { return }
        guard let pointer, scroll.frame.contains(pointer) else { return setHovered(nil) }
        let local = content.convert(pointer, from: self)
        setHovered(tileFrames.first { $0.value.contains(local) }?.key)
    }

    private func setHovered(_ id: UUID?) {
        guard id != nil || hovered != nil else { return }
        if let hovered { tiles[hovered]?.showsCheck = true }
        hovered = id
        guard let id, let tile = tiles[id], let frame = tileFrames[id] else {
            deleteButton.isHidden = true
            doneButton.isHidden = true
            return
        }
        // Поверх плиток, созданных позже кнопок.
        if content.subviews.last !== doneButton {
            content.addSubview(deleteButton)
            content.addSubview(doneButton)
        }
        tile.showsCheck = false
        deleteButton.ink = ink
        deleteButton.frame = CGRect(x: frame.maxX - 25, y: frame.minY + 3, width: 22, height: 22)
        deleteButton.isHidden = false
        doneButton.ink = ink
        doneButton.isOn = tile.isDone
        doneButton.toolTip = tile.isDone ? "Mark as not done" : "Mark as done"
        doneButton.frame = CGRect(x: frame.maxX - 25, y: frame.maxY - 25, width: 22, height: 22)
        doneButton.isHidden = false
    }

    private func toggleHovered() { if let hovered { toggleDone(hovered) } }
    private func deleteHovered() { if let hovered { delete(hovered) } }

    /// «+» у колонок видны, пока на карточку навели курсор или в ней печатают.
    private func updatePlusButtons() {
        let isVisible = pointer != nil || isEditing || drag != nil
        if isVisible, plusButtons.isEmpty {
            plusButtons = board.columns.indices.map { column in
                let button = KanbanGlyphButton(glyph: .plus) { [weak self] in self?.addItem(toColumn: column, at: 0) }
                button.ink = ink
                addSubview(button)
                return button
            }
            layoutHeader()
        }
        plusButtons.forEach { $0.isHidden = !isVisible }
    }

    // MARK: - Перенос плитки

    fileprivate func dragTile(_ tile: KanbanTileView, with event: NSEvent) {
        if drag == nil {
            setHovered(nil)
            ghost.show(tile, ink: ink)
            ghost.frame = content.bounds
            content.addSubview(ghost)
            tile.alphaValue = 0.35
        }
        content.autoscroll(with: event)
        let pointer = content.convert(event.locationInWindow, from: nil)
        let column = column(atX: pointer.x)
        let items = board.columns[column].items
        let index = items.filter { (tiles[$0.id]?.frame.midY ?? 0) < pointer.y }.count
        drag = (tile.id, column, index)
        updatePlusButtons()

        // Линия вставки — на стыке плиток; в пустой колонке — вверху.
        let next = items.indices.contains(index) ? tiles[items[index].id]?.frame.minY : nil
        let last = items.last.flatMap { tiles[$0.id]?.frame.maxY }
        let y = next.map { $0 - Self.tileGap / 2 } ?? last.map { $0 + Self.tileGap / 2 } ?? Self.fadeInset
        let width = columnWidth
        ghost.move(to: pointer, line: CGRect(x: Self.sidePadding + CGFloat(column) * width + 18, y: y - 1.5, width: width - 36, height: 3))
    }

    fileprivate func endDrag(_ tile: KanbanTileView) {
        guard let drag else { return }
        self.drag = nil
        ghost.removeFromSuperview()
        tile.alphaValue = 1
        move(drag.id, toColumn: drag.column, at: drag.index)
        updatePlusButtons()
        updateHover()
    }

    // MARK: - Меню

    /// Правый клик в пустом месте колонки; под курсором — своя колонка.
    override func menu(for event: NSEvent) -> NSMenu? {
        let index = column(atX: convert(event.locationInWindow, from: nil).x)
        let title = board.columns[index].title
        let name = title.isEmpty ? (titleHint(index) ?? "Column \(index + 1)") : title
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(KanbanMenuItem("Add Column", isEnabled: board.columns.count < KanbanBoard.maxColumns) { [weak self] in self?.addColumn() })
        if board.columns.count > 1 {
            menu.addItem(KanbanMenuItem("Remove Column \u{201C}\(name)\u{201D}") { [weak self] in self?.removeColumn(index) })
        }
        menu.addItem(KanbanMenuItem("Copy as Markdown") { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(board.markdown(), forType: .string)
        })
        return menu
    }
}

// MARK: - Части доски

private extension NSColor {
    /// Доля от собственной непрозрачности цвета (как `.opacity` в SwiftUI).
    func faded(_ share: CGFloat) -> NSColor { withAlphaComponent(alphaComponent * share) }
}

private final class KanbanMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, isEnabled: Bool = true, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        self.isEnabled = isEnabled
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}

/// Прокручиваемая часть с плитками.
private final class KanbanContentView: NSView {
    weak var board: KanbanBoardView?
    override var isFlipped: Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { board?.menu(for: event) }
}

/// Поле заголовка или плитки. Редактор ввода у всех полей окна один — системный.
final class KanbanField: NSTextField {
    private weak var board: KanbanBoardView?

    init(font: NSFont, color: NSColor, board: KanbanBoardView) {
        self.board = board
        super.init(frame: .zero)
        self.font = font
        textColor = color
        delegate = board
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        isEditable = true
        isSelectable = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result {
            (currentEditor() as? NSTextView)?.insertionPointColor = textColor ?? .textColor
            board?.fieldFocusChanged()
        }
        return result
    }
}

/// Плитка: подложка с текстом слева. Переносится за любое место подложки вне текста.
final class KanbanTileView: NSView {
    let id: UUID
    let field: KanbanField
    private weak var board: KanbanBoardView?
    private let ink: NSColor
    private var measured: (text: String, width: CGFloat, height: CGFloat)?
    private var dragStart: NSPoint?
    private var isDragging = false

    var text: String {
        get { field.stringValue }
        set { if field.stringValue != newValue { field.stringValue = newValue } }
    }
    var isDone = false {
        didSet {
            guard isDone != oldValue else { return }
            field.alphaValue = isDone ? 0.5 : 1
            needsDisplay = true
            updateAccessibility()
        }
    }
    /// Под курсором галочку показывает общая кнопка доски.
    var showsCheck = true { didSet { if showsCheck != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    init(id: UUID, board: KanbanBoardView, font: NSFont, ink: NSColor) {
        self.id = id
        self.board = board
        self.ink = ink
        field = KanbanField(font: font, color: ink, board: board)
        super.init(frame: .zero)
        // Плитка с текстом — один слой, а не три.
        wantsLayer = true
        canDrawSubviewsIntoLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        addSubview(field)
        updateAccessibility()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// × и ✓ появляются только под курсором, поэтому VoiceOver получает их действиями поля.
    private func updateAccessibility() {
        field.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: isDone ? "Mark as not done" : "Mark as done") { [weak self] in
                guard let self else { return false }
                board?.toggleDone(id)
                return true
            },
            NSAccessibilityCustomAction(name: "Delete") { [weak self] in
                guard let self else { return false }
                board?.delete(id)
                return true
            }
        ])
    }

    /// Справа шире — место под кнопки, чтобы текст не прыгал по наведению. Ещё 2 pt с каждой
    /// стороны — собственный отступ системного поля.
    private static func fieldWidth(_ width: CGFloat) -> CGFloat { max(width - 34, 20) }

    func height(forWidth width: CGFloat) -> CGFloat {
        let text = text
        if let measured, measured.text == text, measured.width == width { return measured.height }
        let limit = CGRect(x: 0, y: 0, width: Self.fieldWidth(width), height: 100_000)
        let height = max(ceil(field.cell?.cellSize(forBounds: limit).height ?? 0) + 26, 44)
        measured = (text, width, height)
        return height
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        field.frame = CGRect(x: 12, y: 13, width: Self.fieldWidth(newSize.width), height: max(newSize.height - 26, 18))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        ink.faded(isDone ? 0.05 : 0.10).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 13, yRadius: 13).fill()
        if isDone, showsCheck {
            KanbanGlyphButton.drawCheck(in: CGRect(x: bounds.maxX - 25, y: bounds.maxY - 25, width: 22, height: 22), isOn: true, ink: ink)
        }
    }

    override func mouseDown(with event: NSEvent) { dragStart = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let point = event.locationInWindow
        guard isDragging || hypot(point.x - dragStart.x, point.y - dragStart.y) >= 2 else { return }
        isDragging = true
        board?.dragTile(self, with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging { board?.endDrag(self) }
        dragStart = nil
        isDragging = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(KanbanMenuItem("Delete") { [weak self] in
            guard let self else { return }
            board?.delete(id)
        })
        return menu
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}

/// «+» колонки или галочка плитки: клик — по отпусканию.
final class KanbanGlyphButton: NSView {
    enum Glyph { case plus, check }
    private static let doneGreen = NSColor(red: 0.32, green: 0.84, blue: 0.47, alpha: 1)

    var ink = NSColor.white { didSet { needsDisplay = true } }
    var isOn = false { didSet { needsDisplay = true } }
    private let glyph: Glyph
    private let action: () -> Void
    /// Круг под «+»: сообщает доска.
    var isHovering = false { didSet { if isHovering != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    init(glyph: Glyph, action: @escaping () -> Void) {
        self.glyph = glyph
        self.action = action
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(glyph == .plus ? "Add item" : "Done")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func drawCheck(in rect: CGRect, isOn: Bool, ink: NSColor) {
        let box = CGRect(x: rect.midX - 4.5, y: rect.midY - 3.5, width: 9, height: 7)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: box.minX, y: box.midY + 0.7))
        path.line(to: CGPoint(x: box.minX + box.width * 0.36, y: box.maxY))
        path.line(to: CGPoint(x: box.maxX, y: box.minY))
        path.lineWidth = isOn ? 1.9 : 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        (isOn ? doneGreen : ink.faded(0.7)).setStroke()
        path.stroke()
    }

    override func draw(_ dirtyRect: NSRect) {
        switch glyph {
        case .check:
            Self.drawCheck(in: bounds, isOn: isOn, ink: ink)
        case .plus:
            if isHovering {
                ink.faded(0.14).setFill()
                NSBezierPath(ovalIn: bounds).fill()
            }
            drawSymbol("plus", size: 14, weight: .medium, color: ink.faded(0.7), in: bounds)
        }
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
    override func accessibilityPerformPress() -> Bool {
        action()
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}

private func drawSymbol(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: CGRect) {
    let style = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return }
    image.draw(in: CGRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2,
                          width: image.size.width, height: image.size.height))
}

/// Крестик плитки: удаляет только при удержании — пока держат, кольцо заливается красным,
/// отпустили раньше — откатывается. Мягкая защита от случайного удаления.
final class KanbanHoldButton: NSView {
    private static let deleteRed = NSColor(red: 0.95, green: 0.32, blue: 0.32, alpha: 1)
    private static let holdDuration = 0.3

    var ink = NSColor.white { didSet { needsDisplay = true } }
    private(set) var isHolding = false { didSet { needsDisplay = true } }
    private let action: () -> Void
    private let ring = CAShapeLayer()
    private var timer: Timer?
    private var failedTaps = FailedTapCounter()
    private var hint: NSView?

    override var isFlipped: Bool { true }

    init(action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        wantsLayer = true
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: 11, y: 11), radius: 9, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: false)
        ring.path = path
        ring.fillColor = nil
        ring.strokeColor = Self.deleteRed.cgColor
        ring.lineWidth = 1.5
        ring.lineCap = .round
        ring.isHidden = true
        layer?.addSublayer(ring)
        toolTip = "Hold to delete"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Delete")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        drawSymbol("xmark", size: 9, weight: .bold, color: isHolding ? Self.deleteRed : ink.faded(0.7), in: bounds)
    }

    override func mouseDown(with event: NSEvent) {
        isHolding = true
        ring.isHidden = false
        let fill = CABasicAnimation(keyPath: "strokeEnd")
        fill.fromValue = 0
        fill.toValue = 1
        fill.duration = Self.holdDuration
        ring.add(fill, forKey: "hold")
        let timer = Timer(timeInterval: Self.holdDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.failedTaps.reset()
                self.release()
                self.action()
            }
        }
        // Пока кнопка мыши нажата, цикл идёт в режиме отслеживания — обычный таймер в нём стоит.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isHolding, !bounds.insetBy(dx: -10, dy: -10).contains(point) { release() }
    }

    override func mouseUp(with event: NSEvent) {
        guard isHolding else { return }
        release()
        // Отпустили, не дождавшись конца удержания: три раза подряд — подсказать.
        if failedTaps.fail() { showHint() }
    }

    private func release() {
        timer?.invalidate()
        timer = nil
        isHolding = false
        ring.removeAllAnimations()
        ring.isHidden = true
    }

    private func showHint() {
        hint?.removeFromSuperview()
        let label = NSTextField(labelWithString: "Hold to delete")
        label.font = .systemFont(ofSize: 10)
        label.textColor = .labelColor
        label.sizeToFit()
        label.setFrameOrigin(CGPoint(x: 7, y: 2))
        let box = NSVisualEffectView(frame: CGRect(x: frame.minX - label.frame.width - 16, y: frame.minY + 2,
                                                   width: label.frame.width + 14, height: label.frame.height + 4))
        box.material = .popover
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = box.frame.height / 2
        box.layer?.masksToBounds = true
        box.addSubview(label)
        superview?.addSubview(box)
        hint = box
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak box] in box?.removeFromSuperview() }
    }

    override func accessibilityPerformPress() -> Bool {
        action()
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}

/// Плитка под курсором при переносе и линия, куда она встанет.
private final class KanbanGhostView: NSView {
    private let picture = NSImageView()
    private let line = NSView()

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ tile: KanbanTileView, ink: NSColor) {
        if let rep = tile.bitmapImageRepForCachingDisplay(in: tile.bounds) {
            tile.cacheDisplay(in: tile.bounds, to: rep)
            let image = NSImage(size: tile.bounds.size)
            image.addRepresentation(rep)
            picture.image = image
        }
        wantsLayer = true
        picture.frame.size = tile.bounds.size
        picture.wantsLayer = true
        picture.layer?.backgroundColor = ink.faded(0.09).cgColor
        picture.layer?.cornerRadius = 13
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        picture.shadow = shadow
        line.wantsLayer = true
        line.layer?.backgroundColor = ink.faded(0.6).cgColor
        line.layer?.cornerRadius = 1.5
        addSubview(line)
        addSubview(picture)
    }

    func move(to pointer: CGPoint, line lineFrame: CGRect) {
        picture.setFrameOrigin(CGPoint(x: pointer.x - picture.frame.width / 2, y: pointer.y - picture.frame.height / 2))
        line.frame = lineFrame
    }
}
