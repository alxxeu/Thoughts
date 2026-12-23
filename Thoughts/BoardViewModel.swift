import AppKit
import LocalAuthentication
import SwiftUI

enum EdgeHint: Equatable {
    enum Edge { case top, left, right, bottom }
    enum Corner { case topLeft, topRight, bottomLeft, bottomRight }

    case edge(Edge, CGRect)
    case corner(Corner, CGRect)
}

@Observable
final class BoardViewModel {
    var workspaces: [Workspace] = []
    var activeSlot: Int = 1
    private var cardsByWorkspace: [Int: [Card]] = [:]

    let securitySettings = SecuritySettings.shared
    let appearanceSettings = AppearanceSettings.shared
    let desktopOverlay = DesktopOverlaySettings.shared

    /// Слоты защищённых (Workspace.isProtected == true) Space, прошедшие
    /// аутентификацию в ЭТОЙ сессии. Runtime-only, никогда не персистится:
    /// при старте приложения всегда пусто, поэтому любой защищённый Space
    /// стартует заблокированным. Отдельно от Workspace.isProtected —
    /// именно поэтому после успешной разблокировки Space "числится как
    /// имеющий блокировку", но при этом сейчас открыт.
    private var unlockedProtectedSlots: Set<Int> = []
    private var idleLockTasks: [Int: Task<Void, Never>] = [:]

    /// Карточки, созданные агентами (и What’s new), которые ещё не были
    /// "активированы" явным кликом — см. CardView. Runtime-only, как
    /// unlockedProtectedSlots выше: не персистится и не переживает
    /// перезапуск приложения, но это ОК — постоянная подсветка нужна
    /// только для ориентации в текущей сессии.
    var aiHighlightedCardIDs: Set<UUID> = []

    var isActiveSpaceLocked: Bool {
        isSpaceLockEnforced
            && (activeWorkspace?.isProtected ?? false)
            && !unlockedProtectedSlots.contains(activeSlot)
    }

    /// Работает ли Space Lock на этом Mac. С синком iCloud — всегда: защищённый
    /// Space мог прийти с другого Mac раньше, чем его passcode доехал через
    /// iCloud Keychain (или на этом Mac passcode вообще не включали), и он
    /// не должен открыться ни на мгновение без проверки (fail-closed).
    /// Синк выключился сам, без владельца, — замки остаются (keepsLocks).
    var isSpaceLockEnforced: Bool {
        securitySettings.isPasscodeEnabled || CloudSyncSettings.shared.isEnabled || CloudSyncSettings.shared.keepsLocks
    }

    /// Есть защищённые Spaces, а passcode на этом Mac не включён: снять замок или задать
    /// новый код можно, только подтвердив, что это владелец.
    var needsOwnerForLocks: Bool {
        isSpaceLockEnforced && !securitySettings.isPasscodeEnabled && workspaces.contains(where: \.isProtected)
    }

    var cards: [Card] {
        get { cardsByWorkspace[activeSlot] ?? [] }
        set { cardsByWorkspace[activeSlot] = newValue }
    }

    var activeWorkspace: Workspace? {
        workspaces.first { $0.slot == activeSlot }
    }

    var activeWorkspaceName: String {
        activeWorkspace?.name ?? Workspace.defaultName(forSlot: activeSlot)
    }

    private let store: BoardStore
    private var saveTask: Task<Void, Never>?
    /// См. BoardChangeTracker. Не наблюдается: это служебное состояние, не UI.
    @ObservationIgnored private var changeTracker: BoardChangeTracker!
    /// Изменения после каждого сохранения — сюда подписывается синк с iCloud.
    @ObservationIgnored var onLocalChanges: ((BoardChangeSet) -> Void)?

    static let cardSizeStep: CGFloat = 60
    /// Зазор между стыкующимися карточками — тот же, что использует
    /// placementPreview при стековке. Обе величины обязаны идти из одной
    /// константы: card-size формула size(k) = k*cardSizeStep - cardGap
    /// устроена так, что любые две стыкующиеся карточки (k1 и k2 тайлов)
    /// с этим зазором между ними в сумме дают ровно size(k1+k2) — то есть
    /// колонка из нескольких карточек всегда идеально совпадает по краю
    /// с одной карточкой такой же суммарной "тайловости", как у нативных
    /// виджетов macOS (medium = 2 tile + 1 gap, а не просто 2 tile).
    static let cardGap: CGFloat = 16
    static let minCardSize: CGFloat = 2 * cardSizeStep - cardGap
    static let canvasSidePadding: CGFloat = 24
    static let topCreationLimit: CGFloat = 40
    static let maxWorkspaceNameLength = 30

    /// Верхняя граница специально для Desktop Overlay — окно там растянуто
    /// на весь экран вплоть до самого верха (см. ContentView), и без
    /// отдельной, большей границы карточки могли бы создаваться/лежать
    /// вплотную к верхнему краю экрана (и под вырезом камеры). Ориентир —
    /// уровень, на котором обычно сидят системные виджеты рабочего стола:
    /// высота строки меню (или выреза) плюс отступ.
    static var desktopOverlayTopInset: CGFloat {
        screenTopInset + 50
    }

    /// Что занято сверху экрана: вырез камеры или строка меню — что больше.
    /// Раньше брали только вырез: на Маках без него это 0, и плашка Space с
    /// карточками в Desktop Overlay уезжали под строку меню. Строку меню даёт
    /// разница между полным экраном и его видимой частью (0, если меню
    /// скрывается автоматически).
    static var screenTopInset: CGFloat {
        guard let screen = NSScreen.main else { return 0 }
        return max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
    }

    /// Своё хранилище и архив передают только тесты.
    init(store: BoardStore = .shared, archive: CardArchive = CardArchive()) {
        self.store = store
        self.archive = archive
        let loaded = store.load()
        workspaces = loaded.workspaces
        cardsByWorkspace = Self.normalizedZOrder(loaded.cardsByWorkspace)
        changeTracker = BoardChangeTracker(workspaces: workspaces, cardsByWorkspace: cardsByWorkspace)
        reindexSpotlight()
    }

    /// Z-порядок держится на Card.raisedAt (см. комментарий там). У карточек,
    /// сохранённых до его появления, raisedAt неизвестен — выдаём им
    /// возрастающие "старые" значения по нынешнему порядку в массиве, чтобы
    /// ничего визуально не переставилось, и сортируем.
    static func normalizedZOrder(_ cardsByWorkspace: [Int: [Card]]) -> [Int: [Card]] {
        cardsByWorkspace.mapValues { cards in
            for (index, card) in cards.enumerated() where card.raisedAt == Card.unknownDate {
                card.raisedAt = Card.unknownDate.addingTimeInterval(Double(index + 1))
            }
            return sortedByZOrder(cards)
        }
    }

