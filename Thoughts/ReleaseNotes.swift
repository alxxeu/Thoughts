import SwiftUI

/// Что нового по версиям — Settings → About → Release Notes. При каждом
/// релизе новая версия добавляется В НАЧАЛО списка `all`.
struct ReleaseNote: Identifiable {
    struct Section: Identifiable {
        let title: String
        let items: [String]
        /// Обычным текстом, без маркеров списка.
        var isPlain = false
        var id: String { title }
    }

    let version: String
    let sections: [Section]
    /// Короткая версия для карточки What’s new — канбан-доской: колонка на раздел,
    /// плитка на пункт (простой текст, без Markdown). nil — карточка-текст.
    var board: [Section]? = nil
    /// Карточка What’s new появляется под Spoiler.
    var isUnderSpoiler = false
    var id: String { version }
}

enum ReleaseNotes {
    static let surveyURL = "https://forms.gle/pqE6YdoqaB8SZjZKA"

    /// Поздравление с праздниками — цитатой в самом верху, на двух языках, как опрос в 1.6.
    /// Просьба о поддержке — только вне App Store (правило 3.1.1).
    private static let holidays17: ReleaseNote.Section = {
        var english = "**Happy New Year and happy holidays!** Thoughts 1.7 is a big release to close the year. Thank you for spending it with Thoughts. I wish you warm holidays and plenty of good ideas."
        var russian = "**С Новым годом и праздниками!** Thoughts 1.7 \u{2014} крупный релиз под конец года. Спасибо, что провели его вместе с Thoughts. Желаю вам тёплых праздников и много хороших идей."
        #if DIRECT
        english += " If you\u{2019}d like to give me a New Year\u{2019}s gift, you can support my work here: [GitHub Sponsors](\(SupportLinks.gitHub)) or [Tribute](\(SupportLinks.tribute))."
        russian += " Если хотите сделать мне новогодний подарок, поддержать меня можно здесь: [GitHub Sponsors](\(SupportLinks.gitHub)) или [Tribute](\(SupportLinks.tribute))."
        #endif
        return .init(title: "Note", items: [english, russian])
    }()

