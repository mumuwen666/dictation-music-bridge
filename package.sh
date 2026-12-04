#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--universal] [output-directory]\n' "${0##*/}"
    printf '%s\n' 'Builds a drag-to-install disk image in dist/ by default.'
    printf '%s\n' 'Set SIGN_IDENTITY for Developer ID signing and NOTARY_PROFILE for notarization.'
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

project_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
architecture="$(uname -m)"
output_dir=
while [[ $# -gt 0 ]]; do
    case "$1" in
        --universal) architecture=universal ;;
        -h|--help) usage; exit 0 ;;
        --*) usage >&2; fail "Unknown argument: $1" ;;
        *)
            [[ -z "$output_dir" ]] || fail 'Specify only one output directory.'
            output_dir="$1"
            ;;
    esac
    shift
done

[[ "$(uname -s)" == Darwin ]] || fail 'Packaging requires macOS.'
if [[ -n "${NOTARY_PROFILE:-}" && ( -z "${SIGN_IDENTITY:-}" || "$SIGN_IDENTITY" == '-' ) ]]; then
    fail 'NOTARY_PROFILE requires SIGN_IDENTITY with a Developer ID Application certificate.'
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_dir/Resources/Info.plist")"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || fail "Invalid application version: $version"
distribution=unsigned
if [[ -n "${SIGN_IDENTITY:-}" && "$SIGN_IDENTITY" != '-' ]]; then
    distribution=signed
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    distribution=notarized
fi
filename="DictationMusicBridge-$version-$architecture-$distribution.dmg"
output_dir="${output_dir:-"$project_dir/dist"}"
mkdir -p -- "$output_dir"
output_dir="$(cd -- "$output_dir" && pwd)"
image="$output_dir/$filename"
checksum="$image.sha256"
[[ ! -e "$image" && ! -L "$image" && ! -e "$checksum" && ! -L "$checksum" ]] || fail "Output already exists: $image"

stage="$(mktemp -d "$output_dir/.dictation-package.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
contents="$stage/contents"
mkdir -p "$contents"
if [[ "$architecture" == universal ]]; then
    bash "$project_dir/build.sh" --universal "$contents/听写音乐联动.app"
else
    bash "$project_dir/build.sh" "$contents/听写音乐联动.app"
fi
ln -s /Applications "$contents/Applications"
cat > "$contents/安装说明.txt" <<'INSTRUCTIONS'
听写音乐联动 / Dictation Music Bridge

1. 将「听写音乐联动.app」拖到旁边的 Applications 文件夹。
2. 在「应用程序」中打开「听写音乐联动」，按照首次使用引导授权。
3. 播放音乐，开始 Mac 自带听写，结束后音乐会恢复。

Drag 听写音乐联动.app to Applications, then open it from Applications.
Follow the first-run permission guide. Start macOS Dictation while music is playing.
Use the waveform menu to configure players, launch at login, or quit.

源码和使用说明 / Source and documentation
https://github.com/mumuwen666/dictation-music-bridge
INSTRUCTIONS
if [[ "$distribution" == unsigned ]]; then
    cat >> "$contents/安装说明.txt" <<'INSTRUCTIONS'

此版本使用本地临时签名，尚未经过 Apple 公证。
This build is ad hoc signed and has not been notarized by Apple.
INSTRUCTIONS
elif [[ "$distribution" == signed ]]; then
    cat >> "$contents/安装说明.txt" <<'INSTRUCTIONS'

此版本已使用 Developer ID 签名，尚未经过 Apple 公证。
This build is Developer ID signed and has not been notarized by Apple.
INSTRUCTIONS
fi
if [[ "$distribution" != notarized ]]; then
    cat >> "$contents/安装说明.txt" <<'INSTRUCTIONS'
如 macOS 阻止打开，在确认来源后进入「系统设置 → 隐私与安全性」选择「仍要打开」。
If macOS blocks it, verify its source and use System Settings → Privacy & Security → Open Anyway.
INSTRUCTIONS
fi

hdiutil create -quiet -format UDZO -volname '听写音乐联动' -srcfolder "$contents" "$stage/$filename"
if [[ "$distribution" != unsigned ]]; then
    codesign --sign "$SIGN_IDENTITY" --timestamp "$stage/$filename"
    codesign --verify --strict "$stage/$filename"
fi
if [[ "$distribution" == notarized ]]; then
    xcrun notarytool submit "$stage/$filename" --keychain-profile "$NOTARY_PROFILE" --wait \
        --output-format json > "$stage/notarization.json"
    notary_status="$(plutil -extract status raw -o - "$stage/notarization.json")"
    [[ "$notary_status" == Accepted ]] || fail "Apple notarization status: $notary_status"
    xcrun stapler staple "$stage/$filename"
    xcrun stapler validate "$stage/$filename"
fi
hdiutil verify -quiet "$stage/$filename"
(cd -- "$stage" && shasum -a 256 "$filename") > "$stage/$filename.sha256"
mv -n -- "$stage/$filename" "$output_dir/"
[[ ! -e "$stage/$filename" ]] || fail "Output already exists: $image"
mv -n -- "$stage/$filename.sha256" "$output_dir/"
[[ ! -e "$stage/$filename.sha256" ]] || fail "Output already exists: $checksum"
printf 'Packaged %s\n' "$image"
