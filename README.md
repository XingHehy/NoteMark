# NoteMark

**让 Apple 备忘录支持 Markdown 快捷输入、快速搜索与 AI 辅助。**

NoteMark 是 macOS 菜单栏应用，在 Apple 备忘录的原生编辑器中工作。它不创建另一套笔记库；笔记仍由 Apple 备忘录保存和同步。

> v0.1.0 · macOS 14 或更新版本 · 简体中文 / English

## 下载与安装

从公开仓库 [XingHehy/NoteMark 的 Releases](https://github.com/XingHehy/NoteMark/releases) 下载 `NoteMark-v0.1.0-macOS.zip`，解压后将 `NoteMark.app` 移到“应用程序”文件夹。首次打开时，在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 NoteMark。使用快速搜索或从 AI 聊天打开备忘录时，macOS 还会请求控制 Apple 备忘录的“自动化”权限。

**当前发布包使用本地自签名证书，未使用 Developer ID 签名或经过 Apple 公证。** 从 GitHub 下载后，macOS 可能阻止首次打开。确认文件来自本仓库后，可参考 [Apple 的“仍要打开”说明](https://support.apple.com/en-gb/102445)。希望避免使用此安装方式，也可以按下文从源码构建。未来的公开分发包应使用 Developer ID 签名并提交公证。[Apple 的分发说明](https://developer.apple.com/macos/distribution/)

应用包和 zip 只作为 GitHub Release 附件，不放入 `NoteMark-APP/` 或公开仓库的 Git 历史。私有源码仓库使用 `zsh scripts/package.sh --release` 生成附件；公开仓库的中文 `README.md`、英文 `README-en.md`、`CHANGELOG.md` 与 `preview/` 截图准备好并推送后，运行 `zsh scripts/package.sh --publish` 创建 Release（需要安装并登录 GitHub CLI）。

## 功能

- **Markdown 快捷输入**：在行首输入标记并按空格，转换为 Apple 备忘录的原生标题、列表、核对清单、引用和分割线。输入成对的字体标记后转换加粗、斜体和删除线。
- **选区浮层**：选中文字后使用原生格式操作，或对选区执行解释、改写、总结、问 AI。可在设置中调整按钮与顺序。
- **快速打开**：按 **⌘⇧O** 搜索备忘录标题、文件夹及正文；在结果列表中使用方向键和回车选择。
- **目录与导出**：编辑器右下角提供目录、AI 和更多操作。可复制或导出当前备忘录为 TXT、Markdown、PDF。
- **AI 聊天**：配置多个 OpenAI 兼容提供商和模型，支持流式 Markdown 回复、聊天历史、图片和本地文件附件，以及使用 `@` 引用多篇备忘录。
- **斜杠命令**：在备忘录新行输入 `/ask`、`/search`、`/outline` 或 `/ai`，分别打开简洁问答、快速搜索、目录或完整聊天。

### 常用 Markdown 写法

| 输入后按空格 | 转换结果 |
| --- | --- |
| `#`、`##`、`###` | 标题、大标题、小标题 |
| `-`、`*`、`1.` | 短划线、项目符号、编号列表 |
| `[]` | 核对清单 |
| `>` | 块引用 |
| `---`、`***`、`___` | 分割线 |
| 三个反引号 | 等宽段落 |

`**文字**`、`_文字_`、`~~文字~~` 分别转换加粗、斜体、删除线。`==高亮==` 与行内反引号代码目前保留原样。各功能可以在设置中调整；完整说明见 [Markdown 写法与支持状态](docs/MARKDOWN-SYNTAX.md)。

## 使用说明与数据

NoteMark 只在当前聚焦的 Apple 备忘录编辑区执行格式转换。快速搜索通过 Apple 备忘录的脚本接口读取结果；应用不直接读取其私有数据库。目录和导出基于可访问性接口取得的内容，**导出不包含备忘录中的图片或其他附件**。

AI 功能需要你自行配置兼容 OpenAI Chat Completions 的 API 地址、模型和密钥。API Key 保存在 macOS 钥匙串；对话历史和发送过的文本保存在本机 Application Support，聊天附件副本也存放在本机。只有发送消息时，附带的文字、图片或文件内容才会发往选中的提供商。配置 HTTP 地址时，请自行确认该连接的安全性。

应用默认显示设置窗口；可在“通用”中开启登录时启动或静默启动。窗口关闭后保留菜单栏图标。菜单栏可开关 Markdown 转换、打开设置或退出应用。

## 从源码构建

需要 macOS 14+、Swift 6 和 Apple Command Line Tools。构建脚本默认使用本机的 `NoteMark Local Development` 签名身份：

```sh
NOTEMARK_CODESIGN_IDENTITY="NoteMark Local Development" zsh scripts/package.sh
```

应用生成于 `.build/NoteMark.app`。若没有这个本地证书，先阅读[签名设置](docs/SIGNING.md)。构建不会自动启动应用。

## 文档

- [更新日志](CHANGELOG.md)
- [发布流程](docs/RELEASE.md)
- [Markdown 写法与支持状态](docs/MARKDOWN-SYNTAX.md)
- [签名设置](docs/SIGNING.md)

“关于”页的 GitHub 标记来自 [Primer Octicons](https://github.com/primer/octicons)，使用时遵循 [GitHub 品牌指引](https://brand.github.com/)。

---

**English:** NoteMark is a macOS menu bar companion for Apple Notes. It adds Markdown typing shortcuts, quick search, outline and export tools, and optional AI chat with OpenAI-compatible providers. It requires macOS 14 or later. The current v0.1.0 build is locally self-signed and is not Apple notarized. See the sections above for installation, permissions, and data handling.
