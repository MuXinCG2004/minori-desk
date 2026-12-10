# 发布指南

GitHub Releases 提供稳定版下载。安装包名称保持为 `Minori-macOS.zip`，以便 README 的下载入口持续指向最新版。

## 准备版本

1. 在 [`Packaging/Info.plist`](../Packaging/Info.plist) 更新 `CFBundleShortVersionString`，并递增 `CFBundleVersion`。Git 标签通常使用 `v` 加应用版本号，例如 `v1.2.3`。同一应用版本已有历史发行版时，可用构建标识区分，例如 `v1.0.0+standalone`。
2. 合入版本改动后，从 Actions 中选择与发布提交对应的成功运行，下载并解压 `Minori-macOS` 构建产物。产物保留 7 天，过期后可从同一提交重新构建。[macOS CI](https://github.com/MuXinCG2004/minori-desk/actions/workflows/ci.yml)
3. 从 ZIP 解压并启动应用。检查菜单栏、桌宠、番茄钟和配音，根据版本改动选择[贡献指南](../CONTRIBUTING.md)中的其他验收项。CI 会编译和检查两种架构，涉及系统权限或界面的行为仍需在 Mac 上实测。

也可以在检出发布提交的 Mac 上生成同格式的文件。

```bash
./Scripts/build.sh
./Scripts/verify-package.sh dist/Minori-macOS.zip
(cd dist && shasum -a 256 Minori-macOS.zip > Minori-macOS.zip.sha256)
```

从包含 ZIP 和校验文件的目录验证下载完整性。

```bash
shasum -a 256 -c Minori-macOS.zip.sha256
```

构建脚本使用临时签名（ad-hoc），并通过 `codesign` 检查应用包的完整性。Developer ID 签名与 Apple 公证需要独立的分发流程。[Apple 公证指南](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## 准备 GitHub Release

1. 核对拟发布的提交、ZIP 内的应用版本和标签版本一致。在实际发布提交上打标签并推送。
2. 在 GitHub 创建 Release 草稿，选中该标签，添加 `Minori-macOS.zip` 和 `Minori-macOS.zip.sha256`。发布说明写清用户可见的变化、升级注意事项和 macOS 版本要求。[GitHub Release 管理说明](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)
3. 检查草稿的附件、版本和说明后发布。重置版本编号时，将这次稳定版明确设为最新版。发布后，从 README 的「下载最新版」入口确认能获取对应的 ZIP。

使用 GitHub CLI 时，可从安装包所在目录执行下列命令。把版本和发布说明文件替换为本次发布的实际内容。

```bash
tag=v1.2.3
gh release create "$tag" Minori-macOS.zip Minori-macOS.zip.sha256 \
  --repo MuXinCG2004/minori-desk --verify-tag --draft --title "$tag" --notes-file release-notes.md
```
