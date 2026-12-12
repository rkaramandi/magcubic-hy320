#!/bin/bash
# Build cleaned copies of the product and system partitions from an unpacked super (see scan.sh), plus a vbmeta that
# switches verified boot off, and list exactly which disk blocks need rewriting. Changes nothing on the device.
#   build-clean.sh <workdir> <fwdir>      workdir: scan.sh output (lp/, fs/)   fwdir: has partitions.txt, vbmeta_a.img
# Writes <workdir>/clean/: product_a.img system_a.img vbmeta_a.img writes.txt
#   writes.txt: <disk offset> <length> <new image> <offset in image> <image the disk should hold now>
# A rebuild keeps the previous build in clean.prev/ and lists only what changed since then, since that's what the
# device holds after the last writeback.sh (BASE=lp to diff against the stock firmware instead).
# Edit the lists below to change what is removed. Deleting is all it does to apps; disabling the rest is debloat.sh.
set -eu; W=$1; FW=$2; HERE=$(cd "$(dirname "$0")" && pwd); PATH=$PATH:/usr/sbin:/sbin
PRODUCT_REMOVE="/app/HY_StoreOs_QZ /app/HY_OtaUpdate_QZ /priv-app/Tubesky /app/HYK_TEST /app/HYK_TEST_PCBA /app/HtcOfficeSuite"
SYSTEM_REMOVE="/system/xbin/hotacksu /system/bin/qw /system/etc/init/qw.rc"
BLOCK_HOSTS="appstore.hanychx.com ota.hanychx.com hanychx.com www.hanychx.com store-api.aodintech.com faq.aodintech.com aodintech.com
 api.bigbigcloud.cn ws.bigbigcloud.cn bigbigcloud.cn mtjsocket.baidu.com hmma.baidu.com dxp.baidu.com server.mphotool.com
 server2.mphotool.com at.utbocpedoau.cn"
# System apps (or components) that the ADB shell isn't allowed to switch off. The vendor's own boot script
# (appsdisable, run as root at every boot) is extended to do it.
#   com.htc.magcubicos             vendor launcher. Still contains the vendor store host and Baidu analytics.
#                                  Point keystone, Wi-Fi and Bluetooth keys at your own system app first.
#   com.htc.htcsetup_wizard_d55    first-run wizard, points at faq.aodintech.com. Setup is already finished.
#   com.softwinner.miracastReceiver  Allwinner Wi-Fi Display sink. Stays off.
# com.android.toofifi stays enabled: it is the process that starts the AirPlay receiver. Its screen-capture
# permission is denied below. The capture activity itself stays enabled, because stopping that component
# crashes the process that brings the receiver up.
# Focus (com.hysd.vafocus), HDMI and the Bluetooth remote stay enabled.
BOOT_DISABLE="com.htc.magcubicos com.htc.htcsetup_wizard_d55 com.softwinner.miracastReceiver"
# Optional: PLAY_APK=/path/to/Phonesky.apk adds com.android.vending as a privileged app. The product image already
# allowlists that package. The file hash is the universal 53.4.17-31 APK whose signer is Google Inc., SHA-256
# 7ce83c1b71f3d572fed04c8d40c5cb10ff75e6d87d9df6fbd53f0468c2905053 (the rotated cert already on this device's GSF).
PLAY_SHA256="350d52f952d15e5814edb39423eba1988f950ed30727f26e0d0beb2731b8e0af"

