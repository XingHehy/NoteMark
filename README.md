# NoteMark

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

## Build and run

Requires macOS 14 or later and Apple Command Line Tools with Swift 6.

```sh
zsh scripts/build-app.sh
open .build/NoteMark.app
```

By default, NoteMark opens Settings at launch without taking keyboard focus from the current app, including when launched at login. Its Dock icon appears while Settings is open and disappears when the window closes; the menu bar icon remains available. Enable **Launch Silently** to start without opening Settings. The menu bar menu contains the enable switch, Settings, a separator, and Quit. Open **Settings…** and enable NoteMark in **Privacy & Security → Accessibility**. The Settings window has General, Markdown, Advanced, and About tabs. General includes language (System Default, English, 简体中文), Launch at Login, and Launch Silently. The Markdown tab lets you enable or disable each trigger. Debugging lives in Advanced and is off by default; when enabled, it shows the latest editor snapshot and action result.

The app icon is drawn in `scripts/IconRasterizer.m`. `scripts/build-icon.sh` generates the transparent PNG preview and all sizes in `Assets/NoteMark.icns`; the app build copies the icon into the bundle.

The app works only in the focused Apple Notes editor. It requires two stable snapshots about 40 ms apart, deletes the trigger characters, verifies the deletion, then sends the corresponding native Notes shortcut. It does not read the Notes database. Debug builds print editor snapshots to the terminal on change; release builds do not print note content.

The build script reuses a single existing code-signing identity when available. You can choose one with `NOTEMARK_CODESIGN_IDENTITY=<identity> zsh scripts/build-app.sh`. Without one, its ad hoc signature changes on rebuild, which can make macOS ask for Accessibility permission again. See [local signing setup](docs/SIGNING.md).
