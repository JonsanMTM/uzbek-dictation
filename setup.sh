#!/bin/bash
# RubaiSTT Dictation — bir buyruqli o'rnatuvchi (macOS, Apple Silicon).
#   curl -fsSL .../setup.sh | bash    yoki     ./setup.sh
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
MODELDIR="$HOME/rubai-stt/models"
# Model versiyasi vendor/tinyasr kutubxonasiga mos holda qotirilgan
HF="https://huggingface.co/TelegramMessenger/TinyASR/resolve/688bb321efd4609a4ff1378647faba0a6ce4e48e/models"

echo "==> RubaiSTT Dictation o'rnatilmoqda"

# 1) Talablar
if ! xcode-select -p >/dev/null 2>&1; then
    echo "Xcode Command Line Tools kerak. O'rnatish: xcode-select --install" >&2; exit 1
fi

# 2) Model (~41 MB): o'zbekcha TinyASR + nutqni aniqlovchi Silero VAD
fetch() {  # fayl nomi, .gz sha256
    [ -f "$MODELDIR/$1" ] && return 0
    echo "==> $1 yuklanmoqda..."
    local tmp="$MODELDIR/$1.part"
    curl -fL --progress-bar -o "$tmp.gz" "$HF/$1.gz"
    if ! echo "$2  $tmp.gz" | shasum -a 256 -c - >/dev/null 2>&1; then
        rm -f "$tmp.gz"; echo "Xato: $1 buzilgan yuklandi, qayta urinib ko'ring." >&2; exit 1
    fi
    gunzip -f "$tmp.gz" && mv "$tmp" "$MODELDIR/$1"
}
mkdir -p "$MODELDIR"
fetch uz.tzf          28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546
fetch silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13

# 3) Ilovani build qilish
echo "==> Ilova build qilinmoqda..."
bash "$ROOT/src/build.sh"

# 4) Avto-ishga tushish (login'da, open orqali — TCC to'g'ri bog'lanishi uchun)
PLIST="$HOME/Library/LaunchAgents/com.rubaistt.dictation.plist"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.rubaistt.dictation</string>
  <key>ProgramArguments</key>
  <array><string>/usr/bin/open</string><string>$HOME/Applications/RubaiSTT Dictation.app</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
</dict></plist>
PL
launchctl unload "$PLIST" 2>/dev/null || true
# `open` ochiq turgan ilovani qayta ishga tushirmaydi — eski nusxani avval yopamiz
pkill -x RubaiSTTDictation 2>/dev/null || true
for _ in 1 2 3 4 5 6; do pgrep -x RubaiSTTDictation >/dev/null || break; sleep 0.5; done
pkill -9 -x RubaiSTTDictation 2>/dev/null || true   # qotib qolgan bo'lsa
launchctl load "$PLIST"

echo ""
echo "✅ O'rnatildi! Menyu-bardagi 🎙️ ikonkani ko'rasiz."
echo ""
echo "OXIRGI QADAM — Accessibility ruxsati (matn yozish va ⌃⌥ uchun):"
echo "  System Settings > Privacy & Security > Accessibility"
echo "  → 'RubaiSTT Dictation' ni qo'shing va yoqing"
echo ""
echo "Ishlatish: ⌃⌥ ni bosib turib gapiring   yoki   ⌃⌥D  → gapiring → ⌃⌥D"
echo "Alifbo (eski/yangi): ⌃⌥A"
