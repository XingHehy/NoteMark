"""Build the bilingual NoteMark site into dist/."""
from pathlib import Path
from html import escape
import plistlib
import shutil

root = Path(__file__).resolve().parent
dist = root / "dist"
with (root.parent / "Resources" / "Info.plist").open("rb") as info:
    default_tag = "v" + plistlib.load(info)["CFBundleShortVersionString"]
default_download = (
    "https://github.com/XingHehy/NoteMark/releases/download/"
    f"{default_tag}/NoteMark-{default_tag}-macOS.zip"
)
pages = {
    "zh": (
        "给 Apple 备忘录，<br>多一点可能。",
        "用 Markdown 快速排版，随手找到旧笔记，或让 AI 帮你整理思路。你的笔记依然由 Apple 备忘录保存和同步。",
        "功能", "下载 Mac 版", "需要 macOS 14 或更新版本", "应用预览",
        [
            ("用 Markdown 快速排版", "在行首输入标记并按空格，就能在备忘录中创建标题、列表和核对清单。每种快捷写法都可以单独开启。", "1.2"),
            ("带着备忘录和 AI 聊聊", "引用备忘录，附上图片或文件，再围绕笔记内容提问。你可以配置自己的 OpenAI 兼容服务和模型。", "2.2"),
        ],
        "安装 NoteMark", "下载并解压 ZIP 安装包，将 NoteMark 移到「应用程序」。首次使用时，在「系统设置 → 隐私与安全性 → 辅助功能」允许 NoteMark。",
        "更新日志",
    ),
    "en": (
        "More room to think.<br>Right in Apple Notes.",
        "Format with Markdown, find notes fast, and work through ideas with AI. Your notes stay in Apple Notes and sync as usual.",
        "Features", "Download for Mac", "Requires macOS 14 or later", "App previews",
        [
            ("Format as you type", "Type a Markdown marker and press Space to create a heading, list, or checklist in Apple Notes. Enable the shortcuts you use in Settings.", "1.2"),
            ("Chat with your notes in context", "Reference an Apple Note and attach images or files when you ask a question. Connect your own OpenAI-compatible provider and model.", "2.2"),
        ],
        "Install NoteMark", "Download and unzip the ZIP file, then move NoteMark to Applications. On first use, allow NoteMark in System Settings → Privacy & Security → Accessibility.",
        "Release notes",
    ),
}

labels = {
    "3.1": ("备忘录中的选区工具栏", "Selection toolbar in Apple Notes"),
    "3.2": ("AI 正在解释选中的文字", "AI processing selected text"),
    "2.2": ("引用备忘录后的 AI 对话", "AI conversation with a note reference"),
    "2.1": ("AI 聊天的添加附件菜单", "Attachment menu in AI chat"),
    "1.2": ("Markdown 快捷输入设置", "Markdown shortcut settings"),
    "1.3": ("选区工具栏布局设置", "Selection toolbar layout settings"),
    "1.4": ("AI 提供商与默认模型设置", "AI provider and default model settings"),
    "1.1": ("通用设置", "General settings"),
}