    static func sortedByZOrder(_ cards: [Card]) -> [Card] {
        // enumerated — стабильная сортировка при равных raisedAt.
        cards.enumerated()
            .sorted { ($0.element.raisedAt, $0.offset) < ($1.element.raisedAt, $1.offset) }
            .map(\.element)
    }

    static func snap(_ value: CGFloat) -> CGFloat {
        let tiles = max(2, ((value + cardGap) / cardSizeStep).rounded())
        return tiles * cardSizeStep - cardGap
    }

    func switchWorkspace(to slot: Int) {
        // Переключение между Spaces больше не трогает лок-состояние —
        // каждый Space независим: незащищённые остаются как есть,
        // защищённые сохраняют своё locked/unlocked ровно таким, каким его
        // оставили в прошлый раз (или каким его успел сделать idle-таймер
        // в фоне, пока Space не был активен).
        let clamped = min(9, max(1, slot))
        // Иначе зажатый хоткей (авто-повтор клавиши) на уже активном Space
        // непрерывно перезапускает переход/анимацию на то же самое место.
        guard clamped != activeSlot else { return }
        activeSlot = clamped
    }

    /// Соседний Space по кругу: после 9 — 1, перед 1 — 9.
    static func neighbourSlot(of slot: Int, step: Int) -> Int {
        ((slot - 1 + step) % 9 + 9) % 9 + 1
    }

    /// Карточки любого Space (для обзора Spaces по ⌥Tab).
    func cards(inSlot slot: Int) -> [Card] {
        cardsByWorkspace[slot] ?? []
    }

    /// Заперт ли Space сейчас — как isActiveSpaceLocked, но для любого слота.
    func isLocked(slot: Int) -> Bool {
        isSpaceLockEnforced
            && (workspaces.first { $0.slot == slot }?.isProtected ?? false)
            && !unlockedProtectedSlots.contains(slot)
    }

    /// Прятать ли текст карточки в Settings → Archive: сама приватная или её Space сейчас заперт.
    /// У прежней версии карточки агента смотрим и на саму карточку: её могли запереть позже.
    func isHidden(_ item: ArchivedCard) -> Bool {
        if item.record.privacyMode != CardPrivacyMode.none.rawValue || isLocked(slot: item.slot) { return true }
        guard let id = item.originalID, let live = locateCard(id: id) else { return false }
        return live.card.privacyMode != .none || isLocked(slot: live.workspace.slot)
    }

    /// Задан passcode, есть защищённый Space или карточка с Lock: включать и выключать синк
    /// может только владелец — синк меняет passcode и уносит карточки в iCloud.
    var hasLocks: Bool {
        securitySettings.isPasscodeEnabled || workspaces.contains(where: \.isProtected)
            || cardsByWorkspace.values.joined().contains { $0.privacyMode == .lock }
    }

    // MARK: - Space Lock

    /// Разблокировывает текущий активный Space и запускает его idle-таймер
    /// (если Auto-Lock не выключен). Вызывается из SpaceLockOverlayView
    /// после успешного прохождения выбранного способа разблокировки.
    /// Workspace.isProtected при этом НЕ меняется — Space по-прежнему
    /// "числится" защищённым, просто сейчас открыт.
    func unlockActiveSpace() {
        unlockedProtectedSlots.insert(activeSlot)
        scheduleIdleLock(for: activeSlot)
    }

    /// Cmd+L — включает защиту для текущего Space (если ещё не включена) и
    /// сразу блокирует его. No-op, если мастер-переключатель Space Lock
    /// выключен в Security-настройках, или Space уже и так заблокирован
    /// (повторное нажатие на lock screen не должно ничего запускать заново).
    func lockActiveSpaceManually() {
        guard securitySettings.isPasscodeEnabled, !isActiveSpaceLocked else { return }
        setSpaceProtected(true, slot: activeSlot)
    }

    /// Включает/выключает защиту для произвольного (не обязательно
    /// активного) Space — используется списком переключателей в Security
    /// Settings (замена прежнему Cmd+Shift+L). Включение сразу блокирует
    /// Space; выключение сразу открывает его без аутентификации, так как
    /// сам доступ к этому списку в Settings уже требует, чтобы активный
    /// Space не был заблокирован (см. SettingsView).
    func setSpaceProtected(_ isProtected: Bool, slot: Int) {
        guard let index = workspaces.firstIndex(where: { $0.slot == slot }) else { return }
        workspaces[index].isProtected = isProtected
        relock(slot: slot)
        saveImmediately()
    }

    /// Единая точка входа для сброса idle-таймера — вызывается из
    /// централизованного NSEvent-монитора в AppDelegate на любое
    /// взаимодействие пользователя (клик, драг, ввод текста, скролл,
    /// движение мыши и т.д.), а не из отдельных компонентов. Сбрасывает
    /// таймер только активного Space — с другими Space пользователь
    /// физически не может взаимодействовать, пока они не выбраны.
    func recordInteraction() {
        scheduleIdleHide()
        guard unlockedProtectedSlots.contains(activeSlot) else { return }
        scheduleIdleLock(for: activeSlot)
    }

    /// Раскрытые карточки Spoiler/Lock (сообщает CardView) — прячутся по тому же времени бездействия.
    @ObservationIgnored private(set) var revealedCardIDs: Set<UUID> = []
    @ObservationIgnored private var idleHideTask: Task<Void, Never>?

    func setRevealed(_ isRevealed: Bool, cardID: UUID) {
        if isRevealed { revealedCardIDs.insert(cardID) } else { revealedCardIDs.remove(cardID) }
        scheduleIdleHide()
    }

    private func scheduleIdleHide() {
        idleHideTask?.cancel()
        idleHideTask = nil
        guard !revealedCardIDs.isEmpty, securitySettings.autoLockInterval != .never else { return }
        let interval = securitySettings.autoLockInterval.rawValue
        idleHideTask = Task {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            NotificationCenter.default.post(name: .hideRevealedCards, object: nil)
        }
    }

    /// Новое время Auto-Lock — сразу и для Spaces, которые уже открыты.
    func setAutoLockInterval(_ interval: AutoLockInterval) {
        securitySettings.autoLockInterval = interval
        for slot in unlockedProtectedSlots { scheduleIdleLock(for: slot) }
        scheduleIdleHide()
    }

