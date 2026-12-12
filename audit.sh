#!/bin/bash
# Read-only report on the projector: SERIAL=<adb serial> ./audit.sh [output folder]
. "$(dirname "$0")/common.sh"
OUT=${1:-$PWD/hy320-audit-$(date +%Y%m%d-%H%M%S)}; mkdir -p "$OUT"
sec() { echo; echo "== $1"; }
{
sec device; for p in ro.product.model ro.product.manufacturer ro.build.version.release ro.build.version.sdk ro.board.platform ro.product.cpu.abilist ro.build.type ro.build.fingerprint ro.build.display.id ro.boot.verifiedbootstate ro.boot.flash.locked ro.adb.secure ro.config.low_ram; do echo "$p=$(sh_ getprop $p)"; done
sh_ getenforce; sh_ wm size; sh_ wm density; sh_ id
sec memory; sh_ cat /proc/meminfo | head -5; sh_ df -h /data | tail -1
sec "home app"; sh_ cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME; sh_ cmd role get-role-holders android.app.role.HOME
sec "known bad or bloat packages installed"
sh_ pm list packages | sed 's/^package://' | sort > "$OUT/installed.txt"; sh_ pm list packages -d | sed 's/^package://' | sort > "$OUT/disabled.txt"
grep -v '^#' "$HERE/packages.txt" | while IFS='|' read -r t p d; do grep -qx "$p" "$OUT/installed.txt" && echo "$t $p ($d)$(grep -qx "$p" "$OUT/disabled.txt" && echo ' [already disabled]')"; done
sec "other vendor-looking packages"; grep -Ei 'hotack|htc|toofifi|softwinner|mphotool|hysd|\.hy\.|aodin|rockchip|allwinner|tubesky|silent|proxy|store|update|ota' "$OUT/installed.txt"
sec "backdoor su"; sh_ 'ls -l /system/xbin /system/bin/su /system/xbin/hotacksu /data/adb 2>&1' | grep -iE 'su|adb|denied|No such'
sec "preinstalled app folders"; sh_ 'ls /product/app /product/priv-app /system/preinstall /vendor/preinstall /product/preinstall 2>/dev/null'
sec "Play Store signer"; sh_ dumpsys package com.android.vending | grep -E 'versionName|signatures|codePath|installerPackageName' | head -6
sec "apps allowed to install apps silently"; sh_ 'dumpsys package packages' | awk '/^ *Package \[/{p=$2} /android.permission.INSTALL_PACKAGES: granted=true/{print p}' | sort -u
sec "accessibility, admins, notification access"; sh_ settings get secure enabled_accessibility_services; sh_ settings get secure enabled_notification_listeners; sh_ dumpsys device_policy | grep -E 'admin|Owner' | head
sec "network settings"; for k in http_proxy global_http_proxy_host private_dns_mode private_dns_specifier adb_enabled adb_wifi_enabled package_verifier_enable; do echo "$k=$(sh_ settings get global $k)"; done; sh_ settings get secure always_on_vpn_app
sec "user-added certificates"; sh_ 'ls /data/misc/user/0/cacerts-added 2>&1'
sec "open network connections"; sh_ 'netstat -tunlp 2>/dev/null || ss -tunlp 2>/dev/null' | head -60; sh_ 'netstat -tun 2>/dev/null' | head -60
sec "biggest processes"; sh_ 'ps -A -o RSS,NAME' | sort -rn | head -35
} > "$OUT/report.txt" 2>&1
sh_ 'pm list packages -f -i -U' > "$OUT/packages-full.txt" 2>&1
echo "$OUT/report.txt"
