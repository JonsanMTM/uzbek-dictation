#!/bin/bash
# RubaiSTT Dictation — bir buyruqli o'rnatuvchi (macOS 13+, Apple Silicon). Qo'shimcha dastur kerak emas:
#   curl -fsSL https://raw.githubusercontent.com/JonsanMTM/uzbek-dictation/main/setup.sh | bash
# Yangilash uchun ham shu buyruq. Repodan ishlatilsa:
#   ./setup.sh            tayyor ilovani o'rnatadi
#   ./setup.sh --build    ilovani manbadan yig'adi (Xcode Command Line Tools kerak)
set -euo pipefail

VERSION="v2.0"
APP_SHA="3a70909d3d2aaf1521ccdbba9047e57f8a228e8324d738c4410f91b99d1601d2"   # RubaiSTT-Dictation.zip
RELEASE="${RUBAI_RELEASE_URL:-https://github.com/JonsanMTM/uzbek-dictation/releases/download/$VERSION}"
# Zaxira manba: model release'dan olinmasa. Versiya kutubxonaga mos holda qotirilgan.
HF="${RUBAI_HF_URL:-https://huggingface.co/TelegramMessenger/TinyASR/resolve/688bb321efd4609a4ff1378647faba0a6ce4e48e/models}"

MODELDIR="$HOME/rubai-stt/models"
APPDIR="$HOME/Applications"
APP="$APPDIR/RubaiSTT Dictation.app"
PLIST="$HOME/Library/LaunchAgents/com.rubaistt.dictation.plist"
TMP=""

die() { echo "❌ $*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

# download <fayl> <sha256> <url>... — birinchi to'g'ri nusxani oladi
download() {
    local out="$1" want="$2" url; shift 2
    for url in "$@"; do
        if curl -fL --retry 3 --connect-timeout 15 --progress-bar -o "$out" "$url" && [ "$(sha "$out")" = "$want" ]; then
            return 0
        fi
        rm -f "$out"
    done
    return 1
}

# model <nom> <.gz sha256> <ochilgan fayl sha256>
model() {
    local dst="$MODELDIR/$1"
    if [ -f "$dst" ] && [ "$(sha "$dst")" = "$3" ]; then echo "==> $1 joyida ✓"; return 0; fi
    echo "==> $1 yuklanmoqda..."
    download "$TMP/$1.gz" "$2" "$RELEASE/$1.gz" "$HF/$1.gz" \
        || die "$1 yuklanmadi. Internetni tekshirib, buyruqni qayta ishga tushiring."
    gunzip -c "$TMP/$1.gz" > "$dst.part"
    mv -f "$dst.part" "$dst"
}

stop_app() {
    launchctl unload "$PLIST" 2>/dev/null || true
    pkill -x RubaiSTTDictation 2>/dev/null || true
    for _ in 1 2 3 4 5 6; do pgrep -x RubaiSTTDictation >/dev/null || return 0; sleep 0.5; done
    pkill -9 -x RubaiSTTDictation 2>/dev/null || true   # qotib qolgan bo'lsa
}

wait_app() {
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x RubaiSTTDictation >/dev/null && return 0; sleep 0.5; done
    return 1
}

main() {
    echo "==> RubaiSTT Dictation $VERSION o'rnatilmoqda"

    # 1) Talablar
    [ "$(uname -s)" = Darwin ] || die "Bu ilova faqat macOS uchun."
    [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || die "Apple Silicon (M1 va undan yangi) Mac kerak."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ] || die "macOS 13 yoki undan yangisi kerak."
    [ "$(id -u)" != 0 ] || die "sudo'siz ishga tushiring."

    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    mkdir -p "$MODELDIR" "$APPDIR" "$(dirname "$PLIST")"

    # 2) Hammasi avval vaqtinchalik papkaga — xato bo'lsa, eski ilova joyida qoladi
    local new="$TMP/RubaiSTT Dictation.app"
    if [ "${1:-}" = "--build" ]; then
        xcode-select -p >/dev/null 2>&1 || die "Manbadan yig'ish uchun: xcode-select --install"
        bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/src/build.sh" "$new"
    else
        echo "==> Ilova yuklanmoqda..."
        download "$TMP/app.zip" "$APP_SHA" "$RELEASE/RubaiSTT-Dictation.zip" \
            || die "Ilova yuklanmadi. Internetni tekshirib, buyruqni qayta ishga tushiring."
        ditto -x -k "$TMP/app.zip" "$TMP"
    fi
    [ -x "$new/Contents/MacOS/RubaiSTTDictation" ] || die "Ilova to'liq emas."

    # Model (~41 MB): o'zbekcha TinyASR + nutqni aniqlovchi Silero VAD
    model uz.tzf 28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546 \
                 1d792a998e99f902e9fb5222efcbf9c0672bcd933f7b547f796dc5e29586058a
    model silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13 \
                          f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31

    # 3) Ilovani almashtirish
    stop_app
    rm -rf "$APP"
    ditto "$new" "$APP"

    # 4) Avto-ishga tushish (login'da, open orqali — TCC to'g'ri bog'lanishi uchun)
    cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.rubaistt.dictation</string>
  <key>ProgramArguments</key>
  <array><string>/usr/bin/open</string><string>$APP</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
</dict></plist>
PL
    launchctl load "$PLIST" 2>/dev/null || true
    if ! wait_app; then
        open "$APP" || true
        wait_app || die "Ilova o'rnatildi, lekin ishga tushmadi. Qo'lda oching: $APP"
    fi

    cat <<'MSG'

✅ O'rnatildi va ishga tushdi! Menyu-barda mikrofon ikonkasi ko'rinadi.

OXIRGI QADAM — ruxsatlar (macOS talabi, ularni faqat o'zingiz yoqa olasiz):
  1. System Settings > Privacy & Security > Accessibility → "RubaiSTT Dictation" ni yoqing
     (yangilashdan keyin ishlamasa: "−" bilan olib tashlab, "+" bilan qayta qo'shing)
  2. Birinchi yozuvda mikrofon so'ralsa — ruxsat bering

Ishlatish: ⌃⌥ ni bosib turib gapiring   yoki   ⌃⌥D → gapiring → ⌃⌥D
Alifbo (eski/yangi): ⌃⌥A
MSG
}

# Hammasi funksiyada: `curl | bash` yarmida uzilsa, chala skript bajarilmaydi
main "$@"