    /// Не создаёт нового таймера на каждое взаимодействие — переиспользует
    /// тот же паттерн, что и scheduleDebouncedSave: отменить предыдущий
    /// Task и поставить новый. У каждого разблокированного защищённого
    /// Space — свой собственный такой Task, поэтому auto-lock срабатывает
    /// независимо для каждого, даже пока пользователь работает в другом.
    private func scheduleIdleLock(for slot: Int) {
        idleLockTasks[slot]?.cancel()
        idleLockTasks[slot] = nil

        guard securitySettings.autoLockInterval != .never else { return }

        let interval = securitySettings.autoLockInterval.rawValue
        idleLockTasks[slot] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.relock(slot: slot)
        }
    }

    /// Mac уснул или заблокирован: таймер во сне мог бы не сработать. Режим
    /// «Only when use ⌘L» не трогаем — там пользователь запирает сам.
    func lockAwaySpaces() {
        NotificationCenter.default.post(name: .hideRevealedCards, object: nil)
        guard securitySettings.autoLockInterval != .never else { return }
        for slot in unlockedProtectedSlots { relock(slot: slot) }
    }

    private func relock(slot: Int) {
        idleLockTasks[slot]?.cancel()
        idleLockTasks[slot] = nil
        unlockedProtectedSlots.remove(slot)
        if slot == activeSlot {
            // Нельзя оставлять активный NSTextView под lock overlay —
            // снимаем фокус тем же способом, что уже используется при
            // клике по пустому холсту в ContentView.
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }


    func renameWorkspace(slot: Int, to name: String) {
        guard let index = workspaces.firstIndex(where: { $0.slot == slot }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(trimmed.prefix(Self.maxWorkspaceNameLength))
        workspaces[index].name = limited.isEmpty ? Workspace.defaultName(forSlot: slot) : limited
        saveImmediately()
    }

    @discardableResult
    func addCard(at origin: CGPoint, size: CGSize, slot: Int? = nil, text: String = "", isAIGenerated: Bool = false) -> Card {
        let snapped = CGSize(width: Self.snap(size.width), height: Self.snap(size.height))
        let card = Card(position: origin, size: snapped, text: text)
        card.isAIGenerated = isAIGenerated
        cardsByWorkspace[slot ?? activeSlot, default: []].append(card)
        saveImmediately()
        return card
    }

    /// Последний известный размер канвы (обновляет ContentView) — нужен
    /// Quick Capture, который добавляет карточку, пока само окно может быть
    /// скрыто/свёрнуто. Не наблюдается: ни одна View от него не зависит.
    @ObservationIgnored var lastCanvasSize: CGSize = .zero

    static let quickCaptureCardSize = CGSize(width: snap(224), height: snap(164))

    /// Карточка из панели Quick Capture — в первое свободное место
    /// активного Space. Пишет и в заблокированный Space: панель только
    /// добавляет, ничего из его содержимого не показывая.
    @discardableResult
    func addQuickCaptureCard(text: String, slot: Int? = nil) -> Card {
        let targetSlot = slot ?? activeSlot
        let size = Self.quickCaptureCardSize
        // Чек-листы — в стандартный `- [ ] `, как при наборе в карточке.
        return addCard(at: freeOrigin(size: size, slot: targetSlot), size: size, slot: targetSlot,
                       text: MarkdownFormatting.standardizingTaskMarkers(text, atLineStart: true))
    }

    /// Первое свободное место в Space — для карточек, которые появляются не из-под курсора.
    private func freeOrigin(size: CGSize, slot: Int, excluding card: Card? = nil) -> CGPoint {
        let topInset = desktopOverlay.isEnabled ? Self.desktopOverlayTopInset : Self.topCreationLimit
        let canvasSize = lastCanvasSize == .zero
            ? (NSScreen.main?.visibleFrame.size ?? CGSize(width: 900, height: 600))
            : lastCanvasSize
        let others = cards(inSlot: slot).filter { $0.id != card?.id }
        return Self.firstFreeOrigin(size: size, among: others, canvasSize: canvasSize, topInset: topInset)
    }

    // MARK: - Правки агентов (см. AgentTools)

    /// Размер — от шаблона (CardTemplate): агент доску не видит и выбрать его не может.
    @discardableResult
    func addAgentCard(text: String, slot: Int) -> Card {
        let size = CardTemplate.matching(text).size
        let card = addCard(at: freeOrigin(size: size, slot: slot), size: size, slot: slot, text: text, isAIGenerated: true)
        aiHighlightedCardIDs.insert(card.id)
        return card
    }

    /// Прежний текст — в архив копией с новым id: сама карточка остаётся на доске. Размер
    /// выбрал пользователь, его не трогаем — кроме канбана, который в него не влезает.
    func replaceText(of card: Card, with text: String, slot: Int) {
        guard card.text != text else { return }
        var previous = CardRecord(card, slot: slot)
        previous.id = UUID()
        archive.add([previous.makeCard()], slot: slot, originalID: card.id)
        card.text = text
        if card.size.width < KanbanBoard.minimumCardWidth(for: text) {
            card.size = CardTemplate.matching(text).size
            card.position = freeOrigin(size: card.size, slot: slot, excluding: card)
        }
        saveImmediately()
    }

    /// Канбану добавили колонку, и он уже не помещается: карточка растёт вправо, а у края канвы
    /// сдвигается влево. Обратно не сужается — размер выбирает пользователь.
    func widenToFitBoard(_ card: Card, canvasSize: CGSize, topInset: CGFloat = topCreationLimit) {
        let width = KanbanBoard.minimumCardWidth(for: card.text)
        guard card.size.width < width else { return }
        card.size.width = width
        card.position = Self.clampedPosition(card.position, size: card.size, canvasSize: canvasSize, topInset: topInset)
    }

    func moveCard(_ card: Card, from: Int, to: Int) {
        card.position = freeOrigin(size: card.size, slot: to)
        card.raisedAt = Date()
        cardsByWorkspace[from]?.removeAll { $0.id == card.id }
        cardsByWorkspace[to, default: []].append(card)
        saveImmediately()
    }

    /// Обходит канву рядами сверху-вниз, слева-направо с шагом
    /// cardSizeStep и возвращает первое место, где карточка не касается
    /// соседних ближе, чем на cardGap. Если места нет — каскадом от центра.
    static func firstFreeOrigin(size: CGSize, among cards: [Card], canvasSize: CGSize, topInset: CGFloat) -> CGPoint {
        let pad = canvasSidePadding
        let occupied = cards.map { CGRect(origin: $0.position, size: $0.size).insetBy(dx: -cardGap, dy: -cardGap) }

        var y = topInset
        while y + size.height <= canvasSize.height - pad {
            var x = pad
            while x + size.width <= canvasSize.width - pad {
                let candidate = CGRect(x: x, y: y, width: size.width, height: size.height)
                if !occupied.contains(where: { $0.intersects(candidate) }) {
                    return candidate.origin
                }
                x += cardSizeStep
            }
            y += cardSizeStep
        }

        let cascade = CGFloat(cards.count % 8) * 20
        let centered = CGPoint(
            x: (canvasSize.width - size.width) / 2 + cascade,
            y: (canvasSize.height - size.height) / 2 + cascade
        )
        return clampedPosition(centered, size: size, canvasSize: canvasSize, topInset: topInset)
    }

    /// Архив удалённых карточек (30 дней) — см. CardArchive.
    @ObservationIgnored let archive: CardArchive

    /// `toArchive: false` — служебное удаление (например, карточка курса при «Назад» в онбординге).
    /// `slot` nil — активный Space.
    func deleteCard(_ card: Card, slot: Int? = nil, toArchive: Bool = true) {
        let slot = slot ?? activeSlot
        if toArchive { archive.add([card], slot: slot) }
        // Явная анимация: переход исчезновения у CardView короткий, без неё он терялся при любой задержке кадра.
        withAnimation(.easeOut(duration: 0.18)) {
            cardsByWorkspace[slot]?.removeAll { $0.id == card.id }
        }
        saveImmediately()
    }

    /// Tidy Cards — детерминированная построчная упаковка ("shelf
    /// packing"), без какого-либо AI: геометрия с наложениями — плохая
    /// задача для языковой модели, а сетка карточек и так уже квантована
    /// шагом cardSizeStep/cardGap, так что тут просто раскладка по рядам.
    /// Порядок — по текущей позиции (сверху-вниз, слева-направо), а не по
    /// порядку создания, чтобы не перемешивать то, что уже осмысленно
    /// разложено по строкам.
    private enum TidyQuadrant { case topLeft, topRight, bottomLeft, bottomRight }

    private struct ShelfLayout {
        var positions: [UUID: CGPoint]
        var boundingSize: CGSize
    }

    /// Чистый расчёт построчной упаковки ("shelf packing") — без мутации
    /// карточек, только позиции + итоговая занимаемая площадь. Начинает
    /// от anchor и разрастается вдоль строки в сторону growRight/строк
    /// вниз в сторону growDown — так один и тот же алгоритм обслуживает
    /// все 4 угла: для "исходящих от центра" углов growRight/growDown =
    /// false значит расти влево/вверх, а не вправо/вниз. Вынесено из
    /// мутирующей версии, чтобы можно было прогнать несколько вариантов
    /// maxRowExtent и выбрать самый компактный — см. bestShelfLayout.
    private func computeShelfLayout(
        _ cardsToPack: [Card],
        anchor: CGPoint,
        growRight: Bool,
        growDown: Bool,
        maxRowExtent: CGFloat,
        gap: CGFloat
    ) -> ShelfLayout {
        var positions: [UUID: CGPoint] = [:]
        var alongAxis: CGFloat = 0
        var acrossAxis: CGFloat = 0
        var rowExtent: CGFloat = 0
        var maxAlongUsed: CGFloat = 0

        for card in cardsToPack {
            if alongAxis > 0, alongAxis + card.size.width > maxRowExtent {
                acrossAxis += rowExtent + gap
                alongAxis = 0
                rowExtent = 0
            }

            let x = growRight ? anchor.x + alongAxis : anchor.x - alongAxis - card.size.width
            let y = growDown ? anchor.y + acrossAxis : anchor.y - acrossAxis - card.size.height
            positions[card.id] = CGPoint(x: x, y: y)

            alongAxis += card.size.width + gap
            rowExtent = max(rowExtent, card.size.height)
            maxAlongUsed = max(maxAlongUsed, alongAxis - gap)
        }

        // "along" — всегда горизонтальная протяжённость (по ширине
        // карточек в ряду), "across" — всегда вертикальная (по высоте
        // рядов), независимо от направления growRight/growDown: они
        // только меняют знак смещения, не то, какая ось за что отвечает.
        return ShelfLayout(positions: positions, boundingSize: CGSize(width: maxAlongUsed, height: acrossAxis + rowExtent))
    }

    /// Подбирает ширину ряда, дающую минимальную занимаемую площадь для
    /// данного (уже упорядоченного) набора карточек — не полноценный 2D
    /// bin packing, а перебор кандидатов: кумулятивная ширина после
    /// каждой карточки. Между двумя соседними кандидатами поведение
    /// переноса строк не меняется, так что это полный набор различимых
    /// вариантов для этого порядка карточек, а не выборка наугад. Именно
    /// это заменяет прежний единственный фиксированный maxRowExtent
    /// (обычно ~половина ширины канвы), из-за которого крупные карточки
    /// успевали растянуть один ряд в широкую полосу до первого переноса.
    /// maxColumnExtent — высотный бюджет угла (симметричный maxRowExtent
    /// по вертикали). Без него минимизация площади математически
    /// предпочитает узкую высокую колонку квадратному блоку (для
    /// одинаковых по размеру карточек колонка занимает МЕНЬШУЮ площадь,
    /// чем сетка — меньше "потерь" по периметру), а такая колонка ничем
    /// не ограничена по высоте и может вырасти за пределы своей половины
    /// канвы, наложившись на карточки соседнего угла.
    private func bestShelfLayout(
        _ cardsToPack: [Card],
        anchor: CGPoint,
        growRight: Bool,
        growDown: Bool,
        maxRowExtent: CGFloat,
        maxColumnExtent: CGFloat,
        gap: CGFloat
    ) -> ShelfLayout {
        guard !cardsToPack.isEmpty else {
            return ShelfLayout(positions: [:], boundingSize: .zero)
        }

        var cumulative: CGFloat = 0
        var candidates: Set<CGFloat> = [maxRowExtent]
        for card in cardsToPack {
            cumulative += card.size.width + gap
            candidates.insert(min(cumulative - gap, maxRowExtent))
        }

        var best: ShelfLayout?
        for width in candidates {
            let layout = computeShelfLayout(cardsToPack, anchor: anchor, growRight: growRight, growDown: growDown, maxRowExtent: width, gap: gap)
            // Кандидат учитывается, только если физически помещается в
            // свою половину канвы по ОБЕИМ осям — иначе "самый компактный
            // по площади" вариант может быть слишком высоким.
            guard layout.boundingSize.height <= maxColumnExtent else { continue }
            let area = layout.boundingSize.width * layout.boundingSize.height
            if best == nil || area < best!.boundingSize.width * best!.boundingSize.height {
                best = layout
            }
        }
        // Ни один кандидат не уложился по высоте (крайний случай — очень
        // много крупных карточек в одном углу) — фолбэк на прежнее
        // поведение "во всю ширину", не хуже, чем было раньше.
        return best ?? computeShelfLayout(cardsToPack, anchor: anchor, growRight: growRight, growDown: growDown, maxRowExtent: maxRowExtent, gap: gap)
    }

    /// Tidy Cards — детерминированная раскладка, без какого-либо AI
    /// (геометрия с наложениями — плохая задача для языковой модели, а
    /// сетка карточек и так уже квантована шагом cardSizeStep/cardGap).
    /// Карточки делятся на 4 группы по тому, в какой четверти канвы
    /// сейчас находится их центр (относительно центра канвы), и каждая
    /// группа стягивается к СВОЕМУ углу — а не все карточки в один общий
    /// поток от верхнего левого угла, из-за чего при широком окне всё
    /// раньше укладывалось в один длинный верхний ряд.
    func tidyCards(canvasSize: CGSize, topInset: CGFloat = topCreationLimit) {
        guard !cards.isEmpty else { return }

        let pad = Self.canvasSidePadding
        let gap = Self.cardGap
        let centerX = canvasSize.width / 2
        let centerY = (topInset + canvasSize.height) / 2
        let halfWidth = max(Self.minCardSize, centerX - pad)
        let halfHeight = max(Self.minCardSize, (canvasSize.height - topInset) / 2 - pad)

        func quadrant(forCenter point: CGPoint) -> TidyQuadrant {
            switch (point.x < centerX, point.y < centerY) {
            case (true, true): return .topLeft
            case (false, true): return .topRight
            case (true, false): return .bottomLeft
            case (false, false): return .bottomRight
            }
        }

        func center(of card: Card) -> CGPoint {
            CGPoint(x: card.position.x + card.size.width / 2, y: card.position.y + card.size.height / 2)
        }

        // Шаг 1: у каждой карточки по умолчанию "родной" угол — тот же,
        // что и раньше, по её текущему положению относительно центра.
        var assignedQuadrant: [UUID: TidyQuadrant] = [:]
        for card in cards {
            assignedQuadrant[card.id] = quadrant(forCenter: center(of: card))
        }

        // Шаг 2: карточки с ОДИНАКОВЫМ тегом (если их 2+) ВСЕГДА стягиваются
        // в один угол — тот, где их и так сейчас больше всего (реальное
        // "скопление" тега). При ничьей по количеству явного скопления нет,
        // но угол всё равно нужен один — берём угол, в который попадает
        // центроид (средняя точка) всех карточек этого тега, а не оставляем
        // их разбросанными по своим родным углам.
        let taggedGroups = Dictionary(grouping: cards.filter { $0.tagColor != nil }) { $0.tagColor! }
        for (_, groupCards) in taggedGroups where groupCards.count > 1 {
            var counts: [TidyQuadrant: Int] = [:]
            for card in groupCards {
                counts[assignedQuadrant[card.id]!, default: 0] += 1
            }
            let maxCount = counts.values.max() ?? 0
            let winners = counts.filter { $0.value == maxCount }.map(\.key)

            let dominant: TidyQuadrant
            if winners.count == 1, let onlyWinner = winners.first {
                dominant = onlyWinner
            } else {
                let centers = groupCards.map(center(of:))
                let avgCenter = CGPoint(
                    x: centers.map(\.x).reduce(0, +) / CGFloat(centers.count),
                    y: centers.map(\.y).reduce(0, +) / CGFloat(centers.count)
                )
                dominant = quadrant(forCenter: avgCenter)
            }

            for card in groupCards {
                assignedQuadrant[card.id] = dominant
            }
        }

        // Внутри угла — сначала группируем по тегу (чтобы одинаковые
        // оказались физически рядом), внутри тега — обычный reading order.
        // Внутри тега — по убыванию площади: крупные карточки заполняют
        // угол первыми (то есть ближе к самому углу), а не вперемешку по
        // случайному исходному положению — так масштаб карточек сам
        // формирует что-то вроде masonry-раскладки, а не однородный ряд.
        func tidyOrder(_ a: Card, _ b: Card) -> Bool {
            let aTag = a.tagColor?.rawValue ?? ""
            let bTag = b.tagColor?.rawValue ?? ""
            if aTag != bTag { return aTag < bTag }
            return (a.size.width * a.size.height) > (b.size.width * b.size.height)
        }

        var groups: [TidyQuadrant: [Card]] = [:]
        for card in cards {
            groups[assignedQuadrant[card.id]!, default: []].append(card)
        }

        let corners: [(quadrant: TidyQuadrant, anchor: CGPoint, growRight: Bool, growDown: Bool)] = [
            (.topLeft, CGPoint(x: pad, y: topInset), true, true),
            (.topRight, CGPoint(x: canvasSize.width - pad, y: topInset), false, true),
            (.bottomLeft, CGPoint(x: pad, y: canvasSize.height - pad), true, false),
            (.bottomRight, CGPoint(x: canvasSize.width - pad, y: canvasSize.height - pad), false, false)
        ]

        for corner in corners {
            let sorted = (groups[corner.quadrant] ?? []).sorted(by: tidyOrder)
            // Ровные прямоугольники: размеры карточек угла выравниваются до упаковки.
            let sizes = TidyGeometry.normalizedSizes(sorted.map { TidyGeometry.Item(id: $0.id, size: $0.size) })
            for card in sorted { if let size = sizes[card.id] { card.size = size } }
            let layout = bestShelfLayout(
                sorted, anchor: corner.anchor, growRight: corner.growRight, growDown: corner.growDown,
                maxRowExtent: halfWidth, maxColumnExtent: halfHeight, gap: gap
            )
            for card in sorted {
                if let position = layout.positions[card.id] {
                    card.position = position
                }
            }
        }

        saveImmediately()
    }

    /// File → Clear Space, после подтверждения в алерте (см. ContentView).
    /// Необратимо — сама эта функция ничего не спрашивает, вызывающая
    /// сторона обязана получить согласие пользователя заранее.
    func clearActiveSpace() {
        guard !isActiveSpaceLocked else { return }
        archive.add(cards, slot: activeSlot)
        withAnimation(.easeOut(duration: 0.18)) { cards = [] }
        saveImmediately()
    }

    /// Возвращает карточку из архива в её Space. Новый id: у удалённой карточки на других
    /// Mac может остаться запись об удалении, и синк снова убрал бы вернувшуюся.
    func restoreFromArchive(_ id: UUID) {
        guard var record = archive.take(id) else { return }
        record.id = UUID()
        let card = record.makeCard()
        card.raisedAt = Date()
        cardsByWorkspace[record.workspaceSlot, default: []].append(card)
        saveImmediately()
    }

    func bringToFront(_ card: Card) {
        // No-op, если карточка уже последняя (то есть уже наверху) — вызовы
        // на каждый тик клика/драга не должны гонять лишнюю мутацию массива
        // с broadcast на весь ForEach, если z-порядок и так не меняется.
        guard let index = cards.firstIndex(where: { $0.id == card.id }), index != cards.count - 1 else { return }
        card.raisedAt = Date()
        var current = cards
        current.append(current.remove(at: index))
        cards = current
    }

    func saveImmediately() {
        persist(reindex: true)
    }

    /// Для чистого перемещения/ресайза карточки (drag-end/resize-end) —
    /// текст, приватность и имя Space не менялись, так что Spotlight-индекс
    /// не может стать неактуальным и полную переиндексацию всех Spaces
    /// запускать не нужно.
    func saveGeometry() {
        persist(reindex: false)
    }

    func scheduleDebouncedSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }
            self.persist(reindex: true)
        }
    }

    // MARK: - Snapshot (бэкап, импорт, синк)

    func makeSnapshot() -> BoardSnapshot {
        BoardSnapshot(
            workspaces: workspaces.map { WorkspaceRecord($0) },
            cards: cardsByWorkspace.flatMap { slot, cards in cards.map { CardRecord($0, slot: slot) } }
        )
    }

    /// Импорт бэкапа: `replacing` — доска становится ровно такой, как в
    /// бэкапе; иначе бэкап сливается с текущими данными (BoardMerger).
    /// Перед вызовом нужна страховочная копия (AutomaticBackups) — это
    /// делает BackupCoordinator.
    func applyImported(_ snapshot: BoardSnapshot, replacing: Bool) {
        let result = replacing ? snapshot : BoardMerger.merge(local: makeSnapshot(), incoming: snapshot)
        replaceBoard(with: result)
        saveImmediately()
    }

    /// Пересобирает доску из снимка. Карточки с уже существующими ID
    /// обновляются на месте — их CardView не пересоздаются, открытый
    /// редактор не теряет состояние.
    private func replaceBoard(with snapshot: BoardSnapshot) {
        let existingCards = Dictionary(
            cardsByWorkspace.values.flatMap { $0 }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var newCards: [Int: [Card]] = [:]
        for record in snapshot.cards {
            let card: Card
            if let existing = existingCards[record.id] {
                record.apply(to: existing)
                card = existing
            } else {
                card = record.makeCard()
            }
            newCards[record.workspaceSlot, default: []].append(card)
        }

        let recordsBySlot = Dictionary(snapshot.workspaces.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        workspaces = workspaces.map { workspace in
            guard let record = recordsBySlot[workspace.slot] else { return workspace }
            var updated = workspace
            updated.name = record.name
            updated.isProtected = record.isProtected
            updated.modifiedAt = record.modifiedAt
            return updated
        }
        cardsByWorkspace = newCards.mapValues { Self.sortedByZOrder($0) }
    }

    // MARK: - Remote changes (iCloud)

    /// Карточка, в которой сейчас текстовый курсор (выставляет ContentView).
    /// Удалённая правка её текста откладывается до ухода фокуса — иначе
    /// текст менялся бы прямо под курсором.
    var editingCardID: UUID? {
        didSet {
            guard let previous = oldValue, previous != editingCardID,
                  let deferred = deferredRemoteContent.removeValue(forKey: previous) else { return }
            applyRemote(cards: [deferred], deletedCardIDs: [], workspaces: [])
        }
    }
    @ObservationIgnored private var deferredRemoteContent: [UUID: CardRecord] = [:]

    /// Пусто ли на этом Mac — для первого включения синка: пустую доску
    /// можно просто заполнить из iCloud, ничего не спрашивая.
    var isBoardEmpty: Bool {
        cardsByWorkspace.values.allSatisfy(\.isEmpty)
            && workspaces.allSatisfy { $0.name == Workspace.defaultName(forSlot: $0.slot) && !$0.isProtected }
    }

    /// Правки, пришедшие из iCloud. Каждая карточка сливается с локальной
    /// по группам полей (BoardMerger) — локальные несинхронизированные
    /// правки не теряются. Результат сохраняется на диск, но не считается
    /// локальным изменением (трекер принимает его как уже синхронизированный),
    /// иначе он тут же ушёл бы обратно в iCloud.
    /// - Parameter keepLocks: первое включение синка — замки обеих досок остаются (BoardMerger).
    func applyRemote(cards incoming: [CardRecord], deletedCardIDs: Set<UUID>, workspaces incomingWorkspaces: [WorkspaceRecord],
                     keepLocks: Bool = false) {
        guard !incoming.isEmpty || !deletedCardIDs.isEmpty || !incomingWorkspaces.isEmpty else { return }
        // Сначала — несохранённые локальные правки (отложенное сохранение
        // текста): они должны получить свои *ModifiedAt и уйти в очередь
        // до слияния, а не потеряться под удалённой версией.
        flushPendingSave()

        var located: [UUID: (card: Card, slot: Int)] = [:]
        for (slot, cards) in cardsByWorkspace {
            for card in cards { located[card.id] = (card, slot) }
        }

        var accepted: [(card: Card, slot: Int)] = []
        // Замок оставлен вопреки более новой версии — его нужно вернуть и в iCloud.
        var keptLocks = BoardChangeSet()
        var protectedSlots = Set(workspaces.filter(\.isProtected).map(\.slot))
        if keepLocks { protectedSlots.formUnion(incomingWorkspaces.filter(\.isProtected).map(\.slot)) }
        var touchedSlots = Set<Int>()

        for remote in incoming {
            guard let (card, slot) = located[remote.id] else {
                let card = remote.makeCard()
                cardsByWorkspace[remote.workspaceSlot, default: []].append(card)
                touchedSlots.insert(remote.workspaceSlot)
                accepted.append((card, remote.workspaceSlot))
                continue
            }

            let local = CardRecord(card, slot: slot)
            var merged = BoardMerger.merge(local, remote, keepLocks: keepLocks)
            if keepLocks { merged = BoardMerger.keepingSlot(of: local, in: merged, protectedSlots: protectedSlots) }
            if merged.metaModifiedAt > max(local.metaModifiedAt, remote.metaModifiedAt) { keptLocks.savedCards.insert(card.id) }
            if card.id == editingCardID,
               merged.text != local.text {
                deferredRemoteContent[card.id] = remote
                merged.text = local.text
                merged.contentModifiedAt = local.contentModifiedAt
            }

            if merged != local {
                merged.apply(to: card)
                if merged.workspaceSlot != slot {
                    cardsByWorkspace[slot]?.removeAll { $0.id == card.id }
                    cardsByWorkspace[merged.workspaceSlot, default: []].append(card)
                    touchedSlots.insert(slot)
                }
                touchedSlots.insert(merged.workspaceSlot)
            }
            accepted.append((card, merged.workspaceSlot))
        }

        for id in deletedCardIDs {
            guard let (_, slot) = located[id] else { continue }
            cardsByWorkspace[slot]?.removeAll { $0.id == id }
            aiHighlightedCardIDs.remove(id)
            deferredRemoteContent[id] = nil
        }

        var acceptedWorkspaces: [Workspace] = []
        if !incomingWorkspaces.isEmpty {
            var updated = workspaces
            for remote in incomingWorkspaces {
                guard let index = updated.firstIndex(where: { $0.slot == remote.slot }) else { continue }
                let merged = BoardMerger.merge(WorkspaceRecord(updated[index]), remote, keepProtection: keepLocks)
                if merged.modifiedAt > max(updated[index].modifiedAt, remote.modifiedAt) { keptLocks.savedWorkspaces.insert(remote.slot) }
                updated[index].name = merged.name
                updated[index].isProtected = merged.isProtected
                updated[index].modifiedAt = merged.modifiedAt
                acceptedWorkspaces.append(updated[index])
            }
            if updated != workspaces {
                workspaces = updated
            }
        }

        for slot in touchedSlots {
            cardsByWorkspace[slot] = Self.sortedByZOrder(cardsByWorkspace[slot] ?? [])
        }

        store.save(workspaces: workspaces, cardsByWorkspace: cardsByWorkspace)
        reindexSpotlight()
        changeTracker.accept(cards: accepted, deletedCards: deletedCardIDs, workspaces: acceptedWorkspaces)
        if !keptLocks.isEmpty { onLocalChanges?(keptLocks) }
    }

    /// "Use iCloud" при первом включении синка: доска становится ровно
    /// такой, как в iCloud, и считается уже синхронизированной.
    func replaceWithRemote(_ snapshot: BoardSnapshot) {
        saveTask?.cancel()
        saveTask = nil
        deferredRemoteContent = [:]
        replaceBoard(with: snapshot)
        store.save(workspaces: workspaces, cardsByWorkspace: cardsByWorkspace)
        reindexSpotlight()
        changeTracker.rebaseline(workspaces: workspaces, cardsByWorkspace: cardsByWorkspace)
    }

    /// Досохраняет отложенное (debounced) сохранение прямо сейчас.
    func flushPendingSave() {
        guard saveTask != nil else { return }
        persist(reindex: true)
    }

    /// Единственная точка записи доски на диск. Перед записью трекер
    /// проставляет *ModifiedAt изменившимся карточкам/Spaces, после —
    /// изменения уходят подписчику (синку с iCloud).
    private func persist(reindex: Bool) {
        saveTask?.cancel()
        saveTask = nil

        var stampedWorkspaces = workspaces
        let changes = changeTracker.stamp(workspaces: &stampedWorkspaces, cardsByWorkspace: cardsByWorkspace)
        // Присваиваем, только если Space реально изменился: иначе каждое
        // сохранение дёргало бы всех наблюдателей workspaces (меню Spaces).
        if !changes.savedWorkspaces.isEmpty {
            workspaces = stampedWorkspaces
        }

        store.save(workspaces: workspaces, cardsByWorkspace: cardsByWorkspace)
        if reindex {
            reindexSpotlight()
        }
        if !changes.isEmpty {
            onLocalChanges?(changes)
        }
    }

    private func reindexSpotlight() {
        guard !DemoMode.isActive, store === BoardStore.shared else { return }
        // Space Lock — как и per-card Spoiler/Lock — не должен утекать через
        // системный поиск: карточки любого Space с isProtected == true
        // целиком исключаются из индекса, независимо от того, разблокирован
        // ли этот Space прямо сейчас в текущей сессии (unlockedProtectedSlots
        // — это только runtime-состояние UI, не сигнал "больше не приватно").
        let snapshots = workspaces.filter { !$0.isProtected }.flatMap { workspace in
            (cardsByWorkspace[workspace.slot] ?? []).map {
                SpotlightCardSnapshot(
                    id: $0.id,
                    text: $0.text,
                    privacyMode: $0.privacyMode,
                    workspaceName: workspace.name
                )
            }
        }
        SpotlightIndexer.reindexAll(snapshots)
    }

    /// Находит карточку и её спэйс по идентификатору, полученному из
    /// Spotlight-активности.
    func locateCard(id: UUID) -> (workspace: Workspace, card: Card)? {
        for workspace in workspaces {
            if let card = (cardsByWorkspace[workspace.slot] ?? []).first(where: { $0.id == id }) {
                return (workspace, card)
            }
        }
        return nil
    }

    /// Переключает на спэйс с искомой карточкой и просит её подсветиться.
    /// Небольшая задержка — чтобы CardView для нужного спэйса успел
    /// подписаться на уведомление после переключения (по аналогии с
    /// задержкой перед FocusNewCard для только что созданных карточек).
    func focusOnCard(id: UUID) {
        guard let located = locateCard(id: id) else { return }
        switchWorkspace(to: located.workspace.slot)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(name: .highlightCard, object: id)
        }
    }

    /// - Parameter reason: дописывается системой к "Thoughts wants to …" в
    ///   диалоге Touch ID/пароля Mac — поэтому с маленькой буквы и без точки.
    func authenticateWithTouchID(reason: String = "unlock this card", completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) ||
           context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                DispatchQueue.main.async {
                    completion(success)
                }
            }
        } else {
            // Touch ID/device-password недоступны — НЕ считаем это успехом.
            // Passcode остаётся основным и всегда рабочим путём разблокировки;
            // здесь fail-closed, а не fail-open.
            DispatchQueue.main.async {
                completion(false)
            }
        }
    }
}

