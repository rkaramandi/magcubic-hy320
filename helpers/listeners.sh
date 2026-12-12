# Which init services run as root and have a program that can open a listening socket? Names only.
cd /srv/hy320/scan
for rc in $(find fs/system_a/system/etc/init fs/vendor_a/etc/init fs/product_a/etc/init -name '*.rc' 2>/dev/null) fs/system_a/system/etc/init/hw/*.rc fs/vendor_a/etc/init/hw/*.rc; do
  [ -f "$rc" ] || continue
  awk -v F="$rc" '/^service /{if(s!="")print s, prog, u, dis, F; s=$2; prog=$3; u="root"; dis="auto"} /^ +user /{u=$2} /^ +disabled/{dis="disabled"} END{if(s!="")print s, prog, u, dis, F}' "$rc"
done | awk '$3=="root"' | sort -u > root-services.txt
while read -r s prog u dis rc; do
  f=""; for c in fs/system_a$prog fs/system_a/system${prog#/system} fs/vendor_a${prog#/vendor} fs/product_a${prog#/product}; do [ -f "$c" ] && { f=$c; break; }; done
  [ -n "$f" ] || continue; head -c4 "$f" | grep -q ELF || { echo "$s $dis script"; continue; }
  if readelf -Ws --dyn-syms "$f" 2>/dev/null | awk '$7=="UND"{print $8}' | sed 's/@.*//' | grep -qx listen; then echo "$s $dis listen ${prog##*/}"
  elif readelf -d "$f" 2>/dev/null | grep -q NEEDED; then :; else echo "$s $dis static ${prog##*/}"; fi
done < root-services.txt
