#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"

if [[ $# -eq 0 ]]; then
    output="dist"
    zip_name="Minori-macOS.zip"
    bundle_id="local.hanasato.minori.pet"
elif [[ $# -eq 1 && $1 == "--voice-trial" ]]; then
    output="dist/语音试用版"
    zip_name="花里实乃理-语音试用版-macOS.zip"
    bundle_id="local.hanasato.minori.pet.voice-trial"
else
    printf '用法：%s [--voice-trial]\n' "$0" >&2
    exit 2
fi

build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

destination="$output/花里实乃理.app"
app="$build/花里实乃理.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/"{Sprites,Voice}
# Keep only the cels loaded by PetArt. The render check below verifies the packaged sprites.
cp Assets/Sprites/{idle,rest-read,rest-gaze,rest-blink}.png \
    Assets/Sprites/{book-turn-{1..9},desk-work-{1..9},book-tea-{1..5}}.png \
    Assets/Sprites/{book-wave-{1..9},book-nap-{1..4},book-cheer-{1..9},book-stretch-{1..5}}.png \
    "$app/Contents/Resources/Sprites/"
cp Assets/Voice/*.wav "$app/Contents/Resources/Voice/"
install -m 0755 Scripts/gpu-askpass.sh "$app/Contents/Resources/GPUAskPass"

sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources -type f -name '*.swift' -print0)
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macosx13.0" -module-cache-path "$build/cache" \
        "${sources[@]}" -o "$build/Minori-$arch"
done
lipo -create "$build/Minori-arm64" "$build/Minori-x86_64" -output "$app/Contents/MacOS/Minori"

cp Packaging/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$bundle_id" "$app/Contents/Info.plist"

"$app/Contents/MacOS/Minori" --render "$build/art"
cp "$build/art/Pet.icns" "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$build/$zip_name"
mkdir -p "$output"
if test -d "$destination"; then
    mv "$destination" "$build/previous.app"
fi
if ! mv "$app" "$destination"; then
    if test -d "$build/previous.app"; then
        mv "$build/previous.app" "$destination"
    fi
    exit 1
fi
mkdir -p "$output/Previews"
cp "$build/art/"*.png "$output/Previews/"
mv "$build/$zip_name" "$output/"
printf '\n%s/%s\n%s/%s/%s\n' "$root" "$destination" "$root" "$output" "$zip_name"
