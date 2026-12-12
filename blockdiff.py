#!/usr/bin/env python3
"""List the 4 KB blocks that differ between an original and a cleaned partition image, as raw-disk writes.
  blockdiff.py <map.txt> <super offset on disk> <partition> <original.img> <cleaned.img>
map.txt is the output of `lpunpack.py --map super.img`. Prints one line per run of changed blocks:
  <disk offset> <length> <offset in cleaned.img>
All offsets are in bytes and 4 KB aligned. Stops if a changed block falls outside the partition's mapped pieces."""
import sys, os
BS = 4096
mapf, superoff, part, orig, new = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
ext = [(int(a), int(b), int(c)) for n, a, b, c in (l.split() for l in open(mapf)) if n == part]
if not ext: sys.exit(f'{part} not in {mapf}')
if os.path.getsize(orig) != os.path.getsize(new): sys.exit('images differ in size')

def disk(off):
    for lpos, spos, ln in ext:
        if lpos <= off < lpos + ln: return superoff + spos + (off - lpos)
    sys.exit(f'offset {off} is not mapped')

runs = []
with open(orig, 'rb') as a, open(new, 'rb') as b:
    off = 0
    while True:
        x, y = a.read(BS), b.read(BS)
        if not x: break
        if x != y:
            d = disk(off)
            if runs and runs[-1][0] + runs[-1][1] == d and runs[-1][2] + runs[-1][1] == off: runs[-1][1] += BS
            else: runs.append([d, BS, off])
        off += BS
for d, ln, o in runs:
    assert d % BS == 0 and o % BS == 0
    print(d, ln, o)
print(f'{part}: {sum(r[1] for r in runs)} bytes in {len(runs)} runs', file=sys.stderr)
