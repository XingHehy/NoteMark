# NoteMark 代码签名

正式包和本地测试包默认使用固定的自签名代码签名证书 `NoteMark Local Development`。同名新证书的指纹不同，发布时请沿用原证书和配套私钥。此流程不含 Apple 公证。

## 从钥匙串导出发布身份

1. 打开“钥匙串访问”，选择“登录”钥匙串的“我的证书”，找到 `NoteMark Local Development`。展开后确认带有私钥。只有公钥证书时，请先找回原私钥。
2. 选中该身份，在“文件”菜单选择“导出项目”，格式选“个人信息交换（.p12）”。保存到仓库外受保护的目录，设置独立的强密码并按系统提示授权。
3. 在导出目录运行以下命令，将文件名替换为实际名称。Base64 文本直接复制到剪贴板，避免打印私钥。

```sh
base64 -i NoteMark.p12 | tr -d '\n' | pbcopy
```

4. 在 **Settings → Secrets and variables → Actions → New repository secret** 中逐项配置。粘贴完证书后清空剪贴板（`printf '' | pbcopy`）。Base64 可以还原原文件，请妥善保管加密备份，勿把证书、私钥或密码加入仓库、日志或工单。

| Secret | 值 |
| --- | --- |
| `MACOS_CERT_P12_BASE64` | 上一步复制的单行 Base64 |
| `MACOS_CERT_PASSWORD` | 导出 .p12 时设置的密码 |
| `MACOS_KEYCHAIN_PASSWORD` | 为 CI 临时钥匙串单独生成的强随机密码 |
| `MACOS_CODESIGN_IDENTITY` | 可选，证书完整名称，默认 `NoteMark Local Development` |

[发布工作流](../.github/workflows/release.yml) 将证书导入临时钥匙串，使用 `set-key-partition-list` 允许无交互签名，通过 `NOTEMARK_KEYCHAIN_PATH` 指定钥匙串，并在清理步骤删除临时文件。普通 CI 无需上述 Secrets。

## 本机开发与核验

仅供独立开发时，可在“钥匙串访问 → 证书助理 → 创建证书”中选择“自签名根证书”和“代码签名”，用 `NOTEMARK_CODESIGN_IDENTITY` 指定独立的证书名。无需更改全局信任设置。

```sh
security find-identity -p codesigning
zsh scripts/package.sh
codesign --verify --deep --strict .build/NoteMark.app
codesign -dv --verbose=2 .build/NoteMark.app
codesign -d -r- .build/NoteMark.app
```

检查首个 `Authority` 与指定名称完全一致，指定要求中包含 `dev.notemark.app` 和叶证书指纹。发布前将指纹与上一正式包对比。签名或校验失败会停止打包，不会使用 ad hoc 签名。更新后仍需实测辅助功能权限。
