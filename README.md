<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Thoughts icon">
</p>

<h1 align="center">Thoughts</h1>

<p align="center">
  A free-form canvas for scattered ideas, right on your Mac's desktop.<br>
  No folders, no lists, just space to think.
</p>

<p align="center">
  <a href="https://github.com/alxxeu/Thoughts/releases/latest/download/Thoughts.dmg"><img src="https://img.shields.io/badge/Download-Thoughts.dmg-3B2FA0?style=for-the-badge&logo=apple&logoColor=white" alt="Download Thoughts.dmg"></a>
  <a href="https://apps.apple.com/app/id6809164763"><img src="https://img.shields.io/badge/Mac_App_Store-1C1C1E?style=for-the-badge&logo=appstore&logoColor=white" alt="Get Thoughts on the Mac App Store"></a>
  <a href="https://github.com/sponsors/alxxeu"><img src="https://img.shields.io/badge/Sponsor-24292F?style=for-the-badge&logo=githubsponsors&logoColor=EA4AAA" alt="Sponsor Thoughts on GitHub"></a>
</p>

![A canvas full of cards: a kanban board, checklists, notes, and cards hidden under stars](docs/images/every-thought.webp)

Ideas get lost in note apps: you write something down, it slips into a folder,
and you never see it again. Thoughts keeps them in sight. Put a card anywhere on
an open canvas, or right on your wallpaper, and leave it where it makes sense to you.

Thoughts is free and native: SwiftUI and AppKit, no account, no server.

https://github.com/user-attachments/assets/fe964a65-de1a-4903-9381-ab03b913eaa7

## What's new in 1.7

- **Your own AI agent.** Connect Claude, Cursor or any other agent that supports MCP, and let it read, create, edit, move and archive your cards. It replaces Ask AI, API keys and Apple Intelligence.
- **Faster.** Spaces with kanban boards open about three times faster, and starry Spoiler and Lock cards use almost no CPU.
- **Stronger locks.** Protected Spaces and revealed private cards hide when your Mac sleeps or its screen locks. Wrong passcodes add a pause, and a change that could weaken a lock asks for Touch ID or your Mac password.
- **Snowfall.** Until the end of January it snows on your Spoiler and Lock cards. The switch is in Settings → Appearance.

Everything else is in the [release notes](https://github.com/alxxeu/Thoughts/releases/latest).

## Always in sight

![Several Spaces next to a Mac desktop with its icons and Dock](docs/images/desktop.webp)

- **On your desktop.** Cards sit on the wallpaper of every desktop, behind your windows. ⌥D shows the desktop itself.
- **Nine Spaces.** Work, home, a side project, a diary. Switch with ⌥1–9, swipe the Space bar, or hold ⌥Tab to see them all. ⌃⌥1–9 works from any app.
- **Spotlight.** Find your cards from anywhere on your Mac.

## Catch an idea before it's gone

![The Quick Capture panel growing out of the notch](docs/images/quick-capture.webp)

Press ⌃⌥N in any app, type, hit Return. The card lands in your Space, and you
never leave what you were doing. ⌥↑ and ⌥↓ pick another Space, and the shortcut
can be changed in Settings.

## Write

![A single card in Focus Mode, with everything else hidden](docs/images/focus-mode.webp)

- **Focus Mode.** ⌘F opens the card you're writing in and hides the rest.
- **Markdown.** Headings, lists, tasks, quotes, code, links and highlights. The symbols stay out of sight while you type.
- **Kanban.** A card can be a board with columns and tiles: right-click the canvas → New Kanban Card.
- **Color tags.** ⌃1–7, right from the keyboard.
- **Your look.** Card font, text size and color, a canvas pattern, your own background. Liquid Glass on macOS 26.

## Keep it private

- **Spoiler and Lock.** Blur a card, or hide it until you confirm it's you.
- **Space Lock.** Close a whole Space with a passcode and Touch ID.
- **iCloud sync.** Optional, between your own Macs, through your own iCloud account.
- **Archive and backups.** Deleted cards wait for 30 days, and full backups can have a password.

Locks hide cards inside Thoughts; they don't encrypt the files on your Mac.

## Connect your agent

1. Open Settings → Agents and turn it on. It's off by default.
2. Press Connect for Claude Desktop, or copy the ready-made command or config for Claude Code, Cursor and others.
3. Allow the agent when Thoughts asks. Each new agent needs your permission.

Agents never see protected Spaces or cards with Spoiler or Lock, and the previous
version of a card they edit waits in the Archive.

## Install

- **Download** [Thoughts.dmg](https://github.com/alxxeu/Thoughts/releases/latest/download/Thoughts.dmg), signed and notarized by Apple. It updates itself.
- **Homebrew**

  ```bash
  brew install alxxeu/tap/thoughts
  ```
- **[Mac App Store](https://apps.apple.com/app/id6809164763).** New versions get there after Apple's review, so it can be behind.

Pick one, not several. Thoughts needs macOS 14 or later and runs on Apple silicon and Intel.

## Support Thoughts

Thoughts is free, and one person makes it. If it helps you keep your ideas together,
you can support its development on GitHub:

<a href="https://github.com/sponsors/alxxeu"><img src="https://img.shields.io/badge/Sponsor_on_GitHub-24292F?style=for-the-badge&logo=githubsponsors&logoColor=EA4AAA" alt="Sponsor on GitHub"></a>

A star helps too, and so does [telling me what's broken or missing](https://github.com/alxxeu/Thoughts/issues).

## Privacy

Your cards are stored on your Mac, in the app's own sandboxed container. There is
no account and no server, so the developer never receives your content. iCloud sync,
if you turn it on, uses *your own* iCloud account. If you connect an agent, the cards
it reads go to its AI provider.

Details are in the [privacy policy](docs/privacy.html), and the source code is here so
anyone can check.

## Plugins

Community plugins (fonts, colors, canvas patterns, themes and card templates) are being
designed. The draft spec is in [thoughts-plugins](https://github.com/alxxeu/thoughts-plugins);
feedback is welcome.

## License

The source code is published for transparency and auditing only. This is **not** an
open-source license: all rights are reserved. See [LICENSE](LICENSE).
