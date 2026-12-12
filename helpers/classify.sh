# Classify what a program can do by counting telltale imports/strings per category. Prints counts only.
f=$1; S=$(strings -n4 "$f"); D=$(readelf -Ws --dyn-syms "$f" 2>/dev/null | awk '$7=="UND"{print $8}' | sed 's/@.*//')
c() { echo "$S" | grep -cE "$1"; }; d() { echo "$D" | grep -cxE "$1"; }
echo "file: ${f#fs/}  size: $(stat -c %s "$f")  sha256: $(sha256sum "$f" | cut -c1-64)"
echo "libs: $(readelf -d "$f" 2>/dev/null | grep -oE 'NEEDED.*\[(.*)\]' | grep -oE '\[[^]]+\]' | tr -d '[]' | tr '\n' ' ')"
echo "listens (bind/listen/accept imports): $(d 'bind|listen|accept|accept4')"
echo "connects out (connect/getaddrinfo/gethostbyname): $(d 'connect|getaddrinfo|gethostbyname')"
echo "raw/packet sockets mentioned: $(c 'SOCK_RAW|AF_PACKET|PF_PACKET')"
echo "runs commands (system/popen/exec*/fork): $(d 'system|popen|execv|execve|execvp|execl|execlp|fork|vfork')"
echo "shell command strings (sh -c, /system/bin/sh): $(c '(/system/bin/sh|sh -c)')"
echo "su / root-shell references: $(c '(^|/| )su($| )|xbin/su|hotacksu')"
echo "changes SELinux or mounts (setenforce, remount, mount): $(c 'setenforce|remount|mount -o|mount\(')"
echo "installs/removes apps (pm install/uninstall, PackageInstaller): $(c 'pm (install|uninstall)|PackageInstaller|install-create')"
echo "downloads (http/https URLs, wget/curl): $(c 'https?://|wget|curl')"
echo "file ops on /data or /system: $(c '^/(data|system)/')"
echo "crypto (AES/RSA/MD5/base64): $(c 'AES|RSA|MD5|base64|EVP_')"
echo "TCP/UDP port-looking numbers near 'port': $(c '[Pp]ort')"
echo "daemon/persistence words (daemon, watchdog, respawn, init.rc): $(c 'daemon|watchdog|respawn|init\.rc')"
echo "looks like a known tool (busybox, toybox, dropbear, socat, frp, ngrok, adbd): $(c '(busybox|toybox|dropbear|socat|frpc|ngrok|adbd)')"
