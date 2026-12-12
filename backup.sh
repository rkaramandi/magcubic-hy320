#!/bin/bash
# Read-only copy of the projector's firmware, in checked pieces so a dropped cable only costs a retry.
#   SERIAL=<adb serial> ./backup.sh <folder>
# Set RUN="su -c" if plain adb can't read the partitions. userdata is skipped: it is wiped by a flash anyway.
. "$(dirname "$0")/common.sh"
OUT=${1:?give a folder for the backup}; mkdir -p "$OUT" || exit 1
BY=${BY:-/dev/block/by-name}; MB=${MB:-32}; RUN=${RUN:-}
# A longer limit than common.sh: one piece can take a while on a poor cable.
dev() { if [ -n "$RUN" ]; then perl -e 'alarm 180; exec @ARGV' adb -s "$SERIAL" exec-out "$RUN '$1'" </dev/null; else perl -e 'alarm 180; exec @ARGV' adb -s "$SERIAL" exec-out "$1" </dev/null; fi; }
dsum() { dev "$1 | sha256sum" | tr -d '\r' | awk '{print $1}'; }
lsum() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | awk '{print $1}'; }
PARTS=$(dev "ls $BY" | tr -d '\r' | grep -vE '^(userdata|mmcblk0)$' | sort)
# ONLY="super vbmeta_a" copies just those, when the copy is material for a cleaned image and not a backup.
if [ -n "$ONLY" ]; then w=$(echo $ONLY | tr ' ' '\n' | sort); m=$(comm -23 <(echo "$w") <(echo "$PARTS")); [ -z "$m" ] || { echo "Not on this device:" $m >&2; exit 1; }; PARTS=$w; fi
[ -n "$PARTS" ] || { echo "Can't list $BY. Nothing was copied." >&2; exit 1; }
BAD=0; : > "$OUT/SHA256SUMS.new"
for p in $PARTS; do
  size=$(dev "blockdev --getsize64 $BY/$p 2>/dev/null" | tr -d '\r\n')
  case "$size" in ''|*[!0-9]*|0) echo "UNREADABLE $p"; BAD=1; continue;; esac
  f="$OUT/$p.img"; n=$(( (size + MB*1048576 - 1) / (MB*1048576) )); i=0; ok=1; : > "$f.part"
  while [ $i -lt $n ]; do
    c="dd if=$BY/$p bs=1048576 skip=$((i*MB)) count=$MB 2>/dev/null"; try=0; got=0
    while [ $try -lt 4 ]; do try=$((try+1)); want=$(dsum "$c"); dev "$c" > "$f.chunk"
      [ -n "$want" ] && [ "$(lsum < "$f.chunk")" = "$want" ] && [ -s "$f.chunk" ] && { got=1; break; }
      echo "  retry $p piece $i"; perl -e 'alarm 60; exec @ARGV' adb -s "$SERIAL" wait-for-device </dev/null; done
    [ $got = 1 ] || { ok=0; break; }; cat "$f.chunk" >> "$f.part"; i=$((i+1)); done
  rm -f "$f.chunk"
  if [ $ok = 1 ] && [ "$(wc -c < "$f.part" | tr -d ' ')" = "$size" ]; then mv "$f.part" "$f"; echo "$(lsum < "$f")  $p.img" >> "$OUT/SHA256SUMS.new"; echo "copied $p ($size bytes)"
  else echo "FAILED $p"; BAD=1; fi
done
mv "$OUT/SHA256SUMS.new" "$OUT/SHA256SUMS"
[ $BAD = 0 ] && echo "Complete: $OUT" || echo "INCOMPLETE: do not flash from this backup."
exit $BAD
