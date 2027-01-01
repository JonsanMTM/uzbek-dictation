# 🎙️ RubaiSTT Dictation — O'zbekcha ovozli yozuv (macOS)

Istalgan ilovada (Telegram, Messages, brauzer, hujjat — qayerda kursor bo'lsa) **⌃⌥D** bosib o'zbekcha gapiring — matn avtomatik o'sha joyga lotin alifbosida (eski yoki yangi — o'zingiz tanlaysiz) yoziladi.

macOS'ning o'rnatilgan diktovkasi kabi, lekin **o'zbek tili uchun maxsus**, **butunlay oflayn** (internetsiz), va **bepul**.

> System-wide Uzbek speech-to-text dictation for macOS. Press **⌃⌥D** anywhere, speak Uzbek, and the transcribed text is typed into the focused field. Powered by the Uzbek [TinyASR](https://github.com/dkaraush/tinyasr) model running locally on the CPU. Press **⌃⌥A** to switch between the old (sh, o') and new (ş, ö) Latin alphabets. Fully offline.

---

## ✨ Xususiyatlar / Features

- 🌐 **Tizim bo'ylab** — istalgan ilovada ishlaydi (global hotkey **⌃⌥D**)
- 🔤 **Ikki alifbo** — eski (`sh, ch, o', g'`) va yangi (`ş, ç, ö, ğ`), **⌃⌥A** bilan almashadi
- ⚡ **Tez** — matn gapirish bilan birga, o'rtacha ~0,2 soniya kechikib chiqadi
- 🔌 **To'liq oflayn** — hech qanday server/internet kerak emas, ovoz qurilmangizdan chiqmaydi
- 🪶 **Yengil** — model ~40 MB; 3 daqiqa ishlatilmasa RAM'dan bo'shaydi

## 📋 Talablar / Requirements

- macOS 13+ (**Apple Silicon** — M1/M2/M3/M4/M5)
- ~50 MB disk

## 🚀 O'rnatish / Install

Terminal'ga shu bitta buyruqni yozing (Xcode, Homebrew yoki git kerak emas):

```bash
curl -fsSL https://raw.githubusercontent.com/JonsanMTM/uzbek-dictation/main/setup.sh | bash
```

U tayyor ilova va modelni yuklab tekshiradi, o'rnatadi, ishga tushiradi va login'da avto-ishga tushishni sozlaydi. Yangilash uchun ham shu buyruq.

Manbadan yig'ish (ishlab chiquvchilar uchun, `xcode-select --install` kerak): reponi klonlab, `./setup.sh --build`. Yangi versiya chiqarish: `scripts/release.sh`.

### Oxirgi qadam — Accessibility ruxsati

Matn avtomatik yozilishi va ⌃⌥ ni bosib turish ishlashi uchun bir marta ruxsat bering:

1. **System Settings → Privacy & Security → Accessibility**
2. **"RubaiSTT Dictation"** ni qo'shing (`+`) va **yoqing** ✅

Birinchi yozishda **mikrofon** ruxsati ham so'raladi — ruxsat bering.

## 🎯 Ishlatish / Usage

1. Istalgan joyda kursorni yozish maydoniga qo'ying
2. **⌃⌥ (Control+Option) ni bosib turib gapiring** — matn gapirayotganingizda yoziladi, qo'yib yuborsangiz tugaydi
3. Yoki qo'lsiz: **⌃⌥D** bosing → 🔴 gapiring → **⌃⌥D** yana bosing

Model oxirgi so'zlarni aniqlashtirib, o'zi tuzatib boradi. Shu payt sichqonchani bossangiz yoki o'zingiz yozsangiz, avvalgi matnga qaytib tegmaydi.

Alifboni **⌃⌥A** yoki menyu-bardagi 🎙️ ikonadan almashtiring. Yozish paytida ham almashtirsa bo'ladi; tanlov eslab qolinadi.

## ⚠️ Eslatma / Notes

- Ilova **ad-hoc imzolangan** (Apple Developer sertifikati yo'q). Shuning uchun yangi versiyaga o'tganda Accessibility ruxsatini yangilash kerak bo'lishi mumkin. Brauzerdan yuklangan zip'ni Gatekeeper bloklashi mumkin — yuqoridagi buyruqdan foydalaning.
- Faqat **Apple Silicon** (kutubxona arm64 uchun yig'ilgan). Intel Mac'lar sinalmagan.

## 🛠 Texnik tafsilotlar

- **Model:** [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) `uz` (INT4 Zipformer), tinish belgilari va bosh harflar bilan
- **Inference:** `vendor/tinyasr/libtinyasr.a` (CPU, commit `82df8aa`). Yangilash: `scripts/build_tinyasr.sh` (Rust'ni vaqtincha yuklab, oxirida o'chiradi)
- **Alifbo:** model yangi alifboda yozadi, eskisiga `src/engine.swift` o'giradi
- **UI:** Swift / AppKit, menyu-bar (LSUIElement), global hotkey Carbon orqali
- **Matn kiritish:** jonli, klaviatura hodisalari (CGEvent) orqali — Accessibility ruxsati kerak

## 📄 Litsenziya

MIT (`LICENSE`). TinyASR (kutubxona va model) — Apache 2.0 (`vendor/tinyasr/LICENSE`), Silero VAD — MIT.

## 🙏 Minnatdorchilik

- [TinyASR](https://github.com/dkaraush/tinyasr) va o'zbekcha modelga hissa qo'shgan [kotib.ai](https://kotib.ai/)
- [Silero VAD](https://github.com/snakers4/silero-vad)