    static let all: [ReleaseNote] = [
        ReleaseNote(version: "1.7", sections: [
            holidays17,
            .init(title: "Snowfall!", items: [
                "We\u{2019}ve added a little holiday to your Spoiler and Lock cards. You can bring the stars back in Settings \u{2192} Appearance, but remember: the snow only lasts until the end of January."
            ], isPlain: true),
            .init(title: "New", items: [
                "**Agents** \u{2014} connect Claude, Cursor or any other agent that supports MCP. It can read, create, edit, move and archive your cards. Turn it on in Settings \u{2192} Agents; each new agent asks for your permission first.",
                "Agents never see protected Spaces or cards with Spoiler or Lock, and the previous version of an edited card waits in the Archive."
            ]),
            .init(title: "Improved", items: [
                "**Faster and lighter** \u{2014} Spaces with kanban boards open about three times faster, and starry Spoiler and Lock cards use almost no CPU.",
                "**Stronger locks** \u{2014} protected Spaces lock and revealed Spoiler and Lock cards hide as soon as your Mac sleeps or its screen locks, unless Auto-Lock is set to \u{2318}L only. Every five wrong passcodes in a row add a pause.",
                "Thoughts asks for Touch ID or your Mac password before a change that could weaken your locks: replacing locked cards from a backup, turning iCloud sync on or off, restoring or deleting hidden cards in the Archive.",
                "A link that leads to a file or another app asks before it opens.",
                "On your desktop, the Space pill is translucent until you point at it.",
                "The Settings sidebar has a lighter look."
            ]),
            .init(title: "Changed", items: [
                "**Ask AI is gone**, together with API keys and Apple Intelligence. Your own agent now does this job. API keys saved on this Mac are removed.",
                "Automatic safety copies, made before an import or the first iCloud sync, are now kept for up to 30 days."
            ]),
            .init(title: "Fixed", items: [
                "The Archive no longer shows the text of cards from locked Spaces.",
                "Renaming a Space or changing a tag on another Mac no longer removes a lock.",
                "Damaged or oversized backups and unusual text no longer crash or freeze the app.",
                "A kanban board no longer spills out of a narrow card when you add columns."
            ])
        ], isUnderSpoiler: true), // под снегом
        ReleaseNote(version: "1.6", sections: [
            // Опрос — цитатой в самом верху, на двух языках: остальная заметка на английском.
            .init(title: "Note", items: [
                "**Help us make Thoughts better for you.** We\u{2019}d love to hear how Thoughts works for you and what we should improve next. It\u{2019}s four short questions, in English or Russian. [Take the survey](\(surveyURL))",
                "**Помогите нам сделать Thoughts удобнее для вас.** Расскажите, как вам работается в Thoughts и что нам стоит улучшить дальше. Всего четыре коротких вопроса, на русском или английском. [Пройти опрос](\(surveyURL))"
            ]),
            .init(title: "New", items: [
                "**Cards on every desktop** \u{2014} in On your desktop mode your cards stay on the wallpaper when you switch to another desktop."
            ]),
            .init(title: "Improved", items: [
                "The Settings sidebar no longer collapses, and its items are larger.",
                "The pattern Intensity slider shows only when a pattern is on.",
                "The first iCloud sync of a large board is much faster and no longer freezes the app.",
                "Changing the Space Lock passcode is safer: if saving fails, the old passcode stays."
            ]),
            .init(title: "Fixed", items: [
                "Minor improvements and bug fixes."
            ])
        ]),
        ReleaseNote(version: "1.5", sections: [
            .init(title: "New", items: [
                "**Archive** \u{2014} a deleted card (hold the \u{00D7}, or Clear Space) waits in Settings \u{2192} Archive for 30 days. Restore it to its Space or delete it for good.",
                "**Quick Capture grows out of the notch** \u{2014} a glass panel with the Space you\u{2019}re saving to; press \u{2325}\u{2191} or \u{2325}\u{2193} to pick another one.",
                "**Space bar** \u{2014} swipe it with two fingers or drag to jump to the next Space. It also shows over a locked Space and on your desktop.",
                "**Backgrounds** \u{2014} Material, colors that adapt to light and dark, or your own image, the same in a window, full screen and on the desktop.",
                "**Focus Mode** with a larger glass card, an exit arrow and a pinch to focus.",
                "**Kanban** \u{2014} a + in every column header, Return adds a tile above, done tiles sink.",
                "**View \u{2192} Customize Space Bar** next to Desktop Overlay.",
                "**Automatic updates** in Settings \u{2192} About for the download from GitHub, with a banner and a dot when a new version is out."
            ]),
            .init(title: "Improved", items: [
                "**Tidy Cards** evens out card sizes in each corner so they stack into neat blocks.",
                "Entering and leaving the desktop fades instead of jumping.",
                "A new animation for Spoiler and Lock: the stars flow across neighboring cards.",
                "Cards grow and shrink around their own center.",
                "\u{2325}Tab shows the Spaces three in a row."
            ]),
            .init(title: "Fixed", items: [
                "Dividers keep their dashes after you change the text color.",
                "A stale \u{2318}F no longer lingers after leaving Focus Mode.",
                "Checklist turns a bare [x] line into a proper task instead of removing it."
            ])
        ], board: [
            .init(title: "New", items: [
                "Archive for deleted cards",
                "Quick Capture from the notch",
                "Space bar swipe",
                "Your own background",
                "Larger Focus Mode, pinch to focus",
                "View \u{2192} Customize Space Bar",
                "Automatic updates"
            ]),
            .init(title: "Improved", items: [
                "Tidy evens out card sizes",
                "Smooth Desktop mode",
                "New animation for Spoiler and Lock",
                "Cards scale around their center"
            ]),
            .init(title: "Fixed", items: [
                "Divider dashes after a color change",
                "Stale \u{2318}F",
                "Checklist on a bare [x]"
            ])
        ]),
        ReleaseNote(version: "1.4.2", sections: [
            .init(title: "New", items: [
                "**Kanban cards** \u{2014} right-click an empty spot on the board and choose New Kanban Card with 1 to 4 columns. Add tiles, drag them between columns, hold the check to finish one.",
                "**New Card** in the same right-click menu.",
                "**All Spaces at a glance** \u{2014} hold \u{2325} and press Tab to see every Space with a map of its cards, release to jump there. From other apps: \u{2303}\u{2325}Tab.",
                "**Next and previous Space** with \u{2325}\u{2190} and \u{2325}\u{2192}.",
                "**Customize the Space bar** \u{2014} hover it, click the gear, then hide icons or drag them into your own order.",
                "**More AI providers** \u{2014} Google Gemini, OpenRouter, Groq, Mistral and Ollama, plus an option to turn AI off.",
                "**Format menu** with every Markdown style, also in the right-click menu of a card.",
                "**Quick Capture** is now \u{2303}\u{2325}N (was \u{2303}\u{2325}\u{2318}N), unless you set your own."
            ]),
            .init(title: "Improved", items: [
                "A new **Settings** window with a sidebar.",
                "**Appearance** previews cards over your desktop and lets you pick a background color for full screen.",
                "A lighter window background with fewer blur artifacts.",
                "**Desktop Overlay** stays in place when you show the desktop with a hot corner or a gesture."
            ]),
            .init(title: "Fixed", items: [
                "The cursor no longer jumps around Markdown headings and checklists.",
                "Hidden Markdown characters no longer show through a selection.",
                "Links typed without https:// open correctly.",
                "The Space bar no longer hides under the menu bar on Macs without a notch and on external displays."
            ])
        ], board: [
            .init(title: "New", items: [
                "Kanban cards",
                "New Card in the right-click menu",
                "All Spaces \u{2014} \u{2325}Tab",
                "\u{2325}\u{2190} \u{2325}\u{2192} \u{2014} next Space",
                "Customizable Space bar",
                "More AI providers",
                "Markdown in the Format menu"
            ]),
            .init(title: "Improved", items: [
                "New Settings window",
                "Appearance preview on your desktop",
                "Full-screen background color",
                "Lighter window background",
                "Desktop Overlay stays on Show Desktop"
            ]),
            .init(title: "Fixed", items: [
                "Cursor jumps in Markdown",
                "Hidden characters in a selection",
                "Links without https://",
                "Space bar under the menu bar"
            ])
        ]),
        ReleaseNote(version: "1.4", sections: [
            .init(title: "New", items: [
                "**Markdown** \u{2014} write cards in Markdown: headings, **bold**, *italic*, ~underline~, ~~strikethrough~~, ==highlight==, `code`, links and lists. The formatting characters show next to the cursor and hide everywhere else. Markdown pasted from Notion and other apps arrives formatted.",
                "**Task lists, quotes and code blocks** \u{2014} check off tasks with a click and copy a code block with one button.",
                "**AI answers** arrive formatted in Markdown.",
                "**Tags from the keyboard** \u{2014} \u{2303}1\u{2013}7 color the card you\u{2019}re editing, \u{2303}0 removes the tag.",
                "**Switch Spaces from any app** with \u{2303}\u{2325}1\u{2013}9 \u{2014} Thoughts comes forward on that Space.",
                "A redesigned **Shortcuts** section in Settings, with an example of every Markdown style.",
                "**What\u{2019}s new** after an update, and **Check for Updates** in Settings \u{2192} About."
            ]),
            .init(title: "Improved", items: [
                "Improved everything we could \u{2014} *faster, smoother and more reliable*.",
                "Improved security."
            ]),
            .init(title: "Note", items: [
                "Update Thoughts on all your Macs: older versions show Markdown characters in cards edited here. Your cards were converted automatically, and a copy of the previous data is kept in the Backups folder.",
                "Thoughts has a new text engine, so some elements in existing cards may look a little different."
            ])
        ]),
        ReleaseNote(version: "1.3", sections: [
            .init(title: "New", items: [
                "iCloud sync \u{2014} your Spaces and cards stay in sync across your Macs, end-to-end encrypted. The Space Lock passcode and AI keys sync through iCloud Keychain.",
                "Quick Capture \u{2014} press \u{2303}\u{2325}\u{2318}N in any app to jot down a card without switching to Thoughts. The shortcut can be changed in Settings \u{2192} Shortcuts.",
                "Backups \u{2014} export all your Spaces and cards to a file, optionally protected with a password, and import them back.",
                "Export as Markdown \u{2014} a readable copy of your notes for other apps.",
                "Ask AI from the right-click menu \u{2014} ask about the selected text or the whole card, then replace it, insert the answer below or copy it.",
                "Customization \u{2014} choose the card font, text size, text color and a background pattern for the canvas in Settings \u{2192} Appearance."
            ]),
            .init(title: "Improved", items: [
                "Pick the AI provider right in any Ask AI panel \u{2014} only the ones ready to use are available.",
                "Ask AI replaces the old AI submenu and the Summarize and Extract buttons with one simple question field.",
                "Show Desktop moved to the Spaces menu, next to the Spaces it switches between."
            ]),
            .init(title: "Fixed", items: [
                "Touch ID prompts now explain what they unlock."
            ])
        ])
    ]
}

