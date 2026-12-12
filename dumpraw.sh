#!/bin/bash
# Copy partitions straight off the projector's raw disk (readable by the adb shell), checking each piece.
#   dumpraw.sh <outdir> <name> [...]   (offsets come from <outdir>/partitions.txt)
set -u; S=${SERIAL:-$(adb get-serialno </dev/null)}; OUT=$1; shift; BS=65536; CH=${CH:-256}; TRIES=${TRIES:-10}; PAUSE=${PAUSE:-0}   # 16 MB pieces; PAUSE seconds between them eases load on the projector
dev() { adb -s $S exec-out "$1" </dev/null; }
bad=0
for name in "$@"; do
  read -r _ off size < <(awk -v n="$name" '$1==n' "$OUT/partitions.txt")
  [ -n "${off:-}" ] && [ $((off % BS)) = 0 ] && [ $((size % BS)) = 0 ] || { echo "SKIP $name: not in table or not 64K aligned"; bad=1; continue; }
  f="$OUT/$name.img"; blocks=$((size / BS)); ok=1
  # Resume: keep whole 64K blocks already copied and checked.
  [ -f "$f.part" ] || : > "$f.part"; have=$(stat -c %s "$f.part"); i=$((have / BS)); truncate -s $((i * BS)) "$f.part"
  [ $i -gt 0 ] && echo "  resuming $name at block $i of $blocks"
  while [ $i -lt $blocks ]; do
    n=$(( blocks - i < CH ? blocks - i : CH )); c="dd if=/dev/block/mmcblk0 bs=$BS skip=$(( off / BS + i )) count=$n 2>/dev/null"
    t=0; got=0
    while [ $t -lt $TRIES ]; do t=$((t+1)); want=$(dev "$c | sha256sum" | awk '{print $1}'); dev "$c" > "$f.chunk"
      gotsz=$(stat -c %s "$f.chunk"); have=$(sha256sum < "$f.chunk" | awk '{print $1}')
      [ -n "$want" ] && [ "$have" = "$want" ] && [ "$gotsz" = $((n * BS)) ] && { got=1; break; }
      echo "  retry $name at block $i (got $gotsz of $((n * BS)) bytes, device sum ${want:0:8}, ours ${have:0:8})"; sleep 2; adb -s $S wait-for-device </dev/null; done
    [ $got = 1 ] || { ok=0; break; }; cat "$f.chunk" >> "$f.part"; i=$((i + n)); sleep $PAUSE
  done; rm -f "$f.chunk"
  if [ $ok = 1 ] && [ "$(stat -c %s "$f.part")" = "$size" ]; then mv "$f.part" "$f"; echo "copied $name ($size bytes) $(sha256sum < "$f" | cut -c1-16)"; else echo "FAILED $name"; bad=1; fi
done
exit $bad
