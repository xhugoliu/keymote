#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${1:-Keymote Local Dev}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$CERT_NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "==> Certificate '$CERT_NAME' already exists in login keychain."
    security find-identity -p codesigning "$KEYCHAIN" | grep -F "$CERT_NAME" || true
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

OPENSSL_BIN="$(command -v openssl)"
CONF_FILE="$TMP_DIR/codesign.cnf"
KEY_FILE="$TMP_DIR/key.pem"
CRT_FILE="$TMP_DIR/cert.pem"
P12_FILE="$TMP_DIR/cert.p12"
PASS="$(uuidgen)"

cat >"$CONF_FILE" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[dn]
CN = $CERT_NAME

[v3_codesign]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

echo "==> Generating 10-year self-signed Code Signing certificate '$CERT_NAME'..."
"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes \
    -keyout "$KEY_FILE" \
    -out "$CRT_FILE" \
    -days 3650 \
    -config "$CONF_FILE" \
    2>/dev/null

# Use legacy PKCS#12 cipher so macOS `security import` accepts OpenSSL 3 output cleanly.
if "$OPENSSL_BIN" pkcs12 -export -legacy \
    -out "$P12_FILE" \
    -inkey "$KEY_FILE" \
    -in "$CRT_FILE" \
    -passout "pass:$PASS" 2>/dev/null; then
    :
else
    "$OPENSSL_BIN" pkcs12 -export \
        -out "$P12_FILE" \
        -inkey "$KEY_FILE" \
        -in "$CRT_FILE" \
        -passout "pass:$PASS"
fi

echo "==> Importing into login keychain (authorizing /usr/bin/codesign)..."
security import "$P12_FILE" \
    -k "$KEYCHAIN" \
    -P "$PASS" \
    -T /usr/bin/codesign \
    -T /usr/bin/security

echo "==> Checking identity in login keychain..."
security find-identity -p codesigning "$KEYCHAIN" | grep -F "$CERT_NAME" || true
echo "==> Done. (Private key temp files securely removed.)"
