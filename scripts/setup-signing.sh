#!/bin/bash
# One-time, per-user setup. Never replace a key on a subsequent invocation.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
name="Finder Menu Local Signing"
config="$HOME/Library/Application Support/local.findermenu"
pin="$config/signing-identity"
mkdir -p "$config"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
keychain=$(security default-keychain -d user | sed -E 's/^[[:space:]]*"//;s/"$//')
if ! security find-certificate -c "$name" -p "$keychain" > "$work/cert.pem" 2>/dev/null; then
    if [[ -e "$pin" ]]; then
        echo "The configured identity is missing. Restore your original keychain before continuing." >&2
        exit 1
    fi
    cat > "$work/signing.cnf" <<CONF
[req]
prompt = no
distinguished_name = subject
x509_extensions = signing
[subject]
CN = $name
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONF
    openssl req -new -x509 -newkey rsa:3072 -sha256 -nodes -days 3650 \
        -config "$work/signing.cnf" -keyout "$work/key.pem" -out "$work/cert.pem"
    password=$(openssl rand -hex 24)
    openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
        -name "$name" -out "$work/identity.p12" -passout stdin <<< "$password"
    security import "$work/identity.p12" -k "$keychain" -f pkcs12 -P "$password" -x -T /usr/bin/codesign
    rm -f "$work/key.pem" "$work/identity.p12"
fi
fingerprint=$(openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
[[ "$fingerprint" =~ ^[0-9A-F]{40}$ ]]
if [[ -e "$pin" && "$(cat "$pin")" != "$fingerprint" ]]; then
    echo "The certificate differs from the configured identity. Refusing to switch." >&2
    exit 1
fi
valid() {
    security find-identity -v -p codesigning "$keychain" | grep -F "$fingerprint \"$name\"" >/dev/null
}
if ! valid; then
    security find-identity -p codesigning "$keychain" | grep -F "$fingerprint \"$name\"" >/dev/null || {
        echo "Missing private key or unexpected certificate name." >&2
        exit 1
    }
    # User domain only, limited to code signing. Never trust for TLS.
    security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$work/cert.pem"
fi
valid || { echo "Identity is not valid for code signing." >&2; exit 1; }
printf '%s\n' "$fingerprint" > "$pin"
echo "Configured $name ($fingerprint)"
