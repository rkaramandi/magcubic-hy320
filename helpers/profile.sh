# Profile vendor services: how they start and what kinds of things the program can do (counts of telltale symbols/strings).
cd /srv/hy320/scan
for s in qw dbgserver monkey_service appsdisable systemmonitor systemmonitor2 dom2reg gmsopt dragonservice preinstall tvserver; do
  line=$(grep -E "^$s " services.txt | head -1); rc=$(echo "$line" | awk '{print $4}'); [ -n "$rc" ] || continue
  prog=$(awk -v s=$s '$1=="service" && $2==s {print $3; exit}' "$rc")
  f=$(ls -d fs/*/"${prog#/}" fs/system_a/"${prog#/}" 2>/dev/null | head -1)
  trig=$(awk -v s=$s 'BEGIN{t=""} /^on /{on=$0} $1=="start" && $2==s {t=t on "; "} END{print t}' fs/*/etc/init/*.rc fs/*/etc/init/hw/*.rc fs/system_a/system/etc/init/*.rc fs/system_a/system/etc/init/hw/*.rc 2>/dev/null | cut -c1-110)
  dis=$(awk -v s=$s '$1=="service" {cur=$2} cur==s && ($1=="disabled"||$1=="oneshot") {printf "%s ", $1}' "$rc")
  if [ -f "$f" ]; then
    kind=$(head -c4 "$f" | grep -q ELF && echo ELF || echo script); sz=$(stat -c %s "$f")
    S=$(strings -n4 "$f")
    c() { echo "$S" | grep -cE "$1"; }
    feat="net:$(c '^(socket|connect|bind|getaddrinfo|curl_|SSL_)') exec:$(c '^(execv|execl|system|popen|fork)$') dl:$(c '^dlopen$') http:$(c 'https?://') pm:$(c '(pm (install|uninstall|disable|enable|hide)|cmd package)') settings:$(c 'settings put') prop:$(c 'setprop|property_set') su:$(c '(^| )su( |$)|xbin/su')"
  else kind=missing; sz=0; feat=""; fi
  printf "%-15s %-7s %6s %-22s %-14s %s | %s\n" "$s" "$kind" "$sz" "${prog##*/}" "$dis" "$feat" "$trig"
done > svc-profile.txt
cat svc-profile.txt
