#!/bin/sh
# Signs the projector-controls APK with the AOSP platform test key, after checking the
# certificate is the one this firmware trusts. The key is public (it ships in AOSP); it is
# still kept out of git.
set -eu
if [ -z "${JAVA_HOME:-}" ] && [ -d /opt/homebrew/opt/openjdk@21 ]; then
    JAVA_HOME=/opt/homebrew/opt/openjdk@21
    export JAVA_HOME
    PATH="$JAVA_HOME/bin:$PATH"
    export PATH
fi
ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
KEYS="$ROOT/keys"
PEM="$KEYS/platform.x509.pem"
PK8="$KEYS/platform.pk8"
mkdir -p "$KEYS"

fetch() {
    url=$1
    out=$2
    python3 - "$url" "$out" << 'PY'
import base64, sys, urllib.request
url, out = sys.argv[1], sys.argv[2]
raw = urllib.request.urlopen(url, timeout=60).read()
open(out, "wb").write(base64.b64decode(raw))
PY
}

if [ ! -s "$PEM" ] || [ ! -s "$PK8" ]; then
    echo "Fetching the AOSP platform test certificate and key (about 3 KB)."
    fetch "https://android.googlesource.com/platform/build/+/refs/heads/main/target/product/security/platform.x509.pem?format=TEXT" "$PEM"
    fetch "https://android.googlesource.com/platform/build/+/refs/heads/main/target/product/security/platform.pk8?format=TEXT" "$PK8"
fi

fp=$(openssl x509 -in "$PEM" -noout -fingerprint -sha256 | awk -F= '{print $2}')
expected="C8:A2:E9:BC:CF:59:7C:2F:B6:DC:66:BE:E2:93:FC:13:F2:FC:47:EC:77:BC:6B:2B:0D:52:C1:1F:51:19:2A:B8"
if [ "$fp" != "$expected" ]; then
    echo "Certificate fingerprint does not match this projector: $fp" >&2
    exit 1
fi
openssl pkcs8 -inform DER -in "$PK8" -nocrypt -outform PEM >/dev/null

in=${1:?Pass the path of the unsigned APK}
out="${in%.apk}-platform.apk"
if [ ! -f "$in" ]; then
    echo "No APK at $in" >&2
    exit 1
fi

apksigner=""
for candidate in "$HOME/android-sdk/build-tools/"*/apksigner; do
    [ -x "$candidate" ] && apksigner=$candidate
done
if [ -z "$apksigner" ]; then
    echo "apksigner was not found under ~/android-sdk/build-tools" >&2
    exit 1
fi

"$apksigner" sign --key "$PK8" --cert "$PEM" --out "$out" "$in"
"$apksigner" verify --print-certs "$out" | head -n 20
echo "Signed $out"
