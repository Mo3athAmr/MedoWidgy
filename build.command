#!/bin/bash
# يبني MedoWidgy على الماك ويحط ملف IPA في سطح المكتب.
#   bash build.command        يبني النسخة
#   bash build.command test   يشغّل الاختبارات على المحاكي (اختياري)
#   bash build.command showcase   يصوّر القوالب والشاشات في build/showcase
set -uo pipefail
cd "$(dirname "$0")" || exit 1
OUT="$HOME/Desktop/Widgety"
LOG="$PWD/build/last-build.log"
mkdir -p build "$OUT" || { echo "✗ ما قدرت أكتب في سطح المكتب. اسمح للترمنال من System Settings ثم Privacy ثم Files and Folders."; exit 1; }
: > "$LOG"

fail() { echo; echo "✗ $1"; echo "FAILED: $1" >> "$LOG"; exit 1; }

# Xcode: نستخدم التطبيق نفسه حتى لو الترمنال مربوط بأدوات سطر الأوامر فقط
if ! xcodebuild -version >/dev/null 2>&1; then export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"; fi
INFO=$(xcodebuild -version 2>&1) || {
  echo "$INFO" | tee -a "$LOG"
  fail "Xcode يحتاج تجهيز مرة وحدة. شغّل هذا ثم أعد المحاولة:  sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch"
}
{ echo "$INFO"; sw_vers; uname -m; } >> "$LOG" 2>&1
MAJOR=$(echo "$INFO" | awk 'NR==1{split($2,v,".");print v[1]}')
echo "• $(echo "$INFO" | head -1)"
[ "${MAJOR:-0}" -ge 26 ] || fail "لازم Xcode 26 أو أحدث، والموجود أقدم. حدّثه من App Store."
SDK=$(xcrun --sdk iphoneos --show-sdk-version 2>>"$LOG") || fail "حزمة iOS ناقصة. شغّل:  xcodebuild -downloadPlatform iOS"
echo "• iOS SDK $SDK"

# XcodeGen يحوّل project.yml إلى مشروع. إذا مو موجود ننزله من صفحته الرسمية داخل المجلد
export PATH="$PATH:/usr/local/bin:/opt/homebrew/bin:/opt/local/bin"
GEN=$(command -v xcodegen || true)
if [ -z "$GEN" ]; then
  GEN="$PWD/build/tools/xcodegen/bin/xcodegen"
  if [ ! -x "$GEN" ]; then
    echo "• ينزّل XcodeGen (أول مرة فقط)"
    mkdir -p build/tools
    curl -fsSL -o build/tools/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip && unzip -qo build/tools/xcodegen.zip -d build/tools || fail "ما قدر ينزّل XcodeGen. تأكد من النت."
    chmod +x "$GEN"
  fi
fi
# خطوط مفتوحة من مكتبة Google، تنزل مرة وحدة. وأي خط تحطه في مجلد MyFonts ينضاف معها
FONTS="Resources/Fonts"
fetch() {
  local file="$FONTS/$(basename "$1")"
  [ -s "$file" ] && return
  curl -fsSL -m 60 -o "$file.part" "https://raw.githubusercontent.com/google/fonts/main/ofl/$1" 2>>"$LOG" && mv "$file.part" "$file" || { rm -f "$file.part"; echo "font skipped: $1" >> "$LOG"; }
}
[ -f "$FONTS/Poppins-Bold.ttf" ] || echo "• ينزّل الخطوط (أول مرة فقط)"
for F in almarai/Almarai-Regular.ttf almarai/Almarai-Bold.ttf almarai/Almarai-ExtraBold.ttf \
  tajawal/Tajawal-Regular.ttf tajawal/Tajawal-Medium.ttf tajawal/Tajawal-Black.ttf \
  ibmplexsansarabic/IBMPlexSansArabic-Regular.ttf ibmplexsansarabic/IBMPlexSansArabic-Medium.ttf ibmplexsansarabic/IBMPlexSansArabic-Bold.ttf \
  amiri/Amiri-Regular.ttf amiri/Amiri-Bold.ttf lalezar/Lalezar-Regular.ttf rakkas/Rakkas-Regular.ttf \
  arefruqaa/ArefRuqaa-Regular.ttf arefruqaa/ArefRuqaa-Bold.ttf \
  bebasneue/BebasNeue-Regular.ttf anton/Anton-Regular.ttf dmserifdisplay/DMSerifDisplay-Regular.ttf \
  righteous/Righteous-Regular.ttf pacifico/Pacifico-Regular.ttf \
  poppins/Poppins-Regular.ttf poppins/Poppins-Medium.ttf poppins/Poppins-Bold.ttf; do fetch "$F"; done
