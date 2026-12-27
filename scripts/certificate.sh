#!/bin/zsh
# Creates the certificate that scripts/bundle.sh signs Overnotes with. Run it once:
# macOS ties the app's permissions to this certificate, so a new one means allowing
# Overnotes again.
#
# Usage: scripts/certificate.sh [keychain]
set -euo pipefail

name="Overnotes Signing"
keychain="${1:-$HOME/Library/Keychains/login.keychain-db}"
if [[ "$(security find-identity -p codesigning "$keychain")" == *"\"$name\""* ]]; then
    echo "\"$name\" already exists."
    exit
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cat > "$work/config" <<EOF
[req]
prompt = no
distinguished_name = name
x509_extensions = usage
[name]
CN = $name
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# The key reaches the disk only in encrypted form. macOS shows the file's name when
# it asks whether codesign may use the key.
password="$(uuidgen)"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/config" \
    -keyout /dev/stdout -out /dev/stdout |
    /usr/bin/openssl pkcs12 -export -name "$name" -passout "pass:$password" -out "$work/$name.p12"

# The key cannot be exported (-x), and no app is trusted with it (-T ""), so macOS
# asks before codesign uses it. That is the whole protection: after one click on
# "Always Allow", any program can have codesign sign as Overnotes.
security import "$work/$name.p12" -k "$keychain" -P "$password" -x -T "" >/dev/null
echo "Created \"$name\" in $keychain"
