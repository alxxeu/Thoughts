#if DIRECT || DEBUG
import SwiftUI

/// Первая карточка Hall of Fame: благодарность и кнопки поддержки. Шириной в две карточки —
/// в одну кнопки не помещаются.
private struct SupportCard: View {
    private static let sponsorsURL = URL(string: "https://github.com/sponsors/alxxeu")
    private static let tributeURL = URL(string: "https://web.tribute.tg/d/R4e")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Thank you to everyone who helps Thoughts grow.\nWant to see your name here?")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                supportButton("GitHub Sponsors", logo: "GitHubHeart", logoColor: Color(red: 0.86, green: 0.38, blue: 0.64), fill: Color(red: 0.14, green: 0.16, blue: 0.18), url: Self.sponsorsURL)
                supportButton("Tribute", logo: "TributeLogo", fill: Color(red: 0, green: 0.48, blue: 1), url: Self.tributeURL)
            }
        }
        .foregroundStyle(.primary)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: BoardViewModel.minCardSize, maxHeight: .infinity, alignment: .topLeading)
        .background(CardSurfaceBackground())
    }

    /// Кнопка в цветах сервиса, с его логотипом (Support.xcassets — в сборку для App Store не входит).
    @ViewBuilder
    private func supportButton(_ title: String, logo: String, logoColor: Color = .white, fill: Color, url: URL?) -> some View {
        if let url {
            Link(destination: url) {
                HStack(spacing: 6) {
                    Image(logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 14)
                        .foregroundStyle(logoColor)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize()
                }
            }
            .buttonStyle(SupportButtonStyle(fill: fill))
        }
    }
}

private struct SupportButtonStyle: ButtonStyle {
    let fill: Color
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(fill, in: .capsule)
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .brightness(configuration.isPressed ? -0.08 : (isHovering ? 0.06 : 0))
            .contentShape(.capsule)
            .onHover { isHovering = $0 }
    }
}

/// Settings → About, только вне App Store (правило 3.1.1 запрещает донаты мимо встроенных
/// покупок): карточки с именами тех, кто поддержал. В Debug — чтобы видеть вид.
struct ThanksListSection: View {
    struct Supporter {
        let name: String
        /// Когда добавлен, как на карточке: «Dec 22, 2026».
        let date: String
    }

    /// Добавляются вручную при релизе, новые — в конец.
    var supporters: [Supporter] = []

    private var font: Font { Font(AppearanceSettings.shared.cardTypography.font as CTFont) }

    var body: some View {
        // Карточки — в заголовке раздела: только он рисуется прямо на фоне настроек, без контейнера.
        Section {
        } header: {
            VStack(alignment: .leading, spacing: 18) {
                Text("Hall of Fame")
                    .font(.system(size: 24, weight: .bold))
                    .frame(maxWidth: .infinity)
                Grid(horizontalSpacing: BoardViewModel.cardGap, verticalSpacing: BoardViewModel.cardGap) {
                    GridRow {
                        SupportCard().gridCellColumns(2)
                        card(0)
                    }
                    // Второй ряд есть всегда, пусть и пустой: по нему Grid делит ширину на три равные колонки.
                    ForEach(Array(stride(from: 1, through: max(supporters.count, 1), by: 3)), id: \.self) { first in
                        GridRow {
                            ForEach(first..<first + 3, id: \.self) { card($0) }
                        }
                    }
                }
                .padding(.horizontal, -10) // вровень с контейнерами разделов выше
            }
            .background {
                // До краёв окна; .primary, а не белый: в светлой теме белых звёзд не видно.
                StarFieldCanvas(color: .primary)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                    .padding(.horizontal, -30)
                    .padding(.vertical, -20)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.top, -10) // ближе к блоку автора, чем обычный раздел
        }
    }

    /// Имена по порядку, за последним — место для следующего, дальше пусто.
    @ViewBuilder
    private func card(_ index: Int) -> some View {
        if index < supporters.count {
            ThanksCard(supporter: supporters[index], tag: ThanksCard.tags[index % ThanksCard.tags.count], font: font)
        } else if index == supporters.count {
            ThanksCard(supporter: nil, tag: nil, font: font)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
        }
    }
}

/// Карточка как на доске — та же подложка, шрифт и отступы, что у CardView, но вместо
/// кружка тега иконка. Без имени — место для следующего.
private struct ThanksCard: View {
    static let tags: [(icon: Image, color: Color)] = [
        (Image(systemName: "heart.fill"), .red), (Image("TagFlame"), .orange), (Image(systemName: "star.fill"), .yellow),
        (Image("TagLeaf"), .green), (Image("TagDrop"), .blue), (Image(systemName: "moon.fill"), .indigo), (Image("TagFlower"), .purple)
    ]

    let supporter: ThanksListSection.Supporter?
    let tag: (icon: Image, color: Color)?
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Не цвет текста карточек: белый на светлой теме настроек не прочитать.
            Text(supporter?.name ?? "Your name here")
                .font(font)
                .foregroundStyle(supporter == nil ? .secondary : .primary)
                .lineLimit(2)
            if let supporter {
                Spacer(minLength: 0)
                Text(supporter.date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: BoardViewModel.minCardSize, maxHeight: .infinity, alignment: .topLeading)
            .background(CardSurfaceBackground())
            .overlay(alignment: .topTrailing) {
                if let tag {
                    tag.icon
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(tag.color)
                        .frame(width: 13, height: 13)
                        .frame(width: 16, height: 16)
                        .padding(7)
                        .accessibilityHidden(true)
                }
            }
    }
}
#endif
