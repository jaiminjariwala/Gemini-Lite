#!/bin/bash
set -euo pipefail
dest="$1/Contents/XPCServices/GeminiLiteKeychain.xpc"
mkdir -p "$dest/Contents/MacOS"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.geminilite.Keychain</string>
<key>CFBundleDisplayName</key><string>Gemini Lite Keychain</string>
<key>CFBundleName</key><string>Gemini Lite Keychain</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleExecutable</key><string>GeminiLiteKeychain</string>
<key>CFBundleVersion</key><string>1</string>
<key>XPCService</key><dict>
  <key>ServiceType</key><string>Application</string>
  <!-- Use the app's unlocked login keychain instead of a separate audit session. -->
  <key>JoinExistingSession</key><true/>
</dict>
</dict></plist>
PLIST
# Compile independently of SwiftPM and the chat/editor resources so ordinary
# application rebuilds never change the Keychain client's code directory.
xcrun clang -mmacosx-version-min=14.0 -O2 -fobjc-arc -DVAULT_SERVICE \
  -ISources/LoginKeychain/include Sources/LoginKeychain/{LoginKeychain.c,Vault.m} \
  -framework Foundation -framework Security -o "$dest/Contents/MacOS/GeminiLiteKeychain"
scripts/sign-app.sh "$dest" dev.geminilite.Keychain
