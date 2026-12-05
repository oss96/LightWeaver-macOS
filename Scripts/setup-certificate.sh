#!/usr/bin/env bash
#
# Generates and installs a self-signed code-signing certificate into the user's
# login keychain.
#
# This identity supports local signing but does not grant Keychain access across
# rebuilt binaries. The app and test-account helper use Apple Development signing
# with a team identifier for persistent Keychain access.
#
# Idempotent: does nothing if "LightWeaver Development" is already installed.

set -euo pipefail

CERT_NAME="LightWeaver Development"
KEYCHAIN="${KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# Check if the certificate is already present and valid for code signing.
if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$CERT_NAME\""; then
    log "Code-signing certificate '$CERT_NAME' is already installed."
    exit 0
fi

log "Creating self-signed code-signing certificate '$CERT_NAME'..."

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

KEY_FILE="$TMPDIR/cert.key"
CERT_FILE="$TMPDIR/cert.crt"
P12_FILE="$TMPDIR/cert.p12"
P12_PASS="lightweaver-dev"

# Generate 2048-bit RSA private key and self-signed X.509 certificate valid for 10 years (3650 days).
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -subj "/CN=$CERT_NAME/O=LightWeaver" \
    -addext "extendedKeyUsage=codeSigning" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -keyout "$KEY_FILE" -out "$CERT_FILE" 2>/dev/null

# Export to PKCS#12 bundle. Note: -legacy is required for macOS security import compatibility.
openssl pkcs12 -export -legacy \
    -inkey "$KEY_FILE" \
    -in "$CERT_FILE" \
    -out "$P12_FILE" \
    -passout "pass:$P12_PASS" \
    -name "$CERT_NAME" 2>/dev/null

# Import into the user's login keychain, granting access to /usr/bin/codesign.
security import "$P12_FILE" \
    -k "$KEYCHAIN" \
    -P "$P12_PASS" \
    -T /usr/bin/codesign 2>/dev/null

# Trust this certificate for code signing in user keychain.
security add-trusted-cert \
    -p codeSign \
    -k "$KEYCHAIN" \
    "$CERT_FILE"

# Verify it is now recognized as a valid code signing identity.
if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$CERT_NAME\""; then
    log "Successfully installed and trusted '$CERT_NAME'."
else
    printf 'warning: Certificate was imported but may not appear in valid identities yet.\n' >&2
fi
