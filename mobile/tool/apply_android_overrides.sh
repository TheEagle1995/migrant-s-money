#!/usr/bin/env bash
# `flutter create` platforma fayllarini o'z shablonlari bilan qayta yozadi.
# Bu skript bizning fayllarni ustiga qaytaradi. CI va lokal build'da bir xil ishlaydi.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d android ]; then
  echo "android/ yo'q — avval ishga tushiring:"
  echo "  flutter create --platforms=android --org uz.chiroq ."
  exit 1
fi

# --no-sms: SMS ruxsatisiz test manifesti. Play Protect chetdan o'rnatilgan
# va SMS o'qiydigan ilovani bloklaydi, shuning uchun sinash uchun shu variant.
MANIFEST="AndroidManifest.xml"
if [ "${1:-}" = "--no-sms" ]; then
  MANIFEST="AndroidManifest.nosms.xml"
  echo "DIQQAT: SMS ruxsatisiz test varianti quriladi."
fi

cp -v "android_overrides/app/src/main/$MANIFEST" \
      android/app/src/main/AndroidManifest.xml

mkdir -p android/app/src/main/kotlin/uz/chiroq
cp -v android_overrides/app/src/main/kotlin/uz/chiroq/*.kt \
      android/app/src/main/kotlin/uz/chiroq/

# flutter create boshqa paket nomida MainActivity yaratgan bo'lsa — olib tashlaymiz
find android/app/src/main/kotlin -name MainActivity.kt ! -path "*uz/chiroq/*" -delete 2>/dev/null || true

# `flutter create` standart test faylini yaratadi va u bizda mavjud bo'lmagan
# `MyApp` klassiga murojaat qiladi — analizni yiqitadi. Bizning testlar
# test/ ichida alohida fayllarda.
rm -f test/widget_test.dart

echo "Android overrides qo'llandi."
