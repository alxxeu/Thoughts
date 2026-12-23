import SwiftUI

struct StarFieldOverlayView: View {
    let mode: CardPrivacyMode
    let onTap: () -> Void

    var body: some View {
        ZStack {
            // Настоящий Liquid Glass уже есть на самой карточке под этим
            // оверлеем (см. CardView) — второй слой материала поверх
            // первого делает карточку непрозрачной. Тут только доп.
            // затемнение, без материала. См. CardSurfaceStyle.swift.
            CardSurfaceBackground(usesGlassEffect: false, includesMaterial: false, tintOpacity: 0.2)

            // 3. Анимированное звездное поле с мягкой маской затухания по краям
            // Звёзды — из общего поля холста по положению карточки (см. StarFieldCanvas.origin).
            GeometryReader { proxy in
                StarFieldCanvas(origin: proxy.frame(in: .named("canvas")).origin)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
                .mask {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.black)
                        .padding(10)      // Отступ от края карточки, где начинается затухание
                        .blur(radius: 8)  // Плавный градиент угасания
                }
                .clipShape(RoundedRectangle(cornerRadius: 16)) // Жесткая обрезка по скруглению
            
            // 4. Иконка замка для режима Lock
            if mode == .lock {
                Image(systemName: "lock.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .black.opacity(0.5), radius: 4)
            }
        }
        .contentShape(Rectangle())
        .modifier(DefaultPointerStyleModifier())
        .onTapGesture {
            onTap()
        }
    }
}

/// .pointerStyle доступен только с macOS 15 (минимум приложения — 14).
private struct DefaultPointerStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.pointerStyle(.default)
        } else {
            content
        }
    }
}

/// Звёздное поле: готовый ролик по кругу (StarLoop), кадры листает сама система — приложение
/// на звёздах процессор не тратит. Общее для карточек, Space Lock и About.
struct StarFieldCanvas: NSViewRepresentable {
    /// Положение этого поля на общем холсте (карточка в координатах холста): у соседних карточек
    /// рисунок разный и продолжается на стыках, а при перетаскивании звёзды скользят под
    /// карточкой, как в пустоте.
    var origin: CGPoint = .zero
    /// Редкие звёзды — для Space Lock на весь экран.
    var isSparse = false

    func makeNSView(context: Context) -> StarLoopView { StarLoopView(loop: isSparse ? .sparse : .dense) }
    func updateNSView(_ view: StarLoopView, context: Context) { view.origin = origin }
}

