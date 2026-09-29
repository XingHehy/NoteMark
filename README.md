# NoteMark

[更新日志](CHANGELOG.md)

[Markdown 写法与支持状态](docs/MARKDOWN-SYNTAX.md)

NoteMark is a macOS menu bar companion for Apple Notes. Type a Markdown marker followed by Space at the start of a line to apply Apple Notes' native formatting.

| Marker | Apple Notes format |
| --- | --- |
| `# ` | Title |
| `## ` | Heading |
| `### ` | Subheading |
| `- ` | Dashed List |
| `* ` | Bulleted List |
| `1. ` | Numbered List |
| `[] ` | Checklist |
| `> ` | Block Quote |
| <code>&#96;&#96;&#96;␠</code> | Monostyled |
| `--- `, `*** `, `___ ` | Divider Line (each marker can be enabled separately) |

Inline markers are converted when the closing marker is typed:

| Marker | Apple Notes format |
| --- | --- |
| `**bold**` | Bold |
| `_italic_` | Italic |
| `~~strike~~` | Strikethrough |
| `==highlight==` | Temporarily disabled; remains literal |

Inline `` `code` `` stays literal. The Markdown tab lets you enable or disable each font style and each divider marker separately.

## Build and run

Requires macOS 14 or later and Apple Command Line Tools with Swift 6.

```sh
zsh scripts/build-app.sh
open .build/NoteMark.app
```

By default, NoteMark opens Settings at launch without taking keyboard focus from the current app, including when launched at login. Its Dock icon appears while Settings or AI Chat is open and disappears when those windows close; the menu bar icon remains available. Enable **Launch Silently** to start without opening Settings. The menu bar menu contains an Enable Markdown Shortcuts button, Settings, a separator, and Quit. The button toggles conversion without a checkmark. Open **Settings…** and enable NoteMark in **Privacy & Security → Accessibility**. The Settings window has General, Markdown, AI, Advanced, and About tabs. General includes language (System Default, English, 简体中文), Launch at Login, and Launch Silently. The Markdown tab lets you enable or disable each trigger. Debugging lives in Advanced and is off by default; when enabled, it shows the latest editor snapshot and action result.

When the Apple Notes editor is focused, NoteMark places an icon-only Outline and AI toolbar inside its lower-right corner. Outline reads native heading fonts through Accessibility, falls back to Markdown headings, and shows the first line when no headings are available. It jumps to the chosen line without reading the Notes database. Selecting text opens a two-row palette: native Notes formatting on the first row, and AI actions on the second. AI actions open a chat with the selection attached; they do not change the note automatically. The chat composer attaches the full current note by default using the editor's Accessibility text. You can remove its chip before sending, or add it again; the note is sent to the selected provider only when you send a message. Chat history is stored in a local Application Support file and can be reopened, continued, or deleted from the history button. Saved context includes sent note text, so delete conversations you no longer want stored. The pin button keeps the AI window above ordinary windows until turned off. The AI tab supports multiple OpenAI-compatible providers and models. Enter each provider's HTTP or HTTPS API base URL (such as `https://api.openai.com/v1`), display name, model ID, and API key. Keys and custom header JSON are stored in the macOS Keychain; model and provider metadata are stored in app preferences. The chat model picker shows each model name with its provider name below it. The client sends requests to the selected provider's `chat/completions` endpoint. HTTP sends the API key and request content without encryption.

The toolbar's More menu copies the current note text or exports TXT, Markdown, or PDF. The save panel floats above other windows while NoteMark hides its other windows. Exports use text and formatting available through Accessibility; attachments are not included. Press **⌘⇧O** for Quick Open, which searches note titles, folder names, and text. Notes' built-in scripting interface supplies search results and opens the chosen note. macOS asks for Automation permission on first use; NoteMark does not request access to the private Notes database. In a new Notes line, type `/ask`, `/search`, `/outline`, or `/ai` to open the mini AI composer, Quick Open, the outline, or full chat. In either AI composer, type `@` to choose a note; repeat it to reference multiple notes in one message. The Selection Toolbar settings page previews the two rows and lets you add, remove, and reorder actions.

AI settings include a global proxy switch and address, a 30-second default timeout, and retry count. Each provider can inherit the global proxy, use its own proxy, or force a direct connection; it can also override timeout and retry count. Timeout must be 1–600 seconds, and retries 0–10. When proxy use is enabled but its address is empty, NoteMark checks proxy environment variables and then macOS system proxy settings. If neither provides a proxy, the request stops with an error asking for an address. Explicit proxy URLs support HTTP, HTTPS, and SOCKS5; omit credentials from the URL. Force Direct bypasses the machine proxy with the system curl tool, passing credentials and request content over stdin instead of process arguments. Providers also have an editable system prompt with a restore button and extra request headers as JSON. **Get model list** calls `GET /models` and lets you add returned IDs. **Test connection** sends a small chat request using the provider's first configured model; it runs only when clicked. Network logs contain the request host/endpoint, model, proxy state, status code, duration, retry attempt, and transport error code; they do not contain API keys, authorization headers, request or response bodies, or proxy credentials.

NoteMark uses a per-user lock to allow only one running copy, even when the app bundle exists in both Applications and Downloads. A second copy shows an alert, then exits after you dismiss it. Update or remove older bundles too: versions before build 10 cannot enforce this rule when they are launched after the new build.

`Assets/NoteMark-icon.svg` is the icon source. Every app build regenerates the PNG preview, `NoteMark.icns`, and a monochrome menu bar icon derived from the SVG.

The app works only in the focused Apple Notes editor. It requires two stable snapshots about 40 ms apart before converting. Paragraph triggers are removed and followed by the corresponding native Notes shortcut. Inline markers are replaced with formatted text while preserving the clipboard. It does not read the Notes database. Debug builds print editor snapshots to the terminal on change; release builds do not print note content.

The build script signs with `NoteMark Local Development` by default. To choose another identity, use `NOTEMARK_CODESIGN_IDENTITY="Certificate Name" zsh scripts/build-app.sh`. If the identity is unavailable, the build fails instead of silently replacing it with an ad hoc signature. See [local signing setup](docs/SIGNING.md).
