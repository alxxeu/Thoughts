import SwiftUI
import AppKit

/// Таб Appearance в Settings: тема, шрифт и цвет текста карточек, паттерн
/// фона канвы. Сами варианты описаны данными в Customization.swift.
struct AppearanceSettingsTab: View {
    var settings: AppearanceSettings

    /// Список установленных семейств — один раз на открытие таба, а не на
    /// каждый body (NSFontManager отдаёт несколько сотен строк).
    @State private var installedFamilies: [String] = []
    /// Фон, к которому вернёт выключение Translucent: то, что было выбрано до включения.
    @State private var backgroundBeforeBlur = FullScreenBackgroundOption.defaultID

    var body: some View {
        Form {
            Section {
                preview
                    .listRowInsets(EdgeInsets())
            }

            Section {
                Picker("Theme", selection: Binding(
                    get: { settings.colorScheme },
                    set: { settings.colorScheme = $0 }
                )) {
                    ForEach(AppColorScheme.allCases) { scheme in
                        Text(scheme.title).tag(scheme)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Auto follows your Mac's system appearance.")
            }

            // Временно, пропадает вместе со снегом (SnowLoop.swift).
            if StarLoop.isSnowSeason() {
                Section {
                    Toggle(isOn: Binding(
                        get: { settings.showsSnow },
                        set: { settings.showsSnow = $0 }
                    )) {
                        Text("Snow")
                        Text("Snowflakes instead of stars on hidden cards, until the end of January")
                    }
                }
            }

            Section("Cards") {
                // Темы из плагинов: выбор применяет шрифт, цвет и паттерн разом.
                if !ThemeOption.plugins.isEmpty {
                    LabeledContent("Theme Preset") {
                        Menu("Apply\u{2026}") {
                            ForEach(ThemeOption.plugins) { theme in
                                Button(theme.title) { settings.apply(theme) }
                            }
                        }
                        .fixedSize()
                    }
                }

                Picker("Font", selection: Binding(
                    get: { settings.cardFontID },
                    set: { settings.cardFontID = $0 }
                )) {
                    ForEach(CardFontOption.builtIn) { option in
                        Text(option.title).tag(option.id)
                    }
                    if !CardFontOption.plugins.isEmpty {
                        Divider()
                        ForEach(CardFontOption.plugins) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    if !installedFamilies.isEmpty {
                        Divider()
                        ForEach(installedFamilies, id: \.self) { family in
                            Text(family).tag(CardFontOption.family(family).id)
                        }
                    }
                }

                Picker("Text Size", selection: Binding(
                    get: { settings.textSize },
                    set: { settings.textSize = $0 }
                )) {
                    ForEach(CardTextSize.allCases) { size in
                        Text(size.title)
                            .accessibilityLabel(size.accessibilityName)
                            .help(size.accessibilityName)
                            .tag(size)
                    }
                }
                .pickerStyle(.segmented)

                LabeledContent("Text Color") {
                    HStack(spacing: 8) {
                        ForEach(TextColorOption.builtIn + TextColorOption.plugins) { option in
                            colorSwatch(option)
                        }
                        ForEach(settings.recentTextColorIDs.map { TextColorOption.resolve($0) }) { option in
                            colorSwatch(option)
                        }
                        ColorPicker("Custom Color", selection: customColorBinding, supportsOpacity: false)
                            .labelsHidden()
                            .help("Custom Color")
                    }
                }
            }

            Section {
                Picker("Pattern", selection: Binding(
                    get: { settings.canvasPatternID },
                    set: { settings.canvasPatternID = $0 }
                )) {
                    ForEach(CanvasPattern.builtIn) { pattern in
                        Text(pattern.title).tag(pattern.id)
                    }
                    if !CanvasPattern.plugins.isEmpty {
                        Divider()
                        ForEach(CanvasPattern.plugins) { pattern in
                            Text(pattern.title).tag(pattern.id)
                        }
                    }
                }

                if settings.canvasPattern.kind != .none {
                    LabeledContent("Intensity") {
                        Slider(
                            value: Binding(
                                get: { settings.patternOpacity },
                                set: { settings.patternOpacity = $0 }
                            ),
                            in: AppearanceSettings.patternOpacityRange
                        )
                        .frame(maxWidth: 200)
                    }
                }

                Toggle(isOn: Binding(
                    get: { settings.background == .material },
                    set: { isOn in
                        if isOn {
                            backgroundBeforeBlur = settings.backgroundID
                            settings.backgroundID = BackgroundChoice.materialID
                        } else {
                            settings.backgroundID = backgroundBeforeBlur
                        }
                    }
                )) {
                    Text("Translucent mode")
                    Text("Show a softened view of what\u{2019}s behind the window")
                }

                LabeledContent("Background") {
                    HStack(spacing: 8) {
                        // Свои обои — первыми: выбрана — открывает выбор другой картинки,
                        // не выбрана, но есть — выбирает её, нет — открывает выбор.
                        Button {
                            if settings.backgroundID != BackgroundChoice.imageID, BackgroundImageStore.shared.hasImage {
                                settings.backgroundID = BackgroundChoice.imageID
                            } else {
                                settings.chooseBackgroundImage(message: "Choose an image for the background")
                            }
                        } label: {
                            imageSwatch
                        }
                        .buttonStyle(.plain)
                        .help("Your image")
                        .contextMenu {
                            Button("Choose Image\u{2026}") {
                                settings.chooseBackgroundImage(message: "Choose an image for the background")
                            }
                        }
                        ForEach(FullScreenBackgroundOption.builtIn + settings.recentBackgroundIDs.map { FullScreenBackgroundOption.resolve($0) }) { option in
                            swatch(option.color, title: option.title, isSelected: settings.backgroundID == option.id) {
                                settings.backgroundID = option.id
                            }
                        }
                        ColorPicker("Custom Color", selection: backgroundColorBinding, supportsOpacity: false)
                            .labelsHidden()
                            .help("Custom Color")
                    }
                }
            } header: {
                Text("Background")
            } footer: {
                Text("Right-click the image button to choose another picture.")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if installedFamilies.isEmpty {
                installedFamilies = CardFontOption.installedFamilies
            }
        }
    }

    // MARK: - Preview

    /// Мини-канва с одной карточкой — те же CardSurfaceBackground и
    /// CanvasPatternView, что и на настоящей канве, чтобы превью не
    /// расходилось с результатом.
    private var preview: some View {
        let typography = settings.cardTypography
        let font = Font(typography.font as CTFont)
        let color = Color(nsColor: typography.color)

        return ZStack {
            Color(nsColor: .underPageBackgroundColor)
            // Фон по настройке; для Material — то же размытие вживую (файл обоев из
            // песочницы не прочитать, а desktopImageURL после смены обоев отдаёт старый путь).
            if case .material = settings.background {
                PreviewBackdrop()
            } else {
                AppBackgroundView(settings: settings)
            }
            CanvasPatternView(pattern: settings.canvasPattern, opacity: settings.patternOpacity)

            VStack(alignment: .leading, spacing: 6) {
                Text("Scattered ideas")
                    .font(font.bold())
                Text("No folders, no lists \u{2014} just space to think.")
                    .font(font)
            }
            .foregroundStyle(color)
            .padding(16)
            .frame(width: 240, alignment: .topLeading)
            .background(CardSurfaceBackground())
        }
        .frame(height: 170)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    // MARK: - Text color

    private func colorSwatch(_ option: TextColorOption) -> some View {
        swatch(option.color, title: option.title, isSelected: settings.textColorID == option.id) {
            settings.textColorID = option.id
        }
    }

    private func swatch(_ color: NSColor, title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(Color(nsColor: color))
                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
                .frame(width: 16, height: 16)
                .padding(3)
                .overlay(
                    Circle()
                        .stroke(Color.accentColor, lineWidth: 2)
                        .opacity(isSelected ? 1 : 0)
                )
        }
        .buttonStyle(.plain)
        .help(title)
    }

    /// Свои обои: миниатюра картинки, пока её нет — значок фото.
    private var imageSwatch: some View {
        Group {
            if let image = BackgroundImageStore.shared.image {
                let _ = settings.backgroundImageRevision
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.12))
            }
        }
        .frame(width: 16, height: 16)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
        .padding(3)
        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2)
            .opacity(settings.backgroundID == BackgroundChoice.imageID ? 1 : 0))
    }

    private var backgroundColorBinding: Binding<Color> {
        Binding(
            get: {
                if case .color(let option) = settings.background { return Color(nsColor: option.color) }
                return Color(nsColor: FullScreenBackgroundOption.resolve(FullScreenBackgroundOption.defaultID).color)
            },
            set: { settings.pickCustomBackground(NSColor($0)) }
        )
    }

    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: settings.cardTypography.color) },
            set: { settings.pickCustomTextColor(NSColor($0)) }
        )
    }
}

/// Размытие того, что лежит под окном Settings (обои рабочего стола), — как
/// фон главного окна, но без его подталкиваний окна при смене Spaces.
private struct PreviewBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
