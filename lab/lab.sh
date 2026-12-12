#!/bin/bash
# Internet-free Wi-Fi "hy320-lab" for the projector: every lookup and connection is logged and goes nowhere.
#   sudo lab.sh start <logdir> [minutes]   |   sudo lab.sh stop      (logdir under /srv/hy320/lab; run harden-pi.sh first)
set -u; D=$(cd "$(dirname "$0")" && pwd); IF=uap0; IP=192.168.77.1
stop() {
  pkill -f "hostapd -B $D/hostapd.conf" 2>/dev/null; pkill -f "dnsmasq --conf-file=$D/dnsmasq.conf" 2>/dev/null
  pkill -u hy320lab 2>/dev/null; pkill -f "tcpdump -i $IF" 2>/dev/null
  nft delete table ip hy320lab 2>/dev/null; nft delete table inet hy320laball 2>/dev/null
  for h in $(nft -a list chain inet hy320 input 2>/dev/null | awk '/hy320lab/{print $NF}'); do nft delete rule inet hy320 input handle $h; done
  iw dev $IF del 2>/dev/null; systemctl stop hy320-lab-undo.timer 2>/dev/null; echo "lab stopped"
}
[ "${1:-}" = stop ] && { stop; exit 0; }
LOGDIR=${2:?logdir}; MIN=${3:-60}; mkdir -p "$LOGDIR"; chown kali: "$LOGDIR"
CH=$(iw dev wlan0 info | awk '/channel/{print $2; exit}'); [ -n "$CH" ] && [ "$CH" -le 14 ] || { echo "uplink not on 2.4 GHz"; exit 1; }
stop >/dev/null
systemd-run --quiet --unit=hy320-lab-undo --on-active=${MIN}m /bin/bash $D/lab.sh stop
iw dev wlan0 interface add $IF type __ap; nmcli dev set $IF managed no 2>/dev/null
MAC=$(cat /sys/class/net/wlan0/address); ip link set $IF address "02:${MAC#*:}"; ip addr add $IP/24 dev $IF; ip link set $IF up
cat > $D/hostapd.conf <<H
interface=$IF
ssid=hy320-lab
hw_mode=g
channel=$CH
auth_algs=1
wmm_enabled=1
H
cat > $D/dnsmasq.conf <<M
interface=$IF
bind-interfaces
except-interface=lo
port=53
no-resolv
no-hosts
address=/#/$IP
dhcp-range=192.168.77.50,192.168.77.150,12h
dhcp-option=3,$IP
dhcp-option=6,$IP
log-queries=extra
log-dhcp
log-facility=$LOGDIR/dns.log
M
# Lab rules: DNS/DHCP to the Pi; every other TCP is redirected to the catcher; everything else logged and dropped.
nft -f - <<N
table ip hy320lab {
  chain pre {
    type nat hook prerouting priority -100;
    iifname "$IF" tcp dport != 53 log prefix "hy320lab-tcp " counter redirect to :9999
  }
}
table inet hy320laball {
  chain labfwd {
    type filter hook forward priority -10;
    iifname "$IF" log prefix "hy320lab-fwd-drop " counter drop
    oifname "$IF" drop
  }
  chain labout {
    type filter hook output priority -10;
    oifname "$IF" ct state established,related accept
    oifname "$IF" udp sport 67 accept
    oifname "$IF" log prefix "hy320lab-out-drop " counter drop
  }
}
N
# The Pi's own firewall drops everything not listed, so open just DNS, DHCP and the catcher on the lab side.
nft "insert rule inet hy320 input iifname \"$IF\" udp dport { 53, 67 } accept comment \"hy320lab\""
nft "insert rule inet hy320 input iifname \"$IF\" tcp dport { 53, 9999 } accept comment \"hy320lab\""
nft "add rule inet hy320 input iifname \"$IF\" log prefix \"hy320lab-in-drop \" comment \"hy320lab\""
hostapd -B $D/hostapd.conf >/dev/null
dnsmasq --conf-file=$D/dnsmasq.conf
touch $LOGDIR/connections.jsonl; chown hy320lab: $LOGDIR/connections.jsonl
# A throwaway self-signed certificate: any app that accepts it doesn't check certificates (and its request gets logged).
C=/srv/hy320/lab/tls; install -d -o hy320lab -g hy320lab -m 700 $C
[ -s $C/key.pem ] || setpriv --reuid=hy320lab --regid=hy320lab --clear-groups openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -subj "/CN=lab.invalid" -keyout $C/key.pem -out $C/cert.pem 2>/dev/null
nohup setpriv --reuid=hy320lab --regid=hy320lab --clear-groups --no-new-privs python3 -I /usr/local/lib/hy320/catcher.py $LOGDIR/connections.jsonl 9999 $C/cert.pem $C/key.pem >/dev/null 2>&1 &
nohup tcpdump -i $IF -n -w $LOGDIR/capture.pcap not port 22 >/dev/null 2>&1 &
sleep 2; iw dev $IF info | grep -E "ssid|channel"; echo "lab up for $MIN min; logs in $LOGDIR"
