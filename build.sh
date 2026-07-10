#!/usr/bin/env bash
set -e

APP="Screenshots.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
CERT_NAME="Screenshots Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Ad-hoc signing (--sign -) produces a new CDHASH on every rebuild, which
# causes macOS to revoke the Screen Recording TCC grant each time.
# A persistent self-signed certificate keeps the signing identity stable.
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$CERT_NAME\""; then
    echo "▶  Creating self-signed code signing certificate (one-time)…"
    TD=$(mktemp -d)

    cat > "$TD/cert.conf" << EOF
[req]
default_bits       = 2048
default_md         = sha256
prompt             = no
distinguished_name = dn
x509_extensions    = exts

[dn]
CN = $CERT_NAME

[exts]
keyUsage             = critical,digitalSignature
extendedKeyUsage     = critical,codeSigning
basicConstraints     = critical,CA:FALSE
subjectKeyIdentifier = hash
EOF

    # Use system LibreSSL (/usr/bin/openssl) — macOS Security framework requires
    # a PKCS12 MAC it can verify; OpenSSL 3.x default produces an incompatible one.
    # A non-empty passphrase is also required (empty passphrase causes MAC rejection).
    /usr/bin/openssl req -new -x509 -days 3650 -newkey rsa:2048 -nodes \
        -config "$TD/cert.conf" \
        -keyout "$TD/key.pem" \
        -out    "$TD/cert.pem" 2>/dev/null

    /usr/bin/openssl pkcs12 -export \
        -in     "$TD/cert.pem" \
        -inkey  "$TD/key.pem" \
        -out    "$TD/signing.p12" \
        -passout pass:screenshots 2>/dev/null

    # Import into login keychain and allow codesign to use the key without prompting
    security import "$TD/signing.p12" \
        -k "$KEYCHAIN" -P "screenshots" -T /usr/bin/codesign -A

    # Trust the cert as a root for code signing
    security add-trusted-cert -r trustRoot \
        -k "$KEYCHAIN" "$TD/cert.pem"

    rm -rf "$TD"
    echo "✅  Certificate '$CERT_NAME' added to keychain."
fi

echo "▶  Building…"
swift build -c release

echo "▶  Assembling app bundle…"
rm -rf "$APP"
mkdir -p "$MACOS"

cp .build/release/Screenshots "$MACOS/Screenshots"
cp Resources/Info.plist        "$CONTENTS/Info.plist"

codesign --force --deep --sign "$CERT_NAME" "$APP"

echo ""
echo "✅  $APP is ready."
echo ""
echo "First run:"
echo "  open $APP"
echo ""
echo "Permissions you will be asked to grant (once):"
echo "  • Screen Recording — System Settings › Privacy & Security › Screen Recording"
echo ""
echo "Hot key:  ⌘ Shift 1"