/// Список изменений по версиям, новые сверху.
struct ReleaseNotesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(ReleaseNotes.all) { note in
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Version \(note.version)")
                                .font(.system(size: 17, weight: .semibold))
                            ForEach(note.sections) { section in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(section.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(section.items, id: \.self) { item in
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            if !section.isPlain {
                                                Text("\u{2022}")
                                                    .foregroundStyle(.secondary)
                                            }
                                            // Пункты — в Markdown карточек (для What’s new), здесь без разметки;
                                            // ссылки (опрос) — кликабельные.
                                            Text(item.contains("](")
                                                 ? (try? AttributedString(markdown: item)) ?? AttributedString(MarkdownStyler.plainText(item))
                                                 : AttributedString(MarkdownStyler.plainText(item)))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .font(.system(size: 13))
                                    }
                                }
                            }
                        }
                        if note.id != ReleaseNotes.all.last?.id {
                            Divider()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }

            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 420, height: 440)
    }
}

/// Плашка «What’s new» после обновления — см. SpaceToolbar.whatsNewBanner.
enum WhatsNew {
    private static let lastSeenKey = "whatsNew.lastSeenVersion"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Заметка текущей версии, если её ещё не показывали. Первая установка
    /// (тур не пройден, версии не помнили) — не обновление: там онбординг,
    /// версию просто запоминаем. Тур пройден, а версии нет — это
    /// пользователь версии до появления плашки, ему показываем.
    static func pendingNote(
        defaults: UserDefaults = .standard,
        version: String = currentVersion,
        hasCompletedTour: Bool = OnboardingState.hasCompletedTour
    ) -> ReleaseNote? {
        let lastSeen = defaults.string(forKey: lastSeenKey)
        if lastSeen == nil, !hasCompletedTour {
            defaults.set(version, forKey: lastSeenKey)
            return nil
        }
        guard lastSeen != version else { return nil }
        return ReleaseNotes.all.first { $0.version == version }
    }

