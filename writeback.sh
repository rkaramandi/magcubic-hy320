#!/bin/bash
# Write the blocks listed by build-clean.sh onto the projector's raw disk over ADB, checking every step.
#   writeback.sh <workdir>            (dry run: only checks that every target currently holds the original bytes)
#   writeback.sh <workdir> --apply    (then writes, reading each piece back to confirm)
#   ONLY=vbmeta writeback.sh ...       (only the lines whose source matches; e.g. flip verification off first and reboot)
# <workdir>/clean/writes.txt lines: <disk offset> <length> <source image> <offset in source> [<image the disk holds now>].
# Before anything is written, every target range must hash to the bytes the disk should hold now (the 5th column, or
# the stock image: lp/<name>.img or the saved vbmeta), which proves the offsets point at the right place. vbmeta goes first so a crash part-way through
# still leaves verification off. Reboot afterwards.
set -u; W=$1; APPLY=${2:-}; S=${SERIAL:-$(adb get-serialno </dev/null)}; BS=4096; FW=${FW:-/srv/hy320/fw}
dev() { perl -e 'alarm 120; exec @ARGV' adb -s "$S" exec-out "$1" </dev/null; }
devsum() { dev "dd if=/dev/block/mmcblk0 bs=$BS skip=$(($1 / BS)) count=$(($2 / BS)) 2>/dev/null | sha256sum" | awk '{print $1}'; }
orig_of() { case $1 in clean/vbmeta_a.img) echo "$FW/vbmeta_a.img";; clean/*) echo "lp/${1#clean/}";; esac; }
cd "$W" || exit 1; [ -s clean/writes.txt ] || { echo "No clean/writes.txt; run build-clean.sh first." >&2; exit 1; }
L=$(mktemp); grep -E -- "${ONLY:-.}" clean/writes.txt > "$L"; trap 'rm -f "$L"' EXIT; [ -s "$L" ] || { echo "Nothing matches ONLY=$ONLY" >&2; exit 1; }
[ "$(dev 'ls -l /dev/block/mmcblk0' | cut -c1-10)" = brw-rw-rw- ] || { echo "Raw disk is not writable from the shell here." >&2; exit 1; }

echo "checking $(wc -l < "$L") target ranges hold the expected current bytes..."
bad=0
while read -r d len src off base; do
  want=$(dd if="${base:-$(orig_of "$src")}" bs=$BS skip=$((off / BS)) count=$((len / BS)) 2>/dev/null | sha256sum | awk '{print $1}')
  for t in 1 2 3; do got=$(devsum "$d" "$len"); [ -n "$got" ] && break; adb -s "$S" wait-for-device </dev/null; done
  if [ "$got" != "$want" ]; then
    new=$(dd if="$src" bs=$BS skip=$((off / BS)) count=$((len / BS)) 2>/dev/null | sha256sum | awk '{print $1}')
    [ "$got" = "$new" ] && echo "  already written: $d" || { echo "  MISMATCH at $d ($len bytes from $src)"; bad=1; }
  fi
done < "$L"
[ $bad = 0 ] || { echo "Targets don't hold the expected bytes. Nothing written." >&2; exit 1; }
echo "all targets match"; [ "$APPLY" = --apply ] || { echo "dry run; add --apply to write"; exit 0; }

n=0
while read -r d len src off base; do n=$((n + 1))
  want=$(dd if="$src" bs=$BS skip=$((off / BS)) count=$((len / BS)) 2>/dev/null | sha256sum | awk '{print $1}')
  for t in 1 2 3 4 5 6; do
    [ "$(devsum "$d" "$len")" = "$want" ] && break
    dd if="$src" bs=$BS skip=$((off / BS)) count=$((len / BS)) 2>/dev/null |
      perl -e 'alarm 120; exec @ARGV' adb -s "$S" exec-in "dd of=/dev/block/mmcblk0 bs=$BS seek=$((d / BS)) conv=notrunc 2>/dev/null; sync"
    sleep 1; adb -s "$S" wait-for-device </dev/null
  done
  [ "$(devsum "$d" "$len")" = "$want" ] || { echo "FAILED to write $d after retries (stopped at $n)"; exit 1; }
  echo "  wrote $n: $len bytes at $d from $src"
done < "$L"
dev sync >/dev/null; echo "all writes confirmed. Reboot with: adb reboot"