extension BoardViewModel {
    /// Размер карточки в Focus Mode: от размера канвы (крупнее прежней фиксированной 640×480),
    /// один и тот же для любой карточки — `card.size` не меняется, фокус только переопределяет
    /// отображение.
    static func focusSize(canvasSize: CGSize, topInset: CGFloat = topCreationLimit) -> CGSize {
        let maxWidth = max(canvasSize.width - canvasSidePadding * 2, 1)
        let maxHeight = max(canvasSize.height - topInset - canvasSidePadding, 1)
        return CGSize(
            width: min(max(canvasSize.width * 0.62, 640), 900, maxWidth),
            height: min(max(canvasSize.height * 0.70, 480), 700, maxHeight)
        )
    }

    /// Верхний левый угол сфокусированной карточки: по центру области под плашкой.
    /// При канве меньше самой карточки зажимаем по тем же границам, что и обычные карточки.
    static func focusOrigin(canvasSize: CGSize, topInset: CGFloat = topCreationLimit) -> CGPoint {
        let size = focusSize(canvasSize: canvasSize, topInset: topInset)
        let availableHeight = canvasSize.height - topInset
        return CGPoint(
            x: max(canvasSidePadding, (canvasSize.width - size.width) / 2),
            y: max(topInset, topInset + (availableHeight - size.height) / 2)
        )
    }

