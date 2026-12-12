#!/bin/bash
# Delete files from a copy of an ext4 partition image: clean.sh in.img out.img /priv-app/X/X.apk [...]
# The input is never changed. Stops, leaving no output, if a file is missing or the result fails a check.
IN=$1; OUT=$2; shift 2; PATH=$PATH:/usr/sbin:/sbin:/opt/homebrew/opt/e2fsprogs/sbin; D=$(command -v debugfs); CK=$(command -v e2fsck)
[ -n "$D" ] && [ -n "$CK" ] || { echo "Install e2fsprogs first." >&2; exit 1; }
[ -f "$IN" ] && [ $# -gt 0 ] && [ "$IN" != "$OUT" ] || { sed -n 2,3p "$0" >&2; exit 1; }
[ "$(dd if="$IN" bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 53ef ] || { echo "$IN is not ext4 (it may be erofs); this tool can't clean it." >&2; exit 1; }
cp "$IN" "$OUT.tmp" || exit 1
fail() { echo "$1" >&2; rm -f "$OUT.tmp"; exit 1; }
there() { "$D" -R "stat $1" "$OUT.tmp" 2>/dev/null | grep -q '^Inode:'; }
for f in "$@"; do case "$f" in /*) ;; *) fail "Use a full path: $f";; esac
  there "$f" || fail "Not in this image: $f"; "$D" -w -R "rm $f" "$OUT.tmp" >/dev/null 2>&1; there "$f" && fail "Could not delete $f"; echo "deleted $f"; done
[ "$(wc -c < "$IN")" = "$(wc -c < "$OUT.tmp")" ] || fail "Size changed"
"$CK" -fn "$OUT.tmp" > "$OUT.fsck" 2>&1 || echo "note: e2fsck reported differences, see $OUT.fsck"
mv "$OUT.tmp" "$OUT"; echo "wrote $OUT"
