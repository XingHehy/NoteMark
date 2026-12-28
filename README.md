# NoteMark

[English](README-en.md)

在 Apple 备忘录中用 Markdown 快速写，随手搜索、导出并与 AI 对话。

NoteMark 是 macOS 菜单栏应用，直接增强 Apple 备忘录的原生编辑体验。笔记仍保存在 Apple 备忘录中；NoteMark 不创建另一套笔记库。

## 界面预览

### 设置

| | |
| --- | --- |
| ![设置界面 1](docs/screenshots/zh/1.1.png) | ![设置界面 2](docs/screenshots/zh/1.2.png) |
| ![设置界面 3](docs/screenshots/zh/1.3.png) | ![设置界面 4](docs/screenshots/zh/1.4.png) |

### AI 聊天

| | |
| --- | --- |
| ![AI 聊天界面 1](docs/screenshots/zh/2.1.png) | ![AI 聊天界面 2](docs/screenshots/zh/2.2.png) |

### 快捷 AI 操作

选中文字后可直接使用格式与 AI 操作，并在就地面板中查看结果。

![选区浮层](docs/screenshots/zh/3.1.png)

![快捷 AI 结果面板](docs/screenshots/zh/3.2.png)

## 下载

前往 [Releases](https://github.com/XingHehy/NoteMark/releases) 下载最新的 `NoteMark-v*-macOS.zip`，解压后将 `NoteMark.app` 移到“应用程序”。从 v0.1.5 起，macOS 安装包采用 Universal 架构，支持 Apple Silicon 与 Intel 芯片，需要 macOS 14 或更新版本。

首次使用需要在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 NoteMark。快速搜索和打开备忘录时，系统还会请求“自动化”权限。

如需优先查看置顶笔记，可开启“连接数据库”并授予“完全磁盘访问权限”。NoteMark 只读查询本机备忘录数据库，无法读取时会回退到自动化方式。

> 当前安装包使用本地自签名证书，未经 Apple 公证。若 macOS 阻止首次打开，请先核实下载来源，再到“系统设置 → 隐私与安全性”选择“仍要打开”。

## 主要功能

- 行首 Markdown 快捷输入，转换为 Apple 备忘录原生的标题、列表、核对清单、引用与分割线；支持加粗、斜体、删除线和高亮。
- 选中文字后使用格式浮层，或让 AI 解释、改写和总结。
- **⌘⇧O** 快速搜索备忘录；右下角工具栏提供目录、AI 和导出。
- 导出 TXT、Markdown、PDF；导出暂不包含备忘录中的图片或其他附件。
- 可选的 AI 聊天支持多个 OpenAI 兼容提供商、流式回复、历史记录、本地附件及 `@` 引用备忘录。
- 在空行输入 `/ask`、`/search`、`/outline` 或 `/ai`，分别打开简洁问答、搜索、目录或聊天。
- 简体中文和英文界面，支持登录时启动与静默启动。

## 数据与更新

AI 密钥保存在 macOS 钥匙串，对话历史和附件保存在本机。发送请求时，相关对话、选区、引用的笔记和附件内容会传给所选 AI 服务商。

应用启动时会向 GitHub 检查更新，也可在“关于”中手动检查。

## 从源码构建

在 Mac 上安装包含 Swift 6 和 macOS SDK 的 Xcode 或命令行工具，进入仓库根目录运行以下命令。

```sh
swift build
swift test
zsh scripts/test-trigger.sh
```

## 开发与文档

以上检查无需签名证书。需要安装到本机时，先按[签名说明](docs/SIGNING.md)准备证书，再运行 `zsh scripts/package.sh`。脚本会递增源码构建号，将 Universal 测试包写入 `.build/test-packages/`。

[Markdown 快捷输入](docs/MARKDOWN-SYNTAX.md) · [打包与发布](docs/RELEASE.md) · [版本记录](CHANGELOG.md) · [反馈问题](https://github.com/XingHehy/NoteMark/issues)

## 许可证

NoteMark 采用 [GNU 通用公共许可证第 3 版（GPL-3.0）](LICENSE)。

## 友情链接

- [LINUX DO 社区](https://linux.do)