    static func placementPreview(
        movingId: UUID,
        movingPosition: CGPoint,
        movingSize: CGSize,
        others: [Card],
        canvasSize: CGSize,
        topInset: CGFloat = topCreationLimit
    ) -> CGPoint? {
        let gap = cardGap
        let activationDistance: CGFloat = 45
        let pad = canvasSidePadding
        let top = topInset
        let cardW = movingSize.width
        let cardH = movingSize.height

        var best: (distance: CGFloat, point: CGPoint)?

        func consider(_ x: CGFloat, _ y: CGFloat) {
            let distance = hypot(movingPosition.x - x, movingPosition.y - y)
            guard distance <= activationDistance else { return }
            if best == nil || distance < best!.distance {
                best = (distance, CGPoint(x: x, y: y))
            }
        }

        for other in others where other.id != movingId {
            let oPos = other.position
            let oSize = other.size

            let rightX = oPos.x + oSize.width + gap
            for y in [oPos.y, oPos.y + oSize.height - cardH] {
                if rightX + cardW <= canvasSize.width - pad,
                   y >= top,
                   y + cardH <= canvasSize.height - pad {
                    consider(rightX, y)
                }
            }

            let leftX = oPos.x - cardW - gap
            for y in [oPos.y, oPos.y + oSize.height - cardH] {
                if leftX >= pad,
                   y >= top,
                   y + cardH <= canvasSize.height - pad {
                    consider(leftX, y)
                }
            }

            let bottomY = oPos.y + oSize.height + gap
            for x in [oPos.x, oPos.x + oSize.width - cardW] {
                if x >= pad,
                   x + cardW <= canvasSize.width - pad,
                   bottomY + cardH <= canvasSize.height - pad {
                    consider(x, bottomY)
                }
            }

            let topY = oPos.y - cardH - gap
            for x in [oPos.x, oPos.x + oSize.width - cardW] {
                if x >= pad,
                   x + cardW <= canvasSize.width - pad,
                   topY >= top {
                    consider(x, topY)
                }
            }
        }

        return best?.point
    }

