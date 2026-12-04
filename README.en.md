# Dictation Music Bridge

[简体中文](README.md)

A macOS menu bar utility that pauses selected music players when you start built-in Dictation, then resumes them when you finish or cancel. Choose from NetEase Cloud Music, QQ Music, Apple Music, and Spotify.

Music that was already paused stays paused. The app resumes playback it paused during the current session. Deselecting a player during Dictation immediately resumes that player. Playback requests are tied to the original process, so quitting and relaunching a player invalidates its pending resume request.

## Install

Download a DMG from the project's [Releases](https://github.com/mumuwen666/dictation-music-bridge/releases), open it, drag **听写音乐联动.app** to Applications, then launch it from Applications.

The current prerelease build is ad hoc signed and has not been notarized by Apple. If macOS blocks it, verify the download source and file integrity first. If you trust the source, use **System Settings → Privacy & Security → Open Anyway** and follow the confirmation prompt. [Apple's guide to opening apps](https://support.apple.com/en-us/102445)

The setup window opens on first launch.

1. Select the players you want to control.
2. For NetEase Cloud Music or QQ Music, click **打开辅助功能设置** (Open Accessibility Settings) and enable **听写音乐联动**.
3. Open the selected players, then click **检查播放器连接** (Check Player Connections). Apple Music and Spotify request Automation access when you first connect. Allow control of the corresponding player.
4. Optionally enable **登录 Mac 时自动启动** (Launch at Login), then click **完成** (Done).

Play a song, start built-in Dictation with your usual shortcut, then end it to check that playback pauses and resumes. Reopen setup through **设置与使用说明…** (Settings and Instructions) in the waveform menu.

To upgrade, quit the old version through the waveform menu, then replace it in the same location. Keep using `~/Applications` or `/Applications`, whichever contains your existing app, and keep a single installed copy. Reopen it and check permissions and player connections. To uninstall, turn off Launch at Login, quit, then move the app to the Trash.

## Compatibility and permissions

The deployment target is macOS 14.4 or later. The trigger is built-in macOS Dictation.

| Player | Permission | Verification |
| --- | --- | --- |
| NetEase Cloud Music | Accessibility | Verified on macOS 26.6.2 with player version 3.0.19 |
| QQ Music | Accessibility | Pause and resume verified on macOS 26.6.2 with player version 11.3.1 |
| Apple Music | Automation | Pause and resume verified on macOS 26.6.2 with Music version 1.6.6 |
| Spotify | Automation | Implemented, not installed or tested locally |

The integration depends on undocumented macOS Dictation notifications and the players' menu labels or scripting interfaces. System, player, or interface language changes may require updates.

Events and playback state are processed locally. The utility does not record audio, read dictated text, or use the network. Accessibility controls the NetEase Cloud Music and QQ Music playback UI. Automation sends playback commands to Apple Music and Spotify.

## Build from source

Install the Xcode Command Line Tools with `xcode-select --install`, then run these commands from the project directory.

```bash
bash build.sh "$HOME/Applications/听写音乐联动.app"
open "$HOME/Applications/听写音乐联动.app"
```

`bash build.sh` builds for the current Mac and defaults to `dist/听写音乐联动.app`. Add `--universal` to build for Apple silicon and Intel. The output path must not already exist.

```bash
bash test.sh
bash package.sh --universal
```

Packaging produces `dist/DictationMusicBridge-1.1.0-universal-unsigned.dmg` and its SHA-256 checksum. With a Developer ID Application certificate and a stored notarization profile, sign and notarize with the following command.

```bash
SIGN_IDENTITY='Developer ID Application: …' \
NOTARY_PROFILE='your-notary-profile' \
bash package.sh --universal
```

The filename of an accepted, stapled build includes `notarized`. [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

Licensed under the [MIT License](LICENSE).
