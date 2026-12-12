#!/bin/bash
set -euo pipefail
app_path="$1"
identifier="${2:-dev.codexlite.native}"
if [[ -n "${GEMINI_LITE_SIGNING_IDENTITY:-}" ]]; then
  codesign --force --options runtime --identifier "$identifier" --sign "$GEMINI_LITE_SIGNING_IDENTITY" --timestamp=none "$app_path"
  exit
fi
# A private, persistent development identity avoids changing the Keychain
# designated requirement on every rebuild. Never grant access to all apps.
signing_dir="${GEMINI_LITE_SIGNING_DIR:-$HOME/Library/Application Support/GeminiLite/DevelopmentSigning}"
mkdir -p "$signing_dir"
chmod 700 "$signing_dir"
keychain_path="$signing_dir/development.keychain-db"
umask 077
if [[ ! -f "$signing_dir/password" ]]; then /usr/bin/openssl rand -base64 36 > "$signing_dir/password"; fi
signing_password="$(cat "$signing_dir/password")"
if [[ ! -f "$signing_dir/identity.p12" ]]; then
  cat > "$signing_dir/certificate.cnf" <<'CONF'
[req]
distinguished_name = identity
x509_extensions = signing
prompt = no
[identity]
CN = Gemini Lite Local Development
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
  /usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 3650 -config "$signing_dir/certificate.cnf" -keyout "$signing_dir/identity.key" -out "$signing_dir/identity.pem" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$signing_dir/identity.key" -in "$signing_dir/identity.pem" -out "$signing_dir/identity.p12" -passout file:"$signing_dir/password"
fi
if [[ ! -f "$keychain_path" ]]; then
  security create-keychain -p "$signing_password" "$keychain_path"
  security unlock-keychain -p "$signing_password" "$keychain_path"
  security import "$signing_dir/identity.p12" -k "$keychain_path" -P "$signing_password" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,codesign: -s -k "$signing_password" "$keychain_path" >/dev/null
fi
security unlock-keychain -p "$signing_password" "$keychain_path"
signing_hash="$(/usr/bin/openssl x509 -in "$signing_dir/identity.pem" -noout -fingerprint -sha1 | sed 's/.*=//;s/://g')"
codesign --force --options runtime --identifier "$identifier" --keychain "$keychain_path" --sign "$signing_hash" --timestamp=none "$app_path"
codesign --verify --deep --strict "$app_path"
