#!/bin/bash
# First-time setup of a Raspberry Pi running Kali Linux as the analysis host. Run on the Pi: sudo ./setup-pi.sh
# Put your SSH public key on the Pi first (ssh-copy-id kali@<pi>): this turns password logins off.
# Then run harden-pi.sh. Everything here is plain Debian config and can be undone by deleting the files it names.
#   - analysis tools (adb, fastboot, sparse/ext4/erofs tools, apktool, jadx, tshark, tcpdump, nmap, binwalk)
#   - hostapd and dnsmasq installed but never started as services: lab/lab.sh runs them by hand
#   - no desktop at boot (saves RAM on a 1 GB Pi; `sudo systemctl set-default graphical.target` brings it back)
#   - Wi-Fi power saving off (it made SSH drop every ~30 s)
#   - the projector's USB ID usable by the kali user for adb
#   - no IP forwarding, so nothing can be routed through the Pi
#   - SSH: keys only, no root, kali only
#   - firewall: drop everything coming in except SSH from the home network on wlan0
set -eu; U=${SUDO_USER:-kali}
[ "$(id -u)" = 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ -s "/home/$U/.ssh/authorized_keys" ] || { echo "Add your SSH key first (ssh-copy-id $U@<pi>): this script turns passwords off." >&2; exit 1; }
LAN=${LAN:-$(ip -4 route show dev wlan0 scope link | awk '{print $1; exit}')}
[ -n "$LAN" ] || { echo "wlan0 has no network; connect the Pi to Wi-Fi first, or set LAN=192.168.1.0/24" >&2; exit 1; }

apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq adb fastboot android-sdk-libsparse-utils e2fsprogs erofs-utils \
  apktool jadx tshark tcpdump nmap binwalk dnsmasq-base hostapd iw openssl python3 >/dev/null
systemctl mask --now hostapd dnsmasq 2>/dev/null || true
systemctl set-default multi-user.target >/dev/null
C=$(nmcli -g GENERAL.CONNECTION device show wlan0); [ -n "$C" ] && nmcli connection modify "$C" 802-11-wireless.powersave 2

echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="1f3a", MODE="0660", GROUP="plugdev", TAG+="uaccess"' > /etc/udev/rules.d/51-hy320.rules
usermod -aG plugdev "$U"; udevadm control --reload

printf 'net.ipv4.ip_forward=0\nnet.ipv6.conf.all.forwarding=0\n' > /etc/sysctl.d/90-no-forwarding.conf; sysctl -q --system

cat > /etc/ssh/sshd_config.d/10-hardening.conf <<S
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowUsers $U
MaxAuthTries 10
AllowAgentForwarding no
X11Forwarding no
S
sshd -t && systemctl reload ssh

cat > /etc/nftables-hy320.nft <<F
table inet hy320
delete table inet hy320
table inet hy320 {
  chain input {
    type filter hook input priority 0; policy drop;
    ct state established,related accept
    ct state invalid drop
    iif lo accept
    ip protocol icmp accept
    meta l4proto ipv6-icmp accept
    udp dport { 68, 546 } accept
    iifname "wlan0" ip saddr $LAN tcp dport 22 accept
  }
  chain forward { type filter hook forward priority 0; policy drop; }
}
F
printf '#!/usr/sbin/nft -f\ninclude "/etc/nftables-hy320.nft"\n' > /etc/nftables.conf
nft -c -f /etc/nftables.conf && systemctl enable --now nftables >/dev/null && nft -f /etc/nftables.conf
echo "done: SSH allowed from $LAN on wlan0 only. Next: sudo ./harden-pi.sh"
