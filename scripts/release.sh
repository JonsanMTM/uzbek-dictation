#!/bin/bash
# GitHub Release uchun tayyor ilovani yig'adi -> dist/RubaiSTT-Dictation.zip
# Keyin: 1) setup.sh dagi VERSION va APP_SHA ni yangilang  2) zip'ni shu nomli release'ga yuklang.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
rm -rf "$DIST"; mkdir -p "$DIST"
bash "$ROOT/src/build.sh" "$DIST/RubaiSTT Dictation.app"
ditto -c -k --norsrc --keepParent "$DIST/RubaiSTT Dictation.app" "$DIST/RubaiSTT-Dictation.zip"
shasum -a 256 "$DIST/RubaiSTT-Dictation.zip"
