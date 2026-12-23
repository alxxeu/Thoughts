import AppKit

/// Снег вместо звёзд этой зимой. Временный: после 31 января 2027 пропадает сам, вместе с тогглом
/// в Settings → Appearance. Потом этот файл, `showsSnow` и тоггл можно удалить.
nonisolated extension StarLoop {
    static let snow = snowfall(isSparse: false)
    static let sparseSnow = snowfall(isSparse: true)

    static func isSnowSeason(_ date: Date = .now, timeZone: TimeZone = .current) -> Bool {
        var calendar = Calendar(identifier: .gregorian) // в системе может стоять другой календарь
        calendar.timeZone = timeZone
        guard let end = calendar.date(from: DateComponents(year: 2027, month: 2, day: 1)) else { return false }
        return date < end
    }

    private static func snowfall(isSparse: Bool) -> StarLoop {
        // Мелкая снежинка проходит плитку за ролик один раз, крупная — дважды.
        StarLoop(duration: 32, tiling: .snowfall) { duration in
            let flakes = Snowflake.all(isSparse: isSparse, duration: duration)
            return { context, time in
                context.setLineCap(.round)
                for flake in flakes { flake.draw(in: context, progress: time / duration) }
            }
        }
    }
}

nonisolated private struct Snowflake {
    let x, y, radius, opacity: Double
    /// Сколько плиток пролетает и сколько раз качнётся за ролик — целые, иначе на стыке скачок.
    let falls: Double, swings: Double, blinks: Double
    let sway, swayPhase, blinkPhase: Double
    let angle, spin: Double
    let isDot: Bool

    static func all(isSparse: Bool, duration: Double) -> [Snowflake] {
        let side = Double(StarLoop.side), count = 9, cell = side / Double(count)
        return (0..<count * count).compactMap { index in
            func random(_ step: Double, _ salt: Double) -> Double {
                let value = sin(Double(index) * step + salt) * 43758.5453
                return value - floor(value)
            }
            if isSparse, random(27.1710, 6) > 0.45 { return nil }
            let size = random(91.8270, 4), isDot = size < 0.35
            let falls: Double = size > 0.75 ? 2 : 1
            // У боковых краёв плитки пусто: соседние столбцы сдвинуты и отражены (StarLoopView).
            let x = 12 + (Double(index % count) + random(12.9898, 1)) * cell * (side - 24) / side
            return Snowflake(
                x: x, y: (Double(index / count) + random(78.2330, 2)) * cell,
                radius: isDot ? 0.8 + size * 1.4 : 1.8 + (size - 0.35) * 1.9,
                // Крупные прозрачнее, чтобы не бросались в глаза.
                opacity: isDot ? 0.4 + size * 0.5 : 0.62 - (size - 0.35) * 0.2,
                falls: falls, swings: falls * 2, blinks: 3 + (random(9.3, 2) * 4).rounded(),
                sway: 3 + random(3.7, 8) * 4, swayPhase: random(45.1640, 3) * .pi * 2, blinkPhase: random(33.4560, 5) * .pi * 2,
                // Шестилучевой снежинке для целого оборота хватает поворота на 60°.
                angle: random(7.7, 5), spin: (random(5.1, 9) < 0.5 ? -2 : 2) * .pi / 3,
                isDot: isDot
            )
        }
    }

    func draw(in context: CGContext, progress: Double) {
        let side = Double(StarLoop.side), circle = progress * 2 * .pi
        let x = x + sin(circle * swings + swayPhase) * sway
        let y = (y + side * falls * progress).truncatingRemainder(dividingBy: side)
        let alpha = opacity + sin(circle * blinks + blinkPhase) * 0.1
        context.setStrokeColor(gray: 1, alpha: alpha)
        context.setFillColor(gray: 1, alpha: alpha)
        // Снежинка на нижнем краю плитки уже видна на верхнем.
        for top in [y - side, y, y + side] where top > -8 && top < side + 8 {
            context.saveGState()
            context.translateBy(x: x, y: top)
            if isDot {
                context.fillEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            } else {
                context.rotate(by: angle + spin * progress)
                context.setLineWidth(0.6)
                for _ in 0..<6 {
                    context.rotate(by: .pi / 3)
                    context.move(to: .zero)
                    context.addLine(to: CGPoint(x: radius, y: 0))
                    if radius > 2.2 {
                        let branch = CGPoint(x: radius * 0.77, y: radius * 0.32)
                        context.move(to: CGPoint(x: branch.x, y: -branch.y))
                        context.addLine(to: CGPoint(x: radius * 0.58, y: 0))
                        context.addLine(to: branch)
                    }
                    context.strokePath()
                }
            }
            context.restoreGState()
        }
    }
}
