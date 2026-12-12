HERE=$(cd "$(dirname "$0")" && pwd)
SERIAL=${SERIAL:?set SERIAL to the projector shown by: adb devices}
a() { perl -e 'alarm 25; exec @ARGV' adb -s "$SERIAL" "$@" </dev/null; }
sh_() { a shell "$@" | tr -d '\r'; }
[ "$(a get-state 2>/dev/null | tr -d '\r')" = device ] || { echo "Not connected or not authorised: $SERIAL" >&2; exit 1; }
MODEL=$(sh_ getprop ro.product.model)
case "$MODEL $(sh_ getprop ro.product.manufacturer)" in *SHIELD*|*NVIDIA*|*nvidia*|*Sony*|*BRAVIA*) echo "This is a $MODEL, not the projector. Stopping." >&2; exit 1;; esac
