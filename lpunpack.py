#!/usr/bin/env python3
"""Extract logical partitions from a raw Android super image: lpunpack.py super.img outdir [name ...]
   lpunpack.py --map super.img   prints each partition's pieces: name, offset in the partition, offset in super, length (bytes)"""
import os, struct, sys, hashlib
SECTOR = 512

def read_layout(f):
    f.seek(4096)
    geo = f.read(52)
    magic, size, ck, max_size, slots, _ = struct.unpack('<II32sIII', geo)
    if magic != 0x616c4467: sys.exit('Not a raw super image (no geometry block).')
    if hashlib.sha256(geo[:8] + bytes(32) + geo[40:]).digest() != ck: sys.exit('Super geometry checksum is wrong.')
    f.seek(12288); h = f.read(max_size)
    magic, _, _, hsize = struct.unpack_from('<IHHI', h)
    if magic != 0x414C5030: sys.exit('No partition table in super.')
    hc = h[12:44]
    if hashlib.sha256(h[:12] + bytes(32) + h[44:hsize]).digest() != hc: sys.exit('Super header checksum is wrong.')
    tsize, tck = struct.unpack_from('<I32s', h, 44)
    t = h[hsize:hsize + tsize]
    if hashlib.sha256(t).digest() != tck: sys.exit('Super table checksum is wrong.')
    (po, pn, ps), (eo, en, es) = [struct.unpack_from('<III', h, 80 + 12 * i) for i in (0, 1)]
    parts = []
    for i in range(pn):
        name, _, first, num, _ = struct.unpack_from('<36sIIII', t, po + i * ps)
        ext = [struct.unpack_from('<QIQI', t, eo + (first + k) * es) for k in range(num)]
        parts.append((name.rstrip(b'\0').decode(), ext))
    return parts

def show_map(src):
    with open(src, 'rb') as f:
        for name, ext in read_layout(f):
            pos = 0
            for sectors, kind, start, _src in ext:
                if kind == 0: print(name, pos, start * SECTOR, sectors * SECTOR)
                pos += sectors * SECTOR

def main():
    if sys.argv[1] == '--map': return show_map(sys.argv[2])
    src, out, want = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(out, exist_ok=True)
    with open(src, 'rb') as f:
        total = os.path.getsize(src); parts = read_layout(f)
        missing = set(want) - {n for n, _ in parts}
        if missing: sys.exit('Not in super: ' + ', '.join(sorted(missing)))
        for name, ext in parts:
            size = sum(e[0] for e in ext) * SECTOR
            if want and name not in want:
                print(f'{name} {size}'); continue
            if not size: print(f'{name} 0 (empty)'); continue
            with open(os.path.join(out, os.path.basename(name) + '.img'), 'wb') as o:
                for sectors, kind, start, _src in ext:
                    left = sectors * SECTOR
                    if kind == 1:
                        o.seek(left, 1); continue
                    if kind != 0: sys.exit(f'{name}: unknown extent type {kind}')
                    f.seek(start * SECTOR)
                    if start * SECTOR + left > total: sys.exit(f'{name}: super image is truncated')
                    while left:
                        b = f.read(min(left, 1 << 22)); o.write(b); left -= len(b)
                o.truncate(size)
            print(f'{name} {size} extracted')
if __name__ == '__main__': main()
