# 听写音乐联动

[English](README.en.md)

macOS 菜单栏小工具。开始系统听写时，暂停选中的播放器，结束或取消听写后续播。支持选择网易云音乐、QQ 音乐、Apple Music 和 Spotify。

听写前已暂停的音乐会保持暂停。工具只恢复本次由它暂停的播放。听写期间取消选中某个播放器，会立即恢复该播放器。退出、重新打开播放器时会核对进程，避免把旧的续播请求发给新进程。

## 安装

从项目的 [Releases](https://github.com/mumuwen666/dictation-music-bridge/releases) 下载适合的 DMG，打开后将「听写音乐联动.app」拖到 Applications，再从「应用程序」打开。

当前预发布构建使用本地临时签名，尚未经过 Apple 公证。若 macOS 阻止打开，请先核对下载来源。确认来源可信且文件完整后，再到「系统设置 → 隐私与安全性」选择「仍要打开」，按提示确认。[Apple 的打开应用说明](https://support.apple.com/zh-cn/102445)

首次打开会显示设置窗口。

1. 选择希望联动的播放器。
2. 使用网易云音乐或 QQ 音乐时，点击「打开辅助功能设置」，在系统设置中打开「听写音乐联动」。
3. 先打开选中的播放器，再点击「检查播放器连接」。Apple Music 和 Spotify 首次连接时会请求「自动化」授权，请允许控制对应播放器。
4. 按需勾选「登录 Mac 时自动启动」，点击「完成」。

播放一首歌，用平时的快捷键开始 Mac 自带听写，再结束听写，即可检查暂停和续播。菜单栏波形图标中的「设置与使用说明…」可以重新打开设置。

升级时先从波形菜单退出旧版本，再用新版本替换原来的应用。原应用在 `~/Applications` 或 `/Applications` 中，就继续使用该位置，避免保留两个副本。重新打开后检查权限和播放器连接。卸载前取消「登录时启动」并退出，再将应用移到废纸篓。

## 兼容性与权限

部署目标为 macOS 14.4 或更高版本，触发范围为 Mac 自带听写。

| 播放器 | 所需权限 | 实测情况 |
| --- | --- | --- |
| 网易云音乐 | 辅助功能 | 已在 macOS 26.6.2、网易云音乐 3.0.19 验证 |
| QQ 音乐 | 辅助功能 | 已在 macOS 26.6.2、QQ 音乐 11.3.1 验证暂停与续播 |
| Apple Music | 自动化 | 已在 macOS 26.6.2、音乐 1.6.6 验证暂停与续播 |
| Spotify | 自动化 | 已实现适配，本机未安装，尚未实测 |

联动依赖 macOS 未公开的听写通知，以及播放器的菜单文字或脚本接口。系统、播放器版本和界面语言变化后可能需要适配。

事件和播放状态在本机处理。工具不录音、不读取听写文字、不联网。辅助功能用于网易云音乐和 QQ 音乐的播放控件，自动化用于 Apple Music 和 Spotify 的播放命令。

## 源码构建

需要 Xcode 命令行工具，可通过 `xcode-select --install` 安装。在项目目录运行以下命令。

```bash
bash build.sh "$HOME/Applications/听写音乐联动.app"
open "$HOME/Applications/听写音乐联动.app"
```

`bash build.sh` 默认构建当前架构，输出到 `dist/听写音乐联动.app`。加上 `--universal` 可同时构建 Apple 芯片和 Intel 版本。输出路径必须尚不存在。

```bash
bash test.sh
bash package.sh --universal
```

打包命令生成 `dist/DictationMusicBridge-1.1.0-universal-unsigned.dmg` 和 SHA-256 校验文件。具备 Developer ID Application 证书和已保存的公证凭据时，可签名并提交 Apple 公证。

```bash
SIGN_IDENTITY='Developer ID Application: …' \
NOTARY_PROFILE='your-notary-profile' \
bash package.sh --universal
```

成功公证的产物文件名包含 `notarized`。[Apple 公证指南](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

采用 [MIT 许可证](LICENSE)。
