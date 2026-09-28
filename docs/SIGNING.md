# NoteMark 本机签名设置

目前这台 Mac 没有可用的代码签名身份。构建脚本因此采用临时签名；重新编译后，macOS 可能把 NoteMark 当作新应用，要求重新开启辅助功能权限。

## 在钥匙串访问中创建本地证书

1. 用 Spotlight 打开 **钥匙串访问**，选择左侧的 **登录** 钥匙串。
2. 选择菜单 **钥匙串访问 → 证书助理 → 创建证书**。
3. 名称填写 `NoteMark Local Development`；身份类型选择 **自签名根证书**，证书类型选择 **代码签名**，然后创建。Apple 的[创建自签名证书说明](https://support.apple.com/en-ie/guide/keychain-access/kyca8916/mac)展示了这条菜单路径。
4. 不要导出或分享证书的私钥，也不必为了这一步更改系统的全局证书信任设置。

在终端检查证书是否被识别为有效的代码签名身份：

```sh
security find-identity -v -p codesigning
```

若输出包含 `NoteMark Local Development` 和 40 位十六进制 SHA-1 标识，进入项目目录构建：

```sh
NOTEMARK_CODESIGN_IDENTITY=<上面的40位标识> zsh scripts/build-app.sh
```

用实际标识替换尖括号中的内容，不要复制尖括号。构建后用 `codesign -dv --verbose=4 .build/NoteMark.app` 检查 `Signature` 不再是 `adhoc`。之后重启 NoteMark，并在系统设置中重新授予一次辅助功能权限。后续构建只要使用同一证书和同一路径，权限应能沿用。

如果 `security find-identity` 仍显示 `0 valid identities found`，或系统仍要求每次重新授权，优先改用 Apple Development 证书。Apple [开发者证书说明](https://developer.apple.com/help/account/create-certificates/certificates-overview)列出其用途；Apple 开发者支持[确认过临时签名会导致权限重置](https://developer.apple.com/forums/thread/819406)。不要为了让自签名证书显示为有效而盲目设置“始终信任”；可以把上述检查结果发给我继续判断。
