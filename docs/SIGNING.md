# NoteMark 本机签名设置

本机使用固定的 `NoteMark Local Development` 证书签名。构建脚本默认使用此名称；证书不可用时会失败，不会改用临时签名。

## 在钥匙串访问中创建本地证书

1. 用 Spotlight 打开 **钥匙串访问**，选择左侧的 **登录** 钥匙串。
2. 选择菜单 **钥匙串访问 → 证书助理 → 创建证书**。
3. 名称填写 `NoteMark Local Development`；身份类型选择 **自签名根证书**，证书类型选择 **代码签名**，然后创建。Apple 的[创建自签名证书说明](https://support.apple.com/en-ie/guide/keychain-access/kyca8916/mac)展示了这条菜单路径。
4. 不要导出或分享证书的私钥，也不必为了这一步更改系统的全局证书信任设置。

在终端检查证书是否被识别为有效的代码签名身份：

```sh
security find-identity -v -p codesigning
```

若输出包含 `NoteMark Local Development`，进入项目目录构建：

```sh
NOTEMARK_CODESIGN_IDENTITY="NoteMark Local Development" zsh scripts/build-app.sh
```

构建后用 `codesign -dv --verbose=4 .build/NoteMark.app` 检查 `Authority=NoteMark Local Development`。后续构建使用同一证书和同一路径，权限应能沿用。

受限的终端环境可能显示 `0 valid identities found`，此时以实际 `codesign` 结果为准。如果签名失败，检查钥匙串中的证书和私钥；也可改用 Apple Development 证书。Apple [开发者证书说明](https://developer.apple.com/help/account/create-certificates/certificates-overview)列出其用途；Apple 开发者支持[确认过临时签名会导致权限重置](https://developer.apple.com/forums/thread/819406)。不要为了让自签名证书显示为有效而盲目设置“始终信任”。
