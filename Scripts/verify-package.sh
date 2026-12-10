#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -gt 1 ]]; then
    printf '用法：%s [ZIP 路径]\n' "$0" >&2
    exit 2
fi
archive="${1:-$root/dist/Minori-macOS.zip}"
if [[ $archive != /* ]]; then
    archive="$PWD/$archive"
fi

require_file() {
    if [[ ! -s $1 ]]; then
        printf '文件缺失或为空：%s\n' "$1" >&2
        exit 1
    fi
}

require_file "$archive"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT

ditto -x -k "$archive" "$temp/unpacked"
app="$temp/unpacked/花里实乃理.app"
plist="$app/Contents/Info.plist"
source_plist="$root/Packaging/Info.plist"
plutil -lint "$plist"

for key in CFBundleExecutable CFBundleIdentifier CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion; do
    packaged_value="$(plutil -extract "$key" raw -expect string "$plist")"
    expected_value="$(plutil -extract "$key" raw -expect string "$source_plist")"
    if [[ $packaged_value != "$expected_value" ]]; then
        printf '应用包的 %s 为 %s，预期是 %s。\n' "$key" "$packaged_value" "$expected_value" >&2
        exit 1
    fi
done

executable="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")"
lipo "$executable" -verify_arch arm64 x86_64
minimum_system="$(plutil -extract LSMinimumSystemVersion raw "$plist")"
for arch in arm64 x86_64; do
    built_minimum="$(xcrun vtool -arch "$arch" -show-build "$executable" | awk '$1 == "minos" { print $2 }')"
    if [[ $built_minimum != "$minimum_system" ]]; then
        printf '%s 可执行文件的最低 macOS 版本为 %s，预期是 %s。\n' "$arch" "$built_minimum" "$minimum_system" >&2
        exit 1
    fi
done
codesign --verify --strict --verbose "$app"

resources="$app/Contents/Resources"
require_file "$resources/Pet.icns"
require_file "$resources/GPUAskPass"
test -x "$resources/GPUAskPass"
sh -n "$resources/GPUAskPass"
for voice in "$root/Assets/Voice/"*.wav; do
    packaged_voice="$resources/Voice/${voice##*/}"
    cmp "$voice" "$packaged_voice"
    afinfo "$packaged_voice" > /dev/null
done

# Launch only the preview modes, which need neither windows nor user data.
"$executable" --render "$temp/png"
"$executable" --gifs "$temp/gif"
require_file "$temp/png/实乃理-休息.png"
require_file "$temp/png/实乃理-专注.png"
require_file "$temp/gif/实乃理-专注.gif"

printf '已验证应用包：%s\n' "$archive"
