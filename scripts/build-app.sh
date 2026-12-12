#!/bin/bash
# June Jotter をビルドし、build/June Jotter.app にまとめて署名する
# 署名に使う証明書の名前は JJ_SIGN_IDENTITY で変えられる
# JJ_CONFIG=debug でデバッグビルドにする
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${JJ_SIGN_IDENTITY:-June Jotter Dev}"
config="${JJ_CONFIG:-release}"
app="build/June Jotter.app"

swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)/JuneJotter"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/JuneJotter"
cp Resources/Info.plist "$app/Contents/Info.plist"

if security find-identity -v -p codesigning | grep -q "\"$identity\""; then
  codesign --force --options runtime --sign "$identity" "$app"
else
  echo "証明書「${identity}」がないため、アドホック署名にします。" >&2
  echo "画面収録の許可は、ビルドのたびに外れます。README の手順で証明書を作ってください。" >&2
  codesign --force --sign - "$app"
fi

echo "$app"
