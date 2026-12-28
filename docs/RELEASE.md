# NoteMark 构建与发布

源码、[更新日志](../CHANGELOG.md)、网站和 [Release](https://github.com/XingHehy/NoteMark/releases) 共用 `XingHehy/NoteMark`。

## 本地检查

在 macOS 上使用 Swift 6 工具链，在仓库根目录运行以下命令。推送到 `main`、`master` 或提交 PR 时，[CI](../.github/workflows/ci.yml) 也会执行这三项检查。外部 Fork PR 无需签名或仓库 Secrets。

```sh
swift build
swift test
zsh scripts/test-trigger.sh
```

如果遇到 `SwiftUIMacros` 加载错误，请检查 Swift 与 SDK 是否匹配。安装了 macOS 26.5 SDK 时，可尝试 `export SDKROOT="$(xcrun --sdk macosx26.5 --show-sdk-path)"` 后重试。

按改动范围补充运行以下冒烟测试。部分脚本指定 macOS 26.5 SDK，AI 流式测试使用本机 Python 3 服务。

```sh
zsh scripts/test-notes-commands.sh
zsh scripts/test-outline.sh
zsh scripts/test-selection-anchor.sh
zsh scripts/test-selection-text-style.sh
zsh scripts/test-notes-document-export.sh
zsh scripts/test-ai-config.sh
zsh scripts/test-ai-stream.sh
```

## 打包

先按[签名说明](SIGNING.md)准备证书。脚本使用仓库现有图标，合并 arm64 和 x86_64，签名并检查 `.build/NoteMark.app`，生成 ZIP 及同名 `.sha256`。以下命令均不会发布。

| 命令 | 源码构建号 | 输出 |
| --- | --- | --- |
| `zsh scripts/package.sh` | 加一 | `.build/test-packages/` 中带 `-test`、构建号和时间戳的测试包 |
| `zsh scripts/package.sh --release` | 加一 | `.build/releases/vX.Y.Z/NoteMark-vX.Y.Z-macOS.zip`，已存在时停止 |
| `zsh scripts/package.sh --ci` | 保持不变 | 与正式包相同，可重复构建 |

`--ci` 接受 `NOTEMARK_VERSION`（不带 v）与 `NOTEMARK_BUILD_NUMBER`（整数），默认取源码版本和源码构建号加一。仅将结果写入应用包。所有模式均支持 `NOTEMARK_KEYCHAIN_PATH` 和 `NOTEMARK_CODESIGN_IDENTITY`。

## GitHub Actions 发布

1. 按[签名说明](SIGNING.md)在仓库配置 `MACOS_CERT_P12_BASE64`、`MACOS_CERT_PASSWORD`、`MACOS_KEYCHAIN_PASSWORD`，可选 `MACOS_CODESIGN_IDENTITY`。限制发布标签的创建与修改权限，只发布已审查的代码。
2. 新建 `docs/release-notes/vX.Y.Z.md`，用简短的用户语言写明本版变化。文件正文将直接作为 Release 说明，无需重复版本标题。可参考 [v0.1.5](release-notes/v0.1.5.md)。
3. 在 [CHANGELOG.md](../CHANGELOG.md) 顶部表格插入版本、相对链接、日期、构建号和摘要。将 `Resources/Info.plist` 的 `CFBundleShortVersionString` 更新为不带 v 的版本号。用 `python3 scripts/replace-release.py --notes vX.Y.Z` 预览说明，命令中的版本号换成实际值。确认 CI 通过并在备忘录中试用测试包。
4. 推送指向该提交的 `vX.Y.Z` 标签。[发布工作流](../.github/workflows/release.yml) 检出标签，编译前检查说明文件存在且正文非空。版本取自标签，构建号为源码构建号加工作流运行编号。工作流导入临时钥匙串，运行 `--ci`，打包结束后清理签名文件。
5. 工作流用 `GITHUB_TOKEN`（`contents: write`）校验 SHA-256，将签名 ZIP、校验文件和说明上传到 **Draft Release**，完成后保持草稿。已公开的版本不会被覆盖，请使用新标签。
6. 在 GitHub **Releases** 中打开草稿，核对标签、说明和两个附件。下载附件，在下载目录运行 `shasum -a 256 -c NoteMark-vX.Y.Z-macOS.zip.sha256`（替换实际版本号），确认校验通过并试装。确认无误后点击 **Publish release**。
7. 公开后核对下载链接、应用内检查更新和安装重启结果。

### 手动重跑与直接发布

在 **Actions → Release → Run workflow** 选择包含新版工作流的分支，填写包含新版发版脚本和独立说明文件的已有标签。重跑会重新构建，更新同标签草稿的说明和同名附件。

- 默认不勾选 `publish`，完成后按第 6 步人工核对并发布。推送标签也始终走草稿流程。
- 勾选 `publish` 会跳过第 6 步的人工确认。请在运行前核对目标标签和说明。脚本先创建或复用草稿，在 ZIP 和校验文件上传并完成命名后，随说明更新一起公开。随后执行第 7 步。

工作流仅在手动运行且勾选时设置 `NOTEMARK_PUBLISH_RELEASE=true`。脚本的 `--publish` 表示上传，只有该变量严格等于小写 `true` 时才会公开。旧标签可能包含自动公开的旧脚本，请勿从旧版工作流重跑。

在仓库根目录运行 `python3 Tests/test_replace_release.py` 可离线验证草稿重跑、直接发布和失败保护。

运行 `zsh scripts/release-downloads.sh` 可查看最近 100 条发布记录中非草稿版本的 ZIP 下载次数，重复下载也会计数。

## GitHub Pages

在仓库 **Settings → Pages → Build and deployment** 选择 **GitHub Actions**。运行 `python3 website/build.py` 可本地生成 `website/dist/`，截图取自根目录 `docs/screenshots/`，下载回退版本取自应用版本。发布前确认对应 ZIP 已上传。

推送到 `main` 或 `master` 时，网站源码、截图、资源、应用版本文件或 [Pages 工作流](../.github/workflows/pages.yml) 的改动会触发构建并部署到 `/NoteMark/`。也可从 **Actions → Pages** 手动运行。只跟踪网站源码，生成目录不入库。
