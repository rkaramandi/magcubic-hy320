# Helpers

Small scripts used during the analysis. They ran on the Raspberry Pi and aren't needed for the main how-to in
[`../REPRODUCE.md`](../REPRODUCE.md); they're kept so the numbers in [`../ANALYSIS.md`](../ANALYSIS.md) can be
reproduced.

| Script | Where it runs | What it does |
|---|---|---|
| `sbx.sh '<commands>'` | Pi | Runs commands as the `hy320scan` user in the same no-network, read-only sandbox the firmware scan uses. Handy for decompiling (`jadx`, `baksmali`) the unpacked firmware under `/srv/hy320/scan`. |
| `classify.sh <program>` | Pi, inside `sbx.sh` | Counts telltale imports and strings in a vendor binary, by category (network, exec, filesystem, ...). Prints counts only. Produced the `classify-*.txt` results. |
| `listeners.sh` | Pi, inside `sbx.sh` | Lists init services that run as root and whose program can open a listening socket. Names only. |
| `profile.sh` | Pi, inside `sbx.sh` | Profiles a fixed list of vendor services: how they start and what their programs can do. |
| `who1234.sh` | Pi, inside `sbx.sh` | The hunt for what owns the root listener on TCP port 1234. Reads the unpacked firmware only, never the device. |
| `focus.sh` | Pi | Prints the focused element on the projector's screen, for driving its settings UI with d-pad key events when no touch or pointer is available. |

Run the sandboxed ones like this: `./sbx.sh 'bash /srv/hy320/scan/classify.sh fs/system_a/system/bin/qw'`
(copy the script under `/srv/hy320/scan` first; the sandbox can only read what it's allowed to see).
