#!/bin/bash
# SERIAL=<adb serial> ./debloat.sh [--apply] spy bloat [cast]   (shows what it would do unless --apply)
# SERIAL=<adb serial> ./debloat.sh --undo <log>                  (re-enables exactly what that run disabled)
# SERIAL=<adb serial> ./debloat.sh --check <log>                 (after a reboot: did anything come back?)
. "$(dirname "$0")/common.sh"
disabled_now() { sh_ pm list packages -d | sed 's/^package://'; }
case "$1" in
--undo) [ -f "$2" ] || { echo "No log: $2" >&2; exit 1; }; bad=0
  while read -r p; do [ -n "$p" ] || continue; sh_ pm enable --user 0 "$p"; disabled_now | grep -qx "$p" && { echo "STILL DISABLED $p"; bad=1; }; done < "$2"; exit $bad;;
--check) [ -f "$2" ] || { echo "No log: $2" >&2; exit 1; }; bad=0; now=$(disabled_now)
  while read -r p; do [ -n "$p" ] || continue; echo "$now" | grep -qx "$p" || { echo "CAME BACK $p"; bad=1; }; done < "$2"; [ $bad = 0 ] && echo "All still disabled."; exit $bad;;
esac
APPLY=0; [ "$1" = --apply ] && { APPLY=1; shift; }
[ $# -gt 0 ] || { sed -n 2,4p "$0" >&2; exit 1; }
TIERS=" $* "; LOG="$PWD/hy320-disabled-$(date +%Y%m%d-%H%M%S).log"; FAILED=0
INSTALLED=$(sh_ pm list packages | sed 's/^package://'); OFF=$(disabled_now)
[ -n "$INSTALLED" ] || { echo "Could not read the package list." >&2; exit 1; }
HOMES=$(sh_ cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.HOME | grep / | sed 's/^ *//; s#/.*##' | sort -u)
for tier in spy bloat cast; do case "$TIERS" in *" $tier "*) ;; *) continue;; esac
  while IFS='|' read -r t p d; do
    [ "$t" = "$tier" ] || continue; grep -q "^keep|$p|" "$HERE/packages.txt" && continue
    echo "$INSTALLED" | grep -qx "$p" || continue
    echo "$OFF" | grep -qx "$p" && { echo "already off  $p"; continue; }
    echo "$HOMES" | grep -qx "$p" && { echo "SKIPPED      $p is a home screen; disable by hand once another one works"; continue; }
    [ $APPLY = 1 ] || { echo "would disable $p ($d)"; continue; }
    sh_ am force-stop "$p" >/dev/null; out=$(sh_ pm disable-user --user 0 "$p" 2>&1)
    if disabled_now | grep -qx "$p"; then echo "$p" >> "$LOG"; echo "disabled     $p ($d)"; else echo "FAILED       $p: $out"; FAILED=1; fi
  done < "$HERE/packages.txt"
done
[ -f "$LOG" ] && echo "Undo: SERIAL=$SERIAL \"$0\" --undo \"$LOG\""
exit $FAILED
