# NoteMark 发布流程

从确认需求到正式发版的标准先后顺序。

---

## 1. 确认需求

- 明确本次要解决的问题或新增功能、影响范围及目标版本号（如 `0.1.3`）。

## 2. 修改代码与冒烟测试

- 完成功能开发或问题修复。
- 运行相关冒烟测试脚本，确认核心逻辑编译和断言全部通过：
  ```sh
  zsh scripts/test-trigger.sh
  zsh scripts/test-notes-commands.sh
  zsh scripts/test-outline.sh
  zsh scripts/test-selection-anchor.sh
  zsh scripts/test-selection-text-style.sh
  zsh scripts/test-notes-document-export.sh
  ```

## 3. 构建本地测试包并实测

- 运行默认测试打包命令：
  ```sh
  zsh scripts/package.sh
  ```
  - 自动将 `Resources/Info.plist` 中的构建号 `CFBundleVersion` 加 `1`。
  - 自动在打包产物的 `Info.plist` 中加上 `-test` 后缀（如 `0.1.3-test`），与正式版区分。
  - 自动使用 `NoteMark Local Development` 签名并校验，输出到 `.build/NoteMark.app` 与 `.build/test-packages/`。
- 将 `.build/NoteMark.app` 放在固定路径（如 `/Applications/NoteMark.app`）启动，在 Apple 备忘录中实测相关场景。
  - **注意**：测试期间不要移动或重命名正在运行的 `.app` 目录，避免辅助功能权限校验失效。
  - 如发现问题，回到第 2 步修改后重新打测试包验证。

## 4. 更新版本号与发版文档

确认测试全部通过后，准备发布内容：

1. 检查并更新 `Resources/Info.plist` 中的版本号 `CFBundleShortVersionString`（如 `0.1.3`）。
2. 更新私有源码仓的 `CHANGELOG.md`。
3. 同步更新公开仓 `NoteMark-APP/` 下的：
   - `CHANGELOG.md`
   - `README.md` / `README-en.md`（若有新功能或版本说明变化）
   - `preview/` 截图（如有界面变更）

## 5. 提交并推送公开仓 `NoteMark-APP`

`package.sh --publish` 会检查公开仓工作区干净、已提交并已推送至 `origin/main`，因此公开仓需在发布前推送：

```sh
git -C NoteMark-APP status
git -C NoteMark-APP add -A
git -C NoteMark-APP commit -m "docs: update for vX.Y.Z"
git -C NoteMark-APP push origin main
```

## 6. 打包并发布正式 Release

1. 执行正式发布命令（自动复用本机 Git 的 GitHub 凭据，无需安装 `gh`）：
   ```sh
   zsh scripts/package.sh --publish
   ```
   - 预检通过后自动将 `Resources/Info.plist` 的构建号 `CFBundleVersion` 加 `1`。
   - 生成不带 `-test` 的正式版 `.build/NoteMark.app` 并自动签名与 `--verify`。
   - 打包 `.zip` 与 `.sha256` 到 `.build/releases/vX.Y.Z/` 并创建公开 GitHub Release。
2. 如果只想先本地打正式包不直接发布，可用：
   ```sh
   zsh scripts/package.sh --release
   ```
   若需替换已发布的 Release 资产，可用：
   ```sh
   zsh scripts/package.sh --replace
   ```

## 7. 提交并推送私有源码仓

正式包发布后，将代码改动、`CHANGELOG.md` 以及本次自增后的 `Resources/Info.plist` 一次性提交并推送到私有仓（无需再单独补交一次构建号 commit）：

```sh
git status
git add -A
git commit -m "feat: release vX.Y.Z"
git push origin master
```

## 8. 发版后核对

- 打开 GitHub Releases 页面，确认 `NoteMark-vX.Y.Z-macOS.zip`、`.sha256` 附件及更新日志完整。
- 在本地应用内点击「检查更新」，确认版本检测与展示正常。

---

## 打包命令速查

| 命令 | 作用 | 版本号后缀 | 构建号 | 自动签名 |
| --- | --- | --- | --- | --- |
| `zsh scripts/package.sh` | 打本地测试包（默认） | `-test` | `+1` | 是 |
| `zsh scripts/package.sh --release` | 仅准备正式发布包 | 无 | `+1` | 是 |
| `zsh scripts/package.sh --publish` | 打包并发布 GitHub Release | 无 | `+1` | 是 |
| `zsh scripts/package.sh --replace` | 重新打包并替换已有 Release 资产 | 无 | `+1` | 是 |
