#!/usr/bin/env bash
# Create a stable self-signed code-signing identity so macOS keeps the
# Microphone + Accessibility grants across rebuilds (ad-hoc signing changes the
# code hash every build and silently revokes them). Idempotent.
set -euo pipefail

IDENTITY="UtterMutter Local Signing"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    echo "✓ signing identity already exists: $IDENTITY"
    exit 0
fi

KC="$(security default-keychain -d user | tr -d ' "')"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/ext.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $IDENTITY
[v3]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/ext.cnf" >/dev/null 2>&1
# -legacy: OpenSSL 3 defaults produce a PKCS12 MAC that Apple's importer
# rejects; legacy algorithms import cleanly.
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/id.p12" -passout pass:uttermutter -name "$IDENTITY" >/dev/null 2>&1

# -A lets codesign use the key without a per-sign prompt.
security import "$TMP/id.p12" -k "$KC" -P uttermutter -T /usr/bin/codesign -A

echo "✓ created self-signed code-signing identity: $IDENTITY"
echo "  Rebuilds now keep Microphone + Accessibility grants."
