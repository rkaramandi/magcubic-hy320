#!/bin/bash
# Summarise what the device tried to reach during a lab run.   sudo lab/report.sh <logdir>
#   lookups        every DNS name it asked for, with counts
#   connections    every TCP connection: port and TLS server name / HTTP Host (or the first bytes if neither)
#   direct         TCP connections to hard-coded addresses (no DNS lookup first): worth a close look
#   http           plain-text HTTP requests (the full request line)
#   other          non-TCP traffic the firewall dropped (UDP broadcasts, NTP, discovery protocols)
set -u; L=${1:?logdir}; LAB=${LAB_IP:-192.168.77.1}
echo "== lookups"; grep -oE 'query\[[A-Z]+\] [^ ]+' "$L/dns.log" | awk '{print $2}' | sort | uniq -c | sort -rn
echo "== connections (count, port, name)"
python3 -I - "$L/connections.jsonl" "$LAB" <<'P'
import json, sys, collections
recs = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
c = collections.Counter()
for r in recs:
    ip, port = r['dst'].rsplit(':', 1)
    name = r.get('tls_name') or r.get('host') or ('raw:' + r.get('first_bytes', '')[:16])
    c[(port, name)] += 1
for (p, n), k in c.most_common(): print(f'{k:5} {p:>5} {n}')
direct = [r for r in recs if not r['dst'].startswith(sys.argv[2] + ':')]
print('== direct (no DNS; count, destination, name)')
for (d, n), k in collections.Counter((r['dst'], r.get('tls_name') or r.get('host') or '-') for r in direct).most_common():
    print(f'{k:5} {d} {n}')
if not direct: print('    none')
print('== http (count, host, request)')
for (h, q), k in collections.Counter((r.get('host'), r['http'][:150]) for r in recs if r.get('http')).most_common():
    print(f'{k:5} {h} {q}')
P
echo "== other (dropped; count, protocol, port, destination)"
# Only this run: from when its log folder was started (or SINCE="2026-01-01 10:00").
S0=${SINCE:-@$(stat -c %W "$L/dns.log" 2>/dev/null | grep -v '^0$' || stat -c %Y "$L")}
journalctl -k --no-pager --since "$S0" -g 'hy320lab-(in|fwd|out)-drop' -o cat 2>/dev/null |
  awk '{p=d=t=""; for(i=1;i<=NF;i++){if($i~/^PROTO=/)p=substr($i,7); if($i~/^DPT=/)t=substr($i,5); if($i~/^DST=/)d=substr($i,5)} print p, t, d}' |
  sort | uniq -c | sort -rn
