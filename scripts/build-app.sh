#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d ExcalidrawWeb/node_modules ]; then npm ci --prefix ExcalidrawWeb --no-audit --no-fund; fi
npm run build --prefix ExcalidrawWeb
swift build -c release
installed="$PWD/.build/Gemini Lite.app"
staging="$(mktemp -d "$PWD/.build/.gemini-app.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
app="$staging/Gemini Lite.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/GeminiLite "$app/Contents/MacOS/GeminiLite"
cp -R .build/release/GeminiLite_GeminiLite.bundle "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.codexlite.native</string>
<key>CFBundleName</key><string>Gemini Lite</string>
<key>CFBundleDisplayName</key><string>Gemini Lite</string>
<key>CFBundleIconFile</key><string>GeminiLite</string>
<key>CFBundleExecutable</key><string>GeminiLite</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Read selected Pages, Numbers, and Keynote documents by exporting a temporary PDF for attachment analysis.</string>
<key>NSMicrophoneUsageDescription</key><string>Dictate messages into the composer. Audio is processed by Apple's on-device speech transcription.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Convert your spoken message to editable text.</string>
</dict></plist>
PLIST
swift scripts/make-icon.swift "$app/Contents/Resources/GeminiLite.icns"
bash scripts/build-vault.sh "$app"
# A private XPC audit session breaks noninteractive Keychain writes (-25293).
vault_plist="$app/Contents/XPCServices/GeminiLiteKeychain.xpc/Contents/Info.plist"
if [[ "$(plutil -extract XPCService.JoinExistingSession raw -expect bool "$vault_plist")" != true ]]; then
  echo "Keychain helper must join the app's login session" >&2
  exit 1
fi
scripts/sign-app.sh "$app"
# Keep the installed bundle intact until the replacement is fully signed.
if [[ -d "$installed" ]]; then mv "$installed" "$staging/previous.app"; fi
if ! mv "$app" "$installed"; then
  if [[ -d "$staging/previous.app" ]]; then
    if ! mv "$staging/previous.app" "$installed"; then
      trap - EXIT
      printf 'Previous app preserved at %s\n' "$staging/previous.app" >&2
    fi
  fi
  exit 1
fi
printf 'Built: %s\n' "$installed"
du -sh "$installed"