/// Кадры ролика: квадратная плитка, которой замощено поле. Рисуется один раз за запуск, в фоне.
/// Кадр — только прозрачность (белые звёзды): пустые места система сжимает, весь ролик — несколько МБ.
nonisolated struct StarLoop {
    static let duration = 12.0
    static let fps = 24
    private static let cell = 40

    private static let cells = 12
    static let side = cells * cell

    static let dense = StarLoop(isSparse: false)
    static let sparse = StarLoop(isSparse: true)

    /// Плитки можно поворачивать (на весь экран иначе виден повтор узора): у краёв звёзд нет.
    let isTurnable: Bool
    let frames: Task<[CGImage], Never>

    private init(isSparse: Bool) {
        isTurnable = isSparse
        frames = Task.detached(priority: .userInitiated) {
            let stars = Self.stars(isSparse: isSparse)
            return (0..<Int(Self.duration) * Self.fps).compactMap { Self.frame(stars, time: Double($0) / Double(Self.fps)) }
        }
    }

    nonisolated private struct Star {
        let x, y, size, opacity: Double
        let xTurn, yTurn, twinkleTurn: Double
        let xPhase, yPhase, twinklePhase: Double
    }

    /// Целое число качаний за ролик — последний кадр переходит в первый без скачка.
    static func looped(_ speed: Double) -> Double {
        max(1, (speed * duration / (2 * .pi)).rounded()) * 2 * .pi / duration
    }

    /// По звезде на клетку 40×40 pt, редкие — примерно в каждой третьей и не у края плитки.
    private static func stars(isSparse: Bool) -> [Star] {
        (0..<cells * cells).compactMap { index in
            let i = Double(index)
            func random(_ step: Double, _ salt: Double) -> Double {
                let value = sin(i * step + salt) * 43758.5453
                return value - floor(value)
            }
            let x = random(12.9898, 1), y = random(78.2330, 2)
            let left = (Double(index % cells) + x) * Double(cell), top = (Double(index / cells) + y) * Double(cell)
            let inner = 10...Double(side) - 10
            if isSparse, random(27.1710, 6) > 0.35 || !inner.contains(left) || !inner.contains(top) { return nil }
            let speed = 0.3 + random(45.1640, 3) * 0.5
            return Star(
                x: left, y: top, size: 1 + random(91.8270, 4), opacity: 0.35 + y * 0.45,
                xTurn: looped(speed * 1.2), yTurn: looped(speed * 1.8), twinkleTurn: looped(speed * 2.5),
                xPhase: y * 10, yPhase: x * 10, twinklePhase: random(33.4560, 5) * .pi * 2
            )
        }
    }

    private static func frame(_ stars: [Star], time: Double) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: side * 2, height: side * 2, bitsPerComponent: 8, bytesPerRow: side * 2,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else { return nil }
        context.scaleBy(x: 2, y: 2)
        let tile = Double(side)
        for star in stars {
            let x = star.x + cos(time * star.xTurn + star.xPhase) * 4
            let y = star.y + sin(time * star.yTurn + star.yPhase) * 7
            context.setFillColor(gray: 1, alpha: max(0.15, min(0.95, star.opacity + sin(time * star.twinkleTurn + star.twinklePhase) * 0.25)))
            // Звезда у края плитки видна и с другой стороны — узор без шва.
            for dx in [-tile, 0, tile] where x + dx > -2 && x + dx < tile {
                for dy in [-tile, 0, tile] where y + dy > -2 && y + dy < tile {
                    context.fillEllipse(in: CGRect(x: x + dx, y: y + dy, width: star.size, height: star.size))
                }
            }
        }
        return context.makeImage()
    }
}

final class StarLoopView: NSView {
    var origin = CGPoint.zero { didSet { if origin != oldValue { needsLayout = true } } }

    private let loop: StarLoop
    private var frames: [CGImage] = []
    private var tiles: [CALayer] = []
    private var observers: [NSObjectProtocol] = []

    init(loop: StarLoop) {
        self.loop = loop
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.play() }
            })
        }
        Task { [weak self] in
            let frames = await loop.frames.value
            self?.frames = frames
            self?.play()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override var isFlipped: Bool { true }
    /// Клики — карточке под звёздами.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let side = CGFloat(StarLoop.side)
        let columns = Int(ceil(bounds.width / side)) + 1, rows = Int(ceil(bounds.height / side)) + 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if tiles.count != columns * rows {
            tiles.forEach { $0.removeFromSuperlayer() }
            tiles = (0..<columns * rows).map { _ in
                let tile = CALayer()
                tile.bounds.size = CGSize(width: side, height: side)
                layer?.addSublayer(tile)
                return tile
            }
            play()
        }
        let x = floor(origin.x / side) * side - origin.x, y = floor(origin.y / side) * side - origin.y
        for (index, tile) in tiles.enumerated() {
            let column = index % columns, row = index / columns
            tile.position = CGPoint(x: x + (CGFloat(column) + 0.5) * side, y: y + (CGFloat(row) + 0.5) * side)
            if loop.isTurnable {
                // Соседи повёрнуты по-разному, каждый второй ряд ещё и отражён.
                let turn = CATransform3DMakeRotation(CGFloat((column + row) % 4) * .pi / 2, 0, 0, 1)
                tile.transform = row % 2 == 0 ? turn : CATransform3DScale(turn, -1, 1, 1)
            }
        }
        CATransaction.commit()
    }

    /// 24 кадра в секунду, а когда работают в другом приложении — 12: каждый второй кадр того же
    /// ролика. Начало у всех общее, поэтому плитки идут в ногу, а смена частоты не видна.
    private func play() {
        guard !frames.isEmpty else { return }
        let step = NSApp.isActive ? 1 : 2
        let fps = Float(StarLoop.fps / step)
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = stride(from: 0, to: frames.count, by: step).map { frames[$0] }
        animation.calculationMode = .discrete
        animation.duration = StarLoop.duration
        animation.repeatCount = .infinity
        animation.beginTime = 1
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        tiles.forEach { $0.add(animation, forKey: "stars") }
    }
}
