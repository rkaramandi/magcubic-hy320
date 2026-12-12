#!/bin/bash
# Offline look through a copy of the projector's firmware for spyware and backdoors. Run on the Pi.
#   scan.sh <super.img> <workdir>     (harden-pi.sh installs it; run it boxed in, as the hy320scan user:)
#   sudo systemd-run --wait --pipe --uid=hy320scan --gid=hy320scan -p PrivateNetwork=yes -p NoNewPrivileges=yes \
#     -p ProtectSystem=strict -p ProtectHome=yes -p PrivateTmp=yes -p ReadWritePaths=/srv/hy320/scan -p MemoryMax=500M \
#     bash /usr/local/lib/hy320/scan.sh /srv/hy320/super.img /srv/hy320/scan
# Nothing is mounted: the partitions are unpacked by user-space tools (debugfs, fsck.erofs), so a booby-trapped
# image can at worst crash a tool. Writes:
#   iocs.txt      files that mention a known bad domain, address or SDK name
#   domains.txt   every host name found in apps and programs, with how many files mention it
#   setuid.txt    setuid/setgid programs (mode, path, owner): programs that run with more rights than the caller
#   services.txt  everything the init scripts start, with its user and program
#   elf-extra.txt programs outside the usual Android set
#   hashes.txt    sha256 of every app and program, for later lookups
set -u; SUPER=$1; W=$2; HERE=$(cd "$(dirname "$0")" && pwd); PATH=$PATH:/usr/sbin:/sbin
mkdir -p "$W/lp" "$W/fs"; cd "$W" || exit 1
[ -n "$(ls lp/*.img 2>/dev/null)" ] || python3 -I "$HERE/lpunpack.py" "$SUPER" lp || exit 1
for img in lp/*.img; do p=$(basename "$img" .img); [ -s "$img" ] || continue
  [ -n "$(ls -A "fs/$p" 2>/dev/null)" ] && continue; mkdir -p "fs/$p"
  if [ "$(dd if="$img" bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 53ef ]; then
    debugfs -R "rdump / fs/$p" "$img" >/dev/null 2>&1; echo "unpacked $p (ext4, $(find "fs/$p" -type f | wc -l) files)"
  elif [ "$(dd if="$img" bs=1 skip=1024 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')" = e2e1f5e0 ]; then
    fsck.erofs --extract="fs/$p" --preserve-perms "$img" >/dev/null 2>&1; echo "unpacked $p (erofs, $(find "fs/$p" -type f | wc -l) files)"
  else echo "skipped $p (unknown file system)"; fi
done
R=fs
# Known bad names from public reports on these projectors and Android TV boxes (BadBox, Vo1d, hotack, proxy SDKs).
IOC='pixelpioneerss|aodintech|hotack|soax|srafx|triplesai|smartinnovate|thedynamicleap|kkoip|vaicore|dewrain|akisinn|ipdatacloud|leiniao|silentsdk|writesn|vohci|wletd|catmore|pinduoduo|bigosdk|proxyrack|brightdata|luminati|honeygain|peer2profit|iproyal|packetstream|earnapp|139\.199\.190\.220|128\.12\.122\.35|103\.124\.165\.222|64\.32\.27\.247'
grep -rlaE -i "$IOC" $R 2>/dev/null | sort > iocs.files
: > iocs.txt; while read -r f; do echo "== $f"; grep -aoE -i "[a-z0-9._/-]{0,40}($IOC)[a-z0-9._/-]{0,40}" "$f" | sort -u | head -8; done < iocs.files >> iocs.txt
# Apps are zips, so look inside their code too.
T=$(mktemp -d); : > hosts.raw
find $R -type f \( -name '*.apk' -o -name '*.jar' \) | while read -r a; do rm -rf "$T"/*
  unzip -qq -o "$a" '*.dex' 'lib/*' 'assets/*' -d "$T" 2>/dev/null
  if grep -rlaE -i "$IOC" "$T" >/dev/null 2>&1; then echo "== $a (inside)"; grep -rhaoE -i "[a-z0-9._/-]{0,40}($IOC)[a-z0-9._/-]{0,40}" "$T" | sort -u | head -8; fi >> iocs.txt
  grep -rhaoE '[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.(com|net|cn|org|io|cc|top|xyz|info|tv|me|co|ru|hk|tw|vip|link|club|site|online|app)\b' "$T" 2>/dev/null | tr A-Z a-z | sort -u | sed "s|^|$a |" >> hosts.raw
done
find $R -type f -perm -u+x -size +1k | while read -r b; do head -c4 "$b" | grep -q ELF || continue
  strings -n6 "$b" | grep -oE '[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.(com|net|cn|org|io|cc|top|xyz|info|tv|me|co|ru|hk|tw|vip|link|club|site|online|app)\b' | tr A-Z a-z | sort -u | sed "s|^|$b |"; done >> hosts.raw
rm -rf "$T"
awk '{print $2}' hosts.raw | grep -vE '^(android|java|javax|kotlin|com\.android|com\.google\.android|org\.apache|org\.json|org\.xml|org\.w3c|dalvik|androidx)\.' | sort | uniq -c | sort -rn > domains.txt
# Unpacking as an unprivileged user loses setuid bits, so read the modes from the ext4 metadata itself.
: > setuid.txt
for img in lp/*.img; do p=$(basename "$img" .img); [ -d "$R/$p" ] || continue
  [ "$(dd if="$img" bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 53ef ] || continue
  (cd "$R/$p" && find . -type d | sed 's|^\.|ls -l |; s|^ls -l $|ls -l /|') > .dirs
  debugfs -f .dirs "$img" 2>/dev/null | awk -v P="$p" '/^debugfs: ls -l /{d=$4} /^ *[0-9]+ +1[0-9]{5} /{m=$2; if (substr(m,3,1) ~ /[2467]/) print m, P d "/" $NF}' >> setuid.txt
done; rm -f .dirs
while read -r m f; do echo "$m $f $(debugfs -R "stat ${f#*/}" "lp/${f%%/*}.img" 2>/dev/null | grep -m1 -oE 'User: +[0-9]+ +Group: +[0-9]+' | tr -s ' ')"; done < setuid.txt > setuid.tmp && mv setuid.tmp setuid.txt
find $R -type f -perm /6000 -exec chmod ug-s {} + 2>/dev/null   # make sure none of the unpacked copies can run as anything special
for f in $(find $R -path '*/etc/init/*.rc' -o -path '*/etc/init/hw/*.rc' 2>/dev/null); do
  awk -v F="$f" '/^service /{s=$2; prog=$3} /^ *user /{if(s) {print s, $2, prog, F; s=""}} END{}' "$f"; done | sort > services.txt
# Programs whose names are not part of stock Android 14 (a rough list; anything here deserves a look).
find $R/*/bin $R/*/xbin $R/*/system/bin $R/*/system/xbin -maxdepth 1 -type f 2>/dev/null | sort > elf-all.txt
grep -vE '/(toybox|toolbox|sh|linker.*|app_process.*|servicemanager|hwservicemanager|vndservicemanager|surfaceflinger|logd|lmkd|vold|netd|installd|keystore2|gatekeeperd|storaged|statsd|incidentd|traced.*|perfetto|dumpsys|dumpstate|cmd|am|pm|wm|input|settings|content|svc|ime|monkey|uiautomator|bootanimation|cameraserver|drmserver|mediaserver|audioserver|mediaextractor|mediametrics|gpuservice|wificond|wpa_supplicant|hostapd|dnsmasq|iptables.*|ip6tables.*|ip|ndc|tc|e2fsck|fsck.*|mke2fs|resize2fs|tune2fs|mkfs.*|sload.*|make_f2fs|sgdisk|blkid|reboot|init|ueventd|adbd|atrace|bugreport.*|crash_dump.*|debuggerd|tombstoned|dex2oat.*|dexoptanalyzer|odrefresh|profman|apexd|update_engine|update_verifier|recovery|uncrypt|healthd|charger|thermalserviced|logcat|logwrapper|run-as|screencap|screenrecord|getprop|setprop|start|stop|getevent|sendevent|ping.*|netutils.*|bpfloader|clatd|mdnsd|iorapd|gsid|snapuserd|credstore|keystore.*|idmap2.*|ld.mc|wait_for_keymaster|boringssl.*|auditctl|hid|abb|bu|cppreopts.sh|otapreopt.*|preloads_copy.sh|secdiscard|sm|telecom|uiautomator|vdc|viewcompiler|blank_screen|lpdump.*|linkerconfig|derive_.*|fsverity.*|flags_health_check|heapprofd|mtpd|pppd|racoon|requestsync|simpleperf.*|storaged|lshal|vr|watchdogd|.*@.*-service.*|android\.hardware\..*|vendor\.[a-z].*)$' elf-all.txt > elf-extra.txt
find $R -type f \( -name '*.apk' -o -perm -u+x \) -size +1k -exec sha256sum {} + 2>/dev/null | sed "s| $R/| |" > hashes.txt
echo "found: $(wc -l < iocs.files) files with known bad names, $(wc -l < domains.txt) host names, $(wc -l < setuid.txt) setuid files, $(wc -l < services.txt) services, $(wc -l < elf-extra.txt) unusual programs"
