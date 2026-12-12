#!/bin/bash
# Keep the projector from reaching back into the Pi. Run once on the Pi from this folder: sudo ./harden-pi.sh
#  - console password login off (SSH keys only; undo with: sudo passwd kali)
#  - new USB interfaces start switched off; hy320-usbguard switches on only ADB, hubs and known devices,
#    and on the projector's port only ADB, so the projector can't pose as a keyboard, disk or network card
#  - SSH only from the home network on wlan0, never from the lab Wi-Fi; reverse-path filtering on
#  - unprivileged users for the parts that touch projector data: hy320lab (traffic catcher), hy320scan (firmware scan)
set -eu; HERE=$(cd "$(dirname "$0")" && pwd); PORT=${PORT:-1-1.3}
[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
passwd -l kali >/dev/null && echo "console password login off for kali"
for u in hy320lab hy320scan; do id $u >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin $u; done
install -d -o kali -g kali -m 755 /srv/hy320 /srv/hy320/lab; install -d -o hy320scan -g hy320scan -m 755 /srv/hy320/scan
install -d -m 755 /usr/local/lib/hy320
install -m 644 "$HERE/scan.sh" "$HERE/lpunpack.py" /usr/local/lib/hy320/
[ -f "$HERE/lab/catcher.py" ] && install -m 644 "$HERE/lab/catcher.py" /usr/local/lib/hy320/
command -v fsck.erofs >/dev/null || apt-get install -y -qq erofs-utils >/dev/null

cat > /usr/local/sbin/hy320-usbguard <<G
#!/bin/sh
# Called by udev for each new USB interface (they start switched off): switch on only what we trust.
I=/sys\$1; P=\${I%/*}; n=\${P##*/}
c=\$(cat \$I/bInterfaceClass) s=\$(cat \$I/bInterfaceSubClass) p=\$(cat \$I/bInterfaceProtocol) v=\$(cat \$P/idVendor)
ok=0
[ "\$c\$s\$p" = ff4201 ] && ok=1                 # ADB
[ "\$c" = 09 ] && ok=1                           # hubs
case \$v in 0424|046d|1d6b) ok=1;; esac          # the Pi's own hub and Ethernet, Logitech receiver, root hubs
case "\$v \$n" in 1f3a*|2207*|*" $PORT") [ "\$c\$s\$p" = ff4201 ] || ok=0;; esac   # projector: ADB only
if [ \$ok = 1 ]; then echo 1 > \$I/authorized; else logger -t hy320-usbguard "blocked \$v class \$c/\$s/\$p on \${I##*/}"; fi
G
chmod 755 /usr/local/sbin/hy320-usbguard
cat > /etc/udev/rules.d/49-hy320-usbguard.rules <<'R'
ACTION!="add", GOTO="hy320_end"
SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", KERNEL=="usb[0-9]*", ATTR{interface_authorized_default}="0"
SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", RUN+="/usr/local/sbin/hy320-usbguard %p"
LABEL="hy320_end"
R
udevadm control --reload
for b in /sys/bus/usb/devices/usb*; do echo 0 > $b/interface_authorized_default; done; echo "usb guard on"

cat > /etc/sysctl.d/91-hy320-rpfilter.conf <<'R'
net.ipv4.conf.all.rp_filter=1
net.ipv4.conf.default.rp_filter=1
R
sysctl -q --system

F=/etc/nftables-hy320.nft
if [ -f $F ] && ! grep -q 'iifname "wlan0" ip saddr .* tcp dport 22' $F; then   # setup-pi.sh already writes it this way
  cp $F $F.bak
  sed -i -E 's|^    ip saddr ([0-9./]+) tcp dport 22 accept|    iifname "wlan0" ip saddr \1 tcp dport 22 accept|' $F
  nft -c -f $F
  # Put the old rules back in 3 minutes unless a fresh SSH login cancels it (systemctl stop hy320-fw-rollback.timer).
  systemd-run --quiet --unit=hy320-fw-rollback --on-active=3m /usr/sbin/nft -f $F.bak
  nft -f $F; echo "ssh now only from wlan0; confirm with a new login, then: sudo systemctl stop hy320-fw-rollback.timer"
fi