if ls MyFonts/*.[ot]tf >/dev/null 2>&1; then
  cp MyFonts/*.[ot]tf "$FONTS/" && echo "• خطوطك: $(ls MyFonts/*.[ot]tf | wc -l | tr -d ' ') ملف"
fi
"$GEN" generate --quiet >> "$LOG" 2>&1 || { tail -20 "$LOG"; fail "ما قدر يجهز المشروع."; }

if [ "${1:-}" = "test" ] || [ "${1:-}" = "showcase" ]; then
  ID=$(xcrun simctl list devices available | grep -E 'iPhone.*Pro' | grep -oE '[0-9A-F]{8}-[0-9A-F-]{27}' | head -1)
  [ -n "$ID" ] || fail "ما فيه محاكي iPhone. شغّل:  xcodebuild -downloadPlatform iOS"
  mkdir -p build/shots build/showcase
  ONLY=()
  if [ "$1" = "showcase" ]; then
    # الأمثلة تنحسب من الوقت الحالي، فنختار منطقة ساعتها الآن العصر عشان يطلع المغرب وقت المغرب. الأندية على وقت الرياض
    export TEST_RUNNER_SHOWCASE_DIR="$PWD/build/showcase"
    if [ -z "${2:-}" ]; then bash "$0" showcase testClubs; for T in testTemplates testLive testScreens; do bash "$0" showcase $T || exit 1; done; exit 0; fi
    ONLY=(-only-testing:"WidgetyTests/ShowcaseTests/$2")
    if [ "$2" != "testClubs" ]; then
      for Z in America/New_York America/Chicago America/Los_Angeles Pacific/Honolulu Pacific/Auckland Asia/Tokyo Asia/Bangkok Asia/Karachi Asia/Riyadh Europe/Paris Atlantic/Azores America/Sao_Paulo; do
        H=$(TZ=$Z date +%H); case $H in 15|16) export TEST_RUNNER_TZ=$Z;; esac
      done
    fi
  fi
  echo "• يختبر على المحاكي، ياخذ دقائق"
  TEST_RUNNER_SHOTS_DIR="$PWD/build/shots" xcodebuild -project Widgety.xcodeproj -scheme Widgety -destination "platform=iOS Simulator,id=$ID" \
    -derivedDataPath build/sim CODE_SIGN_IDENTITY=- ${ONLY[@]+"${ONLY[@]}"} test >> "$LOG" 2>&1
  CODE=$?
  grep -E "error:|Executed [0-9]+ test" "$LOG" | sort -u | tail -40
  [ $CODE -eq 0 ] && echo "✓ الاختبارات ناجحة" || fail "فيه اختبارات فشلت. قل لـ Claude يقرأ السجل."
  exit 0
fi

echo "• يبني، أول مرة تطول شوي"
START=$(date +%s)
xcodebuild -project Widgety.xcodeproj -scheme Widgety -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build/ios CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build >> "$LOG" 2>&1 || {
  grep -E "error:" "$LOG" | sort -u | head -40
  fail "البناء فشل. قل لـ Claude «فشل البناء» وهو يقرأ السجل من المجلد."
}

rm -rf build/Payload && mkdir -p build/Payload && cp -R build/ios/Build/Products/Release-iphoneos/Widgety.app build/Payload/ || fail "ما لقيت التطبيق بعد البناء."
APP="build/Payload/Widgety.app"; EXT="$APP/PlugIns/WidgetyWidget.appex"; PB=/usr/libexec/PlistBuddy
# أدوات التوقيع الجانبي تقرأ App Group من التوقيع المبدئي ومن Info.plist
GROUP=$($PB -c "Print :AppGroupBase" "$APP/Info.plist")
for N in Widgety WidgetyWidget; do sed "s/\$(APP_GROUP)/$GROUP/" "$N.entitlements" > "build/$N.entitlements"; done
for B in "$EXT" "$APP"; do
  $PB -c "Add :ALTAppGroups array" -c "Add :ALTAppGroups:0 string $GROUP" "$B/Info.plist" >> "$LOG" 2>&1 || fail "تعديل Info.plist فشل."
done
codesign --force --sign - --timestamp=none --entitlements build/WidgetyWidget.entitlements "$EXT" >> "$LOG" 2>&1 \
  && codesign --force --sign - --timestamp=none --entitlements build/Widgety.entitlements "$APP" >> "$LOG" 2>&1 \
  && codesign --verify --deep --strict "$APP" >> "$LOG" 2>&1 || { tail -5 "$LOG"; fail "التوقيع المبدئي فشل."; }

VERSION=$($PB -c "Print :CFBundleShortVersionString" "$APP/Info.plist")
IPA="$OUT/MedoWidgy-$VERSION-$(date +%Y%m%d-%H%M).ipa"
(cd build && rm -f Widgety.ipa && zip -qry Widgety.ipa Payload) && cp build/Widgety.ipa "$IPA" || fail "ما قدر يحفظ الملف."
echo "SUCCEEDED: $IPA" >> "$LOG"
echo; echo "✓ جاهز خلال $(( $(date +%s) - START )) ثانية: سطح المكتب ثم Widgety ثم $(basename "$IPA")"
open -R "$IPA"