    static func markSeen(defaults: UserDefaults = .standard, version: String = currentVersion) {
        defaults.set(version, forKey: lastSeenKey)
    }

    /// Текст карточки What’s new: канбан-доска, если у заметки есть `board`,
    /// иначе Markdown-текст.
    static func cardText(for note: ReleaseNote) -> String {
        guard let board = note.board else { return markdown(for: note) }
        let columns = board.map { section in
            (["## \(section.title)"] + section.items.map { "- \($0)" }).joined(separator: "\n")
        }
        return (["::: board"] + [columns.joined(separator: "\n||\n")]).joined(separator: "\n")
    }

    /// Размер карточки What’s new: доска — по 4 клетки на колонку, высота по
    /// самой длинной колонке; текст — как раньше.
    static func cardSize(for note: ReleaseNote) -> CGSize {
        let step = BoardViewModel.cardSizeStep, gap = BoardViewModel.cardGap
        // Текст — карточкой 11 × 8 клеток.
        guard let board = note.board else { return CGSize(width: 11 * step - gap, height: 8 * step - gap) }
        let columns = min(24, max(2, board.count * 4))
        let rows = min(14, max(6, (board.map(\.items.count).max() ?? 0) + 2))
        return CGSize(width: CGFloat(columns) * step - gap, height: CGFloat(rows) * step - gap)
    }

    /// Текст карточки с заметкой — обычный Markdown карточек: разделы через
    /// разделитель, Note — цитатой.
    static func markdown(for note: ReleaseNote) -> String {
        let sections = note.sections.map { section in
            // Цитата сама говорит, что это заметка, — без заголовка.
            // Пустая строка цитаты между пунктами: абзацы (например, опрос на двух языках) не слипаются.
            section.title == "Note"
                ? section.items.map { "> \($0)" }.joined(separator: "\n>\n")
                : (["## \(section.title)"] + section.items.map { section.isPlain ? $0 : "- \($0)" }).joined(separator: "\n")
        }
        // Разделитель — между разделами, но не после цитаты: она и так отделена своей плашкой.
        var text = "# What\u{2019}s new in \(note.version)"
        for (index, section) in sections.enumerated() {
            let afterQuote = index > 0 && note.sections[index - 1].title == "Note"
            text += index == 0 || afterQuote ? "\n\n" : "\n\n--\n\n"
            text += section
        }
        return text
    }
}
