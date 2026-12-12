import struct, sys, uuid
d = open(sys.argv[1], 'rb').read()
for lba in (512, 4096):
    if d[lba:lba+8] == b'EFI PART': break
else: sys.exit('no GPT header at LBA 1')
ss = lba
ent_lba, n, esz = struct.unpack_from('<QII', d, ss + 72)
for i in range(n):
    e = d[ent_lba*ss + i*esz: ent_lba*ss + (i+1)*esz]
    if len(e) < 128 or e[:16] == bytes(16): continue
    first, last = struct.unpack_from('<QQ', e, 32)
    name = e[56:128].decode('utf-16-le').rstrip('\0')
    print(f'{name} {first*ss} {(last-first+1)*ss}')