templates = {}
for locale, copy in pages.items():
    title, description, features, download, requirement, previews, rows, install, instructions, notes = copy
    zh = locale == "zh"
    download_control = f'<a class="button" href="{default_download}" data-download>{download}</a>'
    prefix = "./"
    lang = "zh-Hans" if zh else "en"
    assets = f"{prefix}preview/{locale}/"
    captions = {name: label[0 if zh else 1] for name, label in labels.items()}
    def screenshot(name, *, hero=False):
        source = f"{assets}{name}.png"
        priority = 'fetchpriority="high"' if hero else 'loading="lazy"'
        return f'<img src="{source}" {priority} alt="{captions[name]}">'

    sections = "".join(
        f'<article><div><h2>{heading}</h2><p>{body}</p></div>'
        f'{screenshot(file)}</article>'
        for heading, body, file in rows
    )
    gallery = "".join(
        f'<figure class="{"wide" if name == "3.1" else "window"}">'
        f'{screenshot(name)}<figcaption>{caption}</figcaption></figure>'
        for name, caption in captions.items()
    )
    toolbar_intro = ("选中文字，就能就地调整格式、解释、改写或总结。"
                     if zh else "Select text to format, explain, rewrite, or summarize it from the floating toolbar.")
    tools_heading = "快速搜索、目录与导出" if zh else "Search, navigate, and export"
    tools_intro = ("按 <kbd>⌘⇧O</kbd> 快速搜索，用目录在长笔记中跳转，或导出为 TXT、Markdown 和 PDF。"
                   if zh else "Press <kbd>⌘⇧O</kbd> to search, use the outline to jump through long notes, or export to TXT, Markdown, and PDF.")
    dist.mkdir(parents=True, exist_ok=True)
    templates[locale] = f'''<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="{escape(description, quote=True)}">
<meta property="og:title" content="NoteMark · Apple Notes">
<meta property="og:description" content="{escape(description, quote=True)}">
<meta property="og:image" content="{assets}3.1.png">
<link rel="canonical" href="{prefix}">
<link rel="icon" href="{prefix}icon.png">
<link rel="stylesheet" href="{prefix}style.css">
<title>NoteMark · {"为 Apple 备忘录而生" if zh else "Made for Apple Notes"}</title>
</head>
<body>
<header><nav class="wrap">
<a class="brand" href="{prefix}"><img src="{prefix}icon.png" width="32" height="32" alt="">NoteMark</a>
<div class="nav-links"><a href="#features">{features}</a><a href="#previews">{previews}</a></div>
<div class="nav-actions"><button class="icon-button" type="button" data-language="{'en' if zh else 'zh'}" aria-label="{'切换到英文' if zh else 'Switch to Simplified Chinese'}" title="{'切换到英文' if zh else 'Switch to Simplified Chinese'}"><span aria-hidden="true">🌐︎</span></button><button class="icon-button" type="button" data-theme-toggle aria-label="{'暗色模式' if zh else 'Dark mode'}" title="{'暗色模式' if zh else 'Dark mode'}" aria-pressed="false"><span class="moon" aria-hidden="true">☾</span><span class="sun" aria-hidden="true">☀︎</span></button></div>
</nav></header>
<main class="wrap">
<section class="hero">
<img class="icon" src="{prefix}icon.png" width="82" height="82" alt="">
<h1>{title}</h1><p>{description}</p>
{download_control}
<small>{requirement}</small>
<figure class="showcase">{screenshot("3.1", hero=True)}<figcaption>{toolbar_intro}</figcaption></figure>
</section>
<section id="features" class="features" aria-label="{features}">{sections}<div class="note-tools"><h2>{tools_heading}</h2><p>{tools_intro}</p></div></section>
<section id="previews" class="previews"><h2>{previews}</h2>
<div class="gallery" tabindex="0" role="region" aria-label="{previews}">{gallery}</div>
</section>
<section class="install"><h2>{install}</h2><p>{instructions}</p>{download_control}</section>
</main>
<footer class="wrap"><span>© NoteMark</span><div><a href="https://github.com/XingHehy/NoteMark/releases">{notes}</a></div></footer>
</body></html>
'''

english = templates["en"].split("<body>", 1)[1].split("</body>", 1)[0]
script = f'<template id="english">{english}</template><script src="./language.js" defer></script>'
(dist / "index.html").write_text(
    templates["zh"].replace("<body>", '<body><div id="site">').replace("</body>", f"</div>{script}</body>"),
    encoding="utf-8",
)
shutil.copyfile(root / "language.js", dist / "language.js")

for locale in pages:
    for name in labels:
        image = root.parent / "docs" / "screenshots" / locale / f"{name}.png"
        target = dist / "preview" / locale / image.name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(image, target)
shutil.copyfile(root.parent / "Assets" / "NoteMark-icon.png", dist / "icon.png")
shutil.copyfile(root / "style.css", dist / "style.css")