    static func edgeHints(
        movingPosition: CGPoint,
        movingSize: CGSize,
        canvasSize: CGSize,
        topInset: CGFloat = topCreationLimit
    ) -> [EdgeHint] {
        let pad = canvasSidePadding
        let top = topInset
        let lineThreshold: CGFloat = 35
        let cornerZone: CGFloat = 120
        let armLength: CGFloat = 60

        let distTop = movingPosition.y - top
        let distLeft = movingPosition.x - pad
        let distRight = canvasSize.width - pad - movingPosition.x - movingSize.width
        let distBottom = canvasSize.height - pad - movingPosition.y - movingSize.height

        struct CornerCandidate {
            let corner: EdgeHint.Corner
            let score: CGFloat
        }

        var candidates: [CornerCandidate] = []
        if distTop <= cornerZone && distLeft <= cornerZone {
            candidates.append(.init(corner: .topLeft, score: distTop + distLeft))
        }
        if distTop <= cornerZone && distRight <= cornerZone {
            candidates.append(.init(corner: .topRight, score: distTop + distRight))
        }
        if distBottom <= cornerZone && distLeft <= cornerZone {
            candidates.append(.init(corner: .bottomLeft, score: distBottom + distLeft))
        }
        if distBottom <= cornerZone && distRight <= cornerZone {
            candidates.append(.init(corner: .bottomRight, score: distBottom + distRight))
        }

        if let best = candidates.min(by: { $0.score < $1.score }) {
            let frame: CGRect
            switch best.corner {
            case .topLeft:
                frame = CGRect(x: pad, y: top, width: armLength, height: armLength)
            case .topRight:
                frame = CGRect(x: canvasSize.width - pad - armLength, y: top, width: armLength, height: armLength)
            case .bottomLeft:
                frame = CGRect(x: pad, y: canvasSize.height - pad - armLength, width: armLength, height: armLength)
            case .bottomRight:
                frame = CGRect(x: canvasSize.width - pad - armLength, y: canvasSize.height - pad - armLength, width: armLength, height: armLength)
            }
            return [.corner(best.corner, frame)]
        }

        var hints: [EdgeHint] = []
        if distTop <= lineThreshold {
            hints.append(.edge(.top, CGRect(x: movingPosition.x, y: top, width: movingSize.width, height: 3)))
        }
        if distBottom <= lineThreshold {
            hints.append(.edge(.bottom, CGRect(x: movingPosition.x, y: canvasSize.height - pad, width: movingSize.width, height: 3)))
        }
        if distLeft <= lineThreshold {
            hints.append(.edge(.left, CGRect(x: pad, y: movingPosition.y, width: 3, height: movingSize.height)))
        }
        if distRight <= lineThreshold {
            hints.append(.edge(.right, CGRect(x: canvasSize.width - pad, y: movingPosition.y, width: 3, height: movingSize.height)))
        }
        return hints
    }

