# Thoughts

A free-form canvas for scattered ideas — no folders, no lists, just space to think.

Thoughts is a native macOS app built with SwiftUI. Instead of organizing
notes into folders or lists, you scatter cards freely across an
open canvas, exactly where they make sense to you.



https://github.com/user-attachments/assets/fe964a65-de1a-4903-9381-ab03b913eaa7


## Features

- **Free-form canvas** — click and drag anywhere to create a card, move and resize it freely
- **Markdown** — headings, bold, italic, underline, strikethrough, highlight, code, links, lists, task lists, quotes, code blocks and dividers; the formatting characters stay out of sight, and the cursor skips over them
- **Color tags** — tag cards by color to organize at a glance, right from the keyboard with ⌃1–7
- **Card privacy** — blur a card's contents (Spoiler) or hide it until you confirm it's you (Lock)
- **Space Lock** — protect an entire Space with a passcode and Touch ID. Locks hide cards inside Thoughts; they don't encrypt the files on your Mac
- **Multiple Spaces** — separate boards for different parts of your life, switch instantly with ⌥1–9, or with ⌃⌥1–9 from any app
- **Spotlight integration** — search your cards' text from anywhere on your Mac
- **Quick Capture** — a global shortcut (⌃⌥N by default, customizable) opens a floating panel over any app; type, press Return, and the card lands in your active Space
- **Agents** — connect Claude, Cursor or any other agent that supports MCP, and let it read, create, edit, move and archive your cards. Off by default, and each new agent asks for your permission
- **Customization** — pick the card font, text size and color, and add a subtle background pattern to the canvas
- **iCloud sync** — optional, end-to-end encrypted sync of your Spaces and cards between your Macs
- **Backup & export** — full backups, optionally password-protected
- **Liquid Glass** on macOS 26, with a graceful fallback look on macOS 14–25

## Install

- **Mac App Store** — [Thoughts on the App Store](https://apps.apple.com/app/id6809164763)
- **Download** — [Thoughts.dmg](https://github.com/alxxeu/Thoughts/releases/latest/download/Thoughts.dmg), signed and notarized; it updates itself
- **Homebrew**

  ```bash
  brew install alxxeu/tap/thoughts
  ```

Install one or the other, not both.

## What's new in 1.7

Connect your own AI agent to Thoughts over MCP: Settings → Agents has the
ready-made command and config. Ask AI, API keys and Apple Intelligence are
gone — your agent does that job now.

Locks got stronger: protected Spaces and revealed private cards hide when
your Mac sleeps or its screen locks, repeated wrong passcodes add a pause,
and changes that could weaken a lock ask for Touch ID or your Mac password.

Spaces with kanban boards open about three times faster, and starry
Spoiler and Lock cards use almost no CPU. Until the end of January it snows
on them instead; the switch is in Settings → Appearance.

## Plugins

Community plugins — fonts, colors, canvas patterns, themes and
card templates — are being designed. See the draft spec in
[thoughts-plugins](https://github.com/alxxeu/thoughts-plugins); feedback is welcome.

## Privacy

All data is stored locally in the app's own sandboxed container on your
Mac. There is no account and no server: the developer never receives your
content. Optional iCloud sync stores your Spaces and cards in *your own*
iCloud account, end-to-end encrypted. If you turn on agents, an agent you
connect can read your cards, and what it reads goes to its AI provider;
protected Spaces and private cards stay hidden from it. Details are in the
[privacy policy](docs/privacy.html). The source code in this repository
is published so anyone can verify that for themselves.

## Requirements

macOS 14.0 or later.

## License

The source code is published for transparency and auditing purposes
only. See [LICENSE](LICENSE) — this is **not** an open-source license;
all rights are reserved.
