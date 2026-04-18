#!/bin/bash
# Creates a "Coderholics" self-signed code-signing certificate in your local
# keychain and signs /Applications/droidBridge.app with it.
# Run once after installing the app.

set -e

CERT_NAME="Coderholics"
APP="/Applications/droidBridge.app"

# ── 1. Check if certificate already exists ───────────────────────────────────
if security find-identity -v -p codesigning | grep -q "\"$CERT_NAME\""; then
  echo "✓ Certificate '$CERT_NAME' already exists in keychain."
else
  echo "→ Creating self-signed code-signing certificate for '$CERT_NAME'..."

  TMP=$(mktemp -d)
  CONFIG="$TMP/cert.conf"

  cat > "$CONFIG" << 'OPENSSL_EOF'
[req]
default_bits       = 2048
prompt             = no
distinguished_name = dn
x509_extensions    = v3_cs

[dn]
CN = Coderholics
O  = Coderholics

[v3_cs]
basicConstraints       = critical,CA:false
keyUsage               = critical,digitalSignature
extendedKeyUsage       = critical,codeSigning
subjectKeyIdentifier   = hash
OPENSSL_EOF

  openssl req -new -newkey rsa:2048 -days 3650 -nodes -x509 \
    -config "$CONFIG" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null

  openssl pkcs12 -export \
    -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$CERT_NAME" \
    -out "$TMP/coderholics.p12" -passout pass: 2>/dev/null

  # Import — macOS will prompt for your keychain password.
  security import "$TMP/p12" \
    -k ~/Library/Keychains/login.keychain-db \
    -T /usr/bin/codesign -P "" 2>/dev/null || \
  security import "$TMP/coderholics.p12" \
    -k ~/Library/Keychains/login.keychain-db \
    -T /usr/bin/codesign -P ""

  # Trust the certificate for code signing locally.
  security add-trusted-cert \
    -d -r trustAsRoot \
    -k ~/Library/Keychains/login.keychain-db \
    "$TMP/cert.pem"

  rm -rf "$TMP"
  echo "✓ Certificate created and trusted."
fi

# ── 2. Sign the app ───────────────────────────────────────────────────────────
if [ ! -d "$APP" ]; then
  echo "✗ $APP not found. Install droidBridge first."
  exit 1
fi

echo "→ Signing $APP with '$CERT_NAME'..."
codesign --force --deep --sign "$CERT_NAME" "$APP"
echo "✓ Signed successfully."

# ── 3. Verify ─────────────────────────────────────────────────────────────────
codesign -dv "$APP" 2>&1 | grep -E "Authority|TeamIdentifier|Identifier"
echo ""
echo "Done. droidBridge is now signed as '$CERT_NAME'."
echo "macOS Login Items will show it as from 'Coderholics'."
