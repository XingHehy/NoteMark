# NoteMark

[简体中文](README.md)

Write Markdown in Apple Notes, search and export your notes, and chat with AI.

NoteMark is a macOS menu bar app that enhances the native Apple Notes editor. Your notes stay in Apple Notes; NoteMark does not create a separate notes library.

## Screenshots

### Settings

| | |
| --- | --- |
| ![Settings screen 1](docs/screenshots/en/1.1.png) | ![Settings screen 2](docs/screenshots/en/1.2.png) |
| ![Settings screen 3](docs/screenshots/en/1.3.png) | ![Settings screen 4](docs/screenshots/en/1.4.png) |

### AI chat

| | |
| --- | --- |
| ![AI chat screen 1](docs/screenshots/en/2.1.png) | ![AI chat screen 2](docs/screenshots/en/2.2.png) |

### Quick AI actions

Select text to use formatting and AI actions, then view the result in a panel beside your note.

![Selection toolbar](docs/screenshots/en/3.1.png)

![Quick AI result panel](docs/screenshots/en/3.2.png)

## Download

Download the latest `NoteMark-v*-macOS.zip` from [Releases](https://github.com/XingHehy/NoteMark/releases), unzip it, and move `NoteMark.app` to Applications. Starting with v0.1.5, NoteMark ships as a Universal app for Apple silicon and Intel Macs running macOS 14 or later.

On first use, grant NoteMark access in **System Settings → Privacy & Security → Accessibility**. Quick search and opening notes may also prompt for Automation permission.

To see pinned notes first, enable **Connect Notes Database** and grant Full Disk Access. NoteMark reads the local Notes database in read-only mode and falls back to Automation if it cannot access the database.

> The app uses a local signing certificate and has not been notarized by Apple. If macOS blocks the first launch, verify the download source and choose **Open Anyway** in System Settings → Privacy & Security.

## Features

- Markdown shortcuts convert headings, lists, checklists, quotes, and separators into native Apple Notes formatting. Bold, italic, strikethrough, and highlighting are also supported.
- A selection toolbar provides formatting and AI actions such as explain, rewrite, and summarize.
- Press **⌘⇧O** to search notes quickly. A toolbar in the lower right offers an outline, AI, and export.
- Export TXT, Markdown, or PDF. Exported files currently omit images and other attachments from Apple Notes.
- Optional AI chat supports multiple OpenAI-compatible providers, streaming replies, chat history, local attachments, and `@` note references.
- Type `/ask`, `/search`, `/outline`, or `/ai` on an empty line for quick questions, search, the outline, or chat.
- English and Simplified Chinese interfaces, launch at login, and silent startup.

## Data and updates

API keys are stored in macOS Keychain. Chat history and attachments stay on your Mac. When you send an AI request, the selected provider receives the relevant conversation, selected text, referenced notes, and attachments.

NoteMark checks GitHub for updates at launch. You can also check manually in About.

## Build from source

Install Xcode or Command Line Tools with Swift 6 and the macOS SDK. Run these commands from the repository root on your Mac.

```sh
swift build
swift test
zsh scripts/test-trigger.sh
```

## Development and documentation

The checks above require no signing certificate. To install a local build, [set up code signing](docs/SIGNING.md) and run `zsh scripts/package.sh`. This increments the source build number and writes a Universal test package to `.build/test-packages/`.

[Markdown shortcuts](docs/MARKDOWN-SYNTAX.md) · [Packaging and releases](docs/RELEASE.md) · [Changelog](CHANGELOG.md) · [Report an issue](https://github.com/XingHehy/NoteMark/issues)

## License

NoteMark is licensed under the [GNU General Public License v3.0 (GPL-3.0)](LICENSE).