    static func snappedToEdges(
        position: CGPoint,
        size: CGSize,
        canvasSize: CGSize,
        topInset: CGFloat = topCreationLimit
    ) -> CGPoint {
        let pad = canvasSidePadding
        let top = topInset
        let snapThreshold: CGFloat = 30

        var x = position.x
        var y = position.y

        let distToLeft = x - pad
        let distToRight = canvasSize.width - pad - x - size.width
        let distToTop = y - top
        let distToBottom = canvasSize.height - pad - y - size.height

        if distToLeft < snapThreshold {
            x = pad
        } else if distToRight < snapThreshold {
            x = canvasSize.width - pad - size.width
        }

        if distToTop < snapThreshold {
            y = top
        } else if distToBottom < snapThreshold {
            y = canvasSize.height - pad - size.height
        }

        return CGPoint(x: x, y: y)
    }

    /// Не даёт точке/карточке (с size — .zero для точки без размера, как в
    /// жесте создания новой карточки) выйти за пределы канвы. Раньше было
    /// реализовано трижды по-разному: ContentView.adaptivePosition (только
    /// верхняя граница — для уже сохранённой позиции при показе),
    /// CardView.moveGesture (обе границы — во время драга) и
    /// ContentView.clamped (обе границы, без учёта размера — для точки
    /// драга создания). Здесь — одна функция с обеими границами и size,
    /// которая покрывает все три случая (size: .zero эквивалентен старому
    /// clamped).
    /// «Окно» в Space на экране 3 онбординга: пока задано, новая карточка
    /// создаётся и двигается только внутри (координаты канвы).
    static var onboardingSandbox: CGRect?

    /// Рамка карточки, зажатая в «окно» онбординга (если оно есть).
    static func clampedToSandbox(_ frame: CGRect) -> CGRect {
        guard let box = onboardingSandbox else { return frame }
        let size = CGSize(width: min(frame.width, box.width), height: min(frame.height, box.height))
        let x = min(max(frame.minX, box.minX), box.maxX - size.width)
        let y = min(max(frame.minY, box.minY), box.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    static func clampedPosition(_ point: CGPoint, size: CGSize, canvasSize: CGSize, topInset: CGFloat = topCreationLimit) -> CGPoint {
        let pad = canvasSidePadding
        let top = topInset
        let maxX = max(pad, canvasSize.width - pad - size.width)
        let maxY = max(top, canvasSize.height - pad - size.height)

        return CGPoint(
            x: min(maxX, max(pad, point.x)),
            y: min(maxY, max(top, point.y))
        )
    }
}
