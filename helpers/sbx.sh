#!/bin/bash
# Run a command as hy320scan in the same sandbox as the scan: sbx.sh '<bash commands>'
exec sudo systemd-run --wait --pipe --quiet --uid=hy320scan --gid=hy320scan -p PrivateNetwork=yes -p NoNewPrivileges=yes \
  -p ProtectSystem=strict -p ProtectHome=yes -p PrivateTmp=yes -p ReadWritePaths=/srv/hy320/scan -p MemoryMax=${MEM:-500M} \
  -p WorkingDirectory=/srv/hy320/scan -E PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin -E HOME=/srv/hy320/scan bash -c "$1"