cd "$W"
if [ -z "${BASE:-}" ] && [ -f clean/system_a.img ]; then rm -rf clean.prev; mv clean clean.prev; BASE=clean.prev; fi
BASE=${BASE:-lp}; mkdir -p clean; rm -f clean/*.img clean/writes.txt
files() { local root=$1; shift; for d in "$@"; do [ -e "fs/$root$d" ] || { echo "not in $root: $d" >&2; exit 1; }
  (cd "fs/$root" && find ".$d" -type f | sed 's|^\.||'); done; }

# Replace a file inside an ext4 image, keeping its owner, mode and SELinux label.
replace() { local I=$1 P=$2 NEW=$3 tag; tag=clean/$(basename "$P")
  debugfs -R "ea_get -f $tag.label $P security.selinux" "$I" >/dev/null 2>&1
  [ -s "$tag.label" ] || { echo "could not read the SELinux label of $P" >&2; exit 1; }
  read -r mode uid gid < <(debugfs -R "stat $P" "$I" 2>/dev/null | awk 'match($0, /Mode: +[0-7]+/){m=substr($0, RSTART, RLENGTH); sub(/Mode: +/, "", m)} /^User:/{u=$2; g=$4} END{print m, u, g}')
  [ -n "$mode" ] && [ -n "$uid" ] || { echo "could not read the owner and mode of $P" >&2; exit 1; }
  printf 'rm %s\nwrite %s %s\nsif %s mode 0100%s\nsif %s uid %s\nsif %s gid %s\nea_set -f %s.label %s security.selinux\n' \
    "$P" "$NEW" "$P" "$P" "${mode#0}" "$P" "$uid" "$P" "$gid" "$tag" "$P" > "$tag.cmds"
  debugfs -w -f "$tag.cmds" "$I" >/dev/null 2>&1
  debugfs -R "cat $P" "$I" 2>/dev/null | cmp -s - "$NEW" || { echo "$P did not land" >&2; exit 1; }; }

bash "$HERE/clean.sh" lp/product_a.img clean/product_a.img $(files product_a $PRODUCT_REMOVE) > clean/product.log
if [ -n "${PLAY_APK:-}" ]; then
  [ -f "$PLAY_APK" ] || { echo "PLAY_APK not found: $PLAY_APK" >&2; exit 1; }
  got=$(sha256sum "$PLAY_APK" | awk '{print $1}')
  [ "$got" = "$PLAY_SHA256" ] || { echo "Play Store hash is $got, wanted $PLAY_SHA256" >&2; exit 1; }
  P=clean/product_a.img
  debugfs -R "ea_get -f clean/privapp.label priv-app/ConfigUpdater security.selinux" "$P" >/dev/null 2>&1
  [ -s clean/privapp.label ] || { echo "could not read a priv-app SELinux label" >&2; exit 1; }
  debugfs -w -R "mkdir priv-app/Phonesky" "$P" >/dev/null 2>&1
  printf 'sif priv-app/Phonesky mode 040755\nsif priv-app/Phonesky uid 0\nsif priv-app/Phonesky gid 0\nea_set -f clean/privapp.label priv-app/Phonesky security.selinux\nwrite %s priv-app/Phonesky/Phonesky.apk\nsif priv-app/Phonesky/Phonesky.apk mode 0100644\nsif priv-app/Phonesky/Phonesky.apk uid 0\nsif priv-app/Phonesky/Phonesky.apk gid 0\nea_set -f clean/privapp.label priv-app/Phonesky/Phonesky.apk security.selinux\n' \
    "$PLAY_APK" > clean/phonesky.cmds
  debugfs -w -f clean/phonesky.cmds "$P" >/dev/null 2>&1
  debugfs -R "cat priv-app/Phonesky/Phonesky.apk" "$P" 2>/dev/null | cmp -s - "$PLAY_APK" || { echo "Play Store did not land in the product image" >&2; exit 1; }
  e2fsck -fn "$P" > clean/product.fsck 2>&1 || { echo "e2fsck found problems in the product image" >&2; exit 1; }
  echo "product: Play Store added ($(wc -c < "$PLAY_APK") bytes)"
fi

# The focus library was built for a 68-byte camera buffer. This kernel's is 80 bytes, so the grab
# request is rejected and autofocus sees an empty frame. Update the three request sizes and the
# fields that moved. The old bytes are checked first, and a library that is already updated is left alone.
P=clean/product_a.img
SO=/app/tpjz_allwinner/lib/arm/libduRYXtp.so
debugfs -R "dump $SO clean/libduRYXtp.so" "$P" >/dev/null
python3 - << 'PY'
from pathlib import Path
p = Path("clean/libduRYXtp.so")
d = bytearray(p.read_bytes())
sites = {
    0x3242c: (bytes.fromhex("ccf24408"), bytes.fromhex("ccf25008")),
    0x3261a: (bytes.fromhex("ccf24408"), bytes.fromhex("ccf25008")),
    0x32b86: (bytes.fromhex("ccf24408"), bytes.fromhex("ccf25008")),
    0x3245a: (bytes.fromhex("0821"), bytes.fromhex("1421")),
    0x32638: (bytes.fromhex("0822"), bytes.fromhex("1422")),
    0x324a2: (bytes.fromhex("dbf83810"), bytes.fromhex("dbf84410")),
    0x324b0: (bytes.fromhex("dbf83420"), bytes.fromhex("dbf84020")),
    0x32b8c: (bytes.fromhex("0863"), bytes.fromhex("c863")),
}
changed = 0
for off, (old, new) in sites.items():
    got = bytes(d[off:off + len(old)])
    if got == old:
        d[off:off + len(old)] = new
        changed += 1
    elif got != new:
        raise SystemExit(f"camera library bytes at {off:#x} are {got.hex()}, not patching")
print(f"camera library: {changed} sites updated" if changed else "camera library: already updated")
if changed:
    p.write_bytes(d)
PY
replace "$P" "$SO" clean/libduRYXtp.so
e2fsck -fn "$P" > clean/product.fsck 2>&1 || { echo "e2fsck found problems in the product image" >&2; exit 1; }
bash "$HERE/clean.sh" lp/system_a.img clean/system_a.img.1 $(files system_a $SYSTEM_REMOVE) > clean/system.log
I=clean/system_a.img.1

# hosts: the vendor and analytics servers pointed nowhere.
cp fs/system_a/system/etc/hosts clean/hosts
{ echo "# blocked by build-clean.sh"; for h in $BLOCK_HOSTS; do echo "0.0.0.0 $h"; echo ":: $h"; done; } >> clean/hosts
replace "$I" /system/etc/hosts clean/hosts; echo "hosts: $(echo $BLOCK_HOSTS | wc -w) names blocked"

# appsdisable: rewritten, not appended. The vendor copy disabled every com.google.android boot receiver the first
# time it ran, and a factory reset would do that again. The Play Store needs those receivers.
{ echo '#!/system/bin/sh'
  echo 'sleep 4'
  echo 'settings put --user 0 global start_disable 1 >/dev/null 2>&1'
  echo "for c in $(echo $BOOT_DISABLE); do pm disable --user 0 \"\$c\" >/dev/null 2>&1; done"
  echo 'settings put global wifi_display_on 0 >/dev/null 2>&1'
  echo 'pm enable --user 0 com.android.toofifi >/dev/null 2>&1'
  echo 'pm enable --user 0 com.mphotool.airplay >/dev/null 2>&1'
  echo 'pm enable --user 0 com.android.toofifi/com.mphotool.main.permiss.RecordScreenPermissionActivity >/dev/null 2>&1'
  echo 'pm enable --user 0 com.android.toofifi/com.mphotool.main.permiss.RecordScreenForegroundService >/dev/null 2>&1'
  echo 'appops set com.android.toofifi PROJECT_MEDIA deny >/dev/null 2>&1'
  echo 'am start-foreground-service --user 0 -n com.android.toofifi/.service.LicenseCheckService >/dev/null 2>&1'
  echo 'sleep 3'
  echo 'am start --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME >/dev/null 2>&1'; } > clean/appsdisable
replace "$I" /system/bin/appsdisable clean/appsdisable; echo "appsdisable: $(echo $BOOT_DISABLE | wc -w) apps or components disabled at boot"

e2fsck -fn "$I" > clean/system.fsck 2>&1 || { echo "e2fsck found problems, see clean/system.fsck" >&2; exit 1; }
mv "$I" clean/system_a.img

# vendor: tvserver stays. It is the display service. lib_dp_shell.so opens the TCP 1234 debug
# shell when the byte at file offset 0x2bfc is 1. That function returns without listening when the byte is 0.
cp lp/vendor_a.img clean/vendor_a.img
debugfs -R "dump /lib/lib_dp_shell.so clean/lib_dp_shell.so" clean/vendor_a.img >/dev/null
got=$(od -An -tx1 -N 16 -j $((0x2bfc)) clean/lib_dp_shell.so | tr -cd '0-9a-f')
[ "$got" = "0100000000000000d204000000000000" ] || { echo "debug shell enable byte moved ($got); not patching" >&2; exit 1; }
printf '\x00' | dd of=clean/lib_dp_shell.so bs=1 seek=$((0x2bfc)) conv=notrunc status=none
replace clean/vendor_a.img /lib/lib_dp_shell.so clean/lib_dp_shell.so
e2fsck -fn clean/vendor_a.img > clean/vendor.fsck 2>&1 || { echo "e2fsck found problems in the vendor image" >&2; exit 1; }
echo "vendor: display debug shell left closed"

# vbmeta: same signed image with the header flags set to "hashtree off + verification off" (what
# `fastboot --disable-verity --disable-verification` does). Accepted by an unlocked (orange) bootloader.
cp "$FW/vbmeta_a.img" clean/vbmeta_a.img
printf '\x00\x00\x00\x03' | dd of=clean/vbmeta_a.img bs=1 seek=120 conv=notrunc 2>/dev/null

SUPER=$(awk '$1=="super"{print $2}' "$FW/partitions.txt"); VB=$(awk '$1=="vbmeta_a"{print $2}' "$FW/partitions.txt")
python3 -I "$HERE/lpunpack.py" --map "${SUPER_IMG:-/srv/hy320/super.img}" > clean/map.txt
VBASE=$FW/vbmeta_a.img; [ "$BASE" = lp ] || VBASE=$BASE/vbmeta_a.img
{ cmp -s -n 4096 "$VBASE" clean/vbmeta_a.img || echo "$VB 4096 clean/vbmeta_a.img 0 $VBASE"
  for p in product_a system_a vendor_a; do
    b="$BASE/$p.img"; [ -f "$b" ] || b="lp/$p.img"
    python3 -I "$HERE/blockdiff.py" clean/map.txt "$SUPER" $p "$b" clean/$p.img |
    awk -v f=clean/$p.img -v b="$b" '{print $1, $2, f, $3, b}'; done
} > clean/writes.txt
echo "writes against $BASE: $(wc -l < clean/writes.txt) runs, $(awk '{s+=$2} END{print s+0}' clean/writes.txt) bytes"
grep -h deleted clean/product.log clean/system.log | wc -l | sed 's/$/ files deleted/'
