cd /srv/hy320/scan
for s in ytb replace_file; do read -r _ prog _ _ rc < <(grep -E "^$s " root-services.txt); f=$(ls fs/system_a$prog fs/vendor_a${prog#/vendor} 2>/dev/null | head -1)
  echo "$s: ${prog} in ${rc#fs/}, $(wc -l < "$f") lines; runs: $(grep -oE '(^|[;&| ])(/[a-z_/]+/)?(am|pm|cmd|settings|setprop|start|stop|cp|mv|rm|chmod|chown|ln|mount|nc|busybox|toybox|sh|logwrapper|app_process)( |$)' "$f" | tr -s ' ' | sed 's/^[;&| ]//' | sort | uniq -c | tr '\n' ' ')"
  echo "   triggered: $(awk -v s=$s '/^on /{on=$0} $1=="start" && $2==s {print on}' fs/*/etc/init/*.rc fs/system_a/system/etc/init/*.rc fs/system_a/system/etc/init/hw/*.rc 2>/dev/null | tr '\n' ';')"
done
echo "--- programs of running root daemons: imports listen? mentions 1234?"
for p in /vendor/bin/tvserver /system/bin/systemmixservice /vendor/bin/systemmixservice /system/bin/gpioservice /vendor/bin/gpioservice /vendor/bin/tee_supplicant /vendor/bin/crda.uevent /vendor/bin/preload_bt /system/bin/preload_bt; do
  f=fs/system_a$p; [ -f "$f" ] || f=fs/vendor_a${p#/vendor}; [ -f "$f" ] || continue
  l=$(readelf -Ws --dyn-syms "$f" 2>/dev/null | awk '$7=="UND"{print $8}' | sed 's/@.*//' | grep -cxE 'listen|bind')
  echo "  ${p##*/}: listen/bind imports=$l  '1234' strings=$(strings -n4 "$f" | grep -cw 1234)  libs=$(readelf -d "$f" | grep -oE '\[lib[^]]+\]' | grep -vE 'libc\.|libm\.|libdl\.|libc\+\+|liblog|libutils|libcutils|libbinder|libhidl|libbase|libhardware' | tr -d '[]' | tr '\n' ' ')"
done
echo "--- kernel modules with in-kernel socket servers:"
for m in fs/vendor_dlkm_a/lib/modules/*.ko fs/vendor_a/lib/modules/*.ko; do [ -f "$m" ] || continue
  readelf -Ws "$m" 2>/dev/null | awk '$7=="UND"{print $8}' | grep -qxE 'kernel_listen|sock_create_kern|kernel_bind' && echo "  $(basename $m)"; done
echo "--- vendor libs that import listen and are used by those daemons:"
for lib in $(ls fs/vendor_a/lib/*.so fs/system_a/system/lib/*.so 2>/dev/null); do readelf -Ws --dyn-syms "$lib" 2>/dev/null | awk '$7=="UND"{print $8}' | sed 's/@.*//' | grep -qx listen && strings -n4 "$lib" | grep -qw 1234 && echo "  $(basename $lib) (imports listen and mentions 1234)"; done
