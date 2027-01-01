#!/bin/bash
# TinyASR kutubxonasini manbadan qayta yig'adi -> vendor/tinyasr (odatda kerak emas, tayyori repoda bor).
# Rust bo'lmasa vaqtinchalik papkaga yuklanadi va oxirida o'chiriladi.
#   ./scripts/build_tinyasr.sh [commit]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMIT="${1:-82df8aaa266baacd80f54f80459028dd24e55b31}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if ! command -v cargo >/dev/null 2>&1; then
    export RUSTUP_HOME="$TMP/rustup" CARGO_HOME="$TMP/cargo"
    curl -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal
    export PATH="$CARGO_HOME/bin:$PATH"
fi
# Repoda barcha tillar modeli bor (yuzlab MB) — faqat kodni olamiz
git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$TMP/src"
cd "$TMP/src"
git sparse-checkout set --no-cone '/*' '!/models/' '!/web/'
git checkout -q "$COMMIT"
cargo build --release --features c-api
strip -S target/release/libtinyasr.a
cp target/release/libtinyasr.a include/tinyasr.h LICENSE "$ROOT/vendor/tinyasr/"
echo "Tayyor: $ROOT/vendor/tinyasr"
