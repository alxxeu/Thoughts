import SwiftUI

// Кнопки поддержки — только вне App Store: правило 3.1.1 запрещает донаты мимо встроенных
// покупок. В Debug — чтобы видеть вид.
#if DIRECT || DEBUG
/// Страницы поддержки — для About и заметок к версии.
enum SupportLinks {
    static let gitHub = "https://github.com/sponsors/alxxeu"
    static let tribute = "https://web.tribute.tg/d/R4e"
}

/// Первая карточка Hall of Fame: благодарность и кнопки поддержки. Шириной в две карточки —
/// в одну кнопки не помещаются.
private struct SupportCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Thank you to everyone who helps Thoughts grow.\nWant to see your name here?")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            SupportButtons()
        }
        .foregroundStyle(.primary)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: BoardViewModel.minCardSize, maxHeight: .infinity, alignment: .topLeading)
        .background(CardSurfaceBackground())
    }
}

private struct SupportButtons: View {
    var body: some View {
        HStack(spacing: 8) {
            supportButton("GitHub Sponsors", logo: "GitHubHeart", logoColor: Color(red: 0.86, green: 0.38, blue: 0.64), fill: Color(red: 0.14, green: 0.16, blue: 0.18), url: URL(string: SupportLinks.gitHub))
            supportButton("Tribute", logo: "TributeLogo", fill: Color(red: 0, green: 0.48, blue: 1), url: URL(string: SupportLinks.tribute))
        }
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

#endif

/// Settings → About: кнопки поддержки (только вне App Store) и Hall of Fame — имена
/// тех, кто поддержал.
struct ThanksListSection: View {
    /// Hall of Fame отложен, пока имён мало (решение автора). Включить — true; раздел вернётся
    /// в обе версии.
    static let showsNames = false

    struct Supporter {
        let name: String
        /// Когда добавлен, как на карточке: «Dec 22, 2026».
        let date: String
    }

    /// Добавляются вручную при релизе, новые — в конец.
    var supporters: [Supporter] = [
        Supporter(name: "flashback136", date: "Dec 22, 2026")
    ]

    private var font: Font { Font(AppearanceSettings.shared.cardTypography.font as CTFont) }

    var body: some View {
        // Карточки — в заголовке раздела: только он рисуется прямо на фоне настроек, без контейнера.
        if Self.showsNames {
            hallOfFame
        } else {
            #if DIRECT || DEBUG
            Section {
                LabeledContent("Thank you to everyone who helps Thoughts grow.") { SupportButtons() }
            }
            #endif
        }
    }

    private var hallOfFame: some View {
        Section {
        } header: {
            VStack(alignment: .leading, spacing: 18) {
                Text("Hall of Fame")
                    .font(.system(size: 24, weight: .bold))
                    .frame(maxWidth: .infinity)
                let gap = BoardViewModel.cardGap
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: 3), spacing: gap) {
                    #if DIRECT || DEBUG
                    // Карточка поддержки стоит в первой клетке и заходит на вторую, пустую.
                    GeometryReader { cell in
                        SupportCard().frame(width: cell.size.width * 2 + gap)
                    }
                    .frame(height: BoardViewModel.minCardSize)
                    Color.clear.allowsHitTesting(false)
                    #endif
                    // Первым среди имён всегда сам пользователь; вместо даты — за что.
                    ThanksCard(supporter: Supporter(name: "You", date: "for using Thoughts"), tag: ThanksCard.tags[0], font: font)
                    ForEach(Array(supporters.enumerated()), id: \.offset) { index, supporter in
                        ThanksCard(supporter: supporter, tag: ThanksCard.tags[index % ThanksCard.tags.count], font: font)
                    }
                }
                .padding(.horizontal, -10) // вровень с контейнерами разделов выше
            }
            .padding(.top, -10) // ближе к блоку автора, чем обычный раздел
        }
    }
}

/// Звёздное поле за содержимым About: стоит у нижнего края окна и не прокручивается, к верху тает.
struct AboutStarField: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            // В светлой теме белых звёзд не видно.
            if colorScheme == .light { StarFieldCanvas().colorInvert() } else { StarFieldCanvas() }
        }
            .frame(height: 400)
            .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Карточка как на доске — та же подложка, шрифт и отступы, что у CardView, но вместо
/// кружка тега иконка.
private struct ThanksCard: View {
    static let tags: [(icon: Image, color: Color)] = [
        (Image(systemName: "heart.fill"), .red), (Image("TagFlame"), .orange), (Image(systemName: "star.fill"), .yellow),
        (Image("TagLeaf"), .green), (Image("TagDrop"), .blue), (Image(systemName: "moon.fill"), .indigo), (Image("TagFlower"), .purple)
    ]

    let supporter: ThanksListSection.Supporter
    let tag: (icon: Image, color: Color)
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Не цвет текста карточек: белый на светлой теме настроек не прочитать.
            Text(supporter.name)
                .font(font)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Text(supporter.date)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: BoardViewModel.minCardSize, maxHeight: .infinity, alignment: .topLeading)
            .background(CardSurfaceBackground())
            .overlay(alignment: .topTrailing) {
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
