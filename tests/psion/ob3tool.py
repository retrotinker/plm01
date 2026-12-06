#!/usr/bin/env python3
"""Check plmob3's output against the documented formats, and load its
procedure for sim6801.

  ob3tool.py check FILE.OB3 LOW.s19 HIGH.s19 [-m N] [-s N] [-w] [FILE.OPK NAME]
      checks the OB3 file (and the OPK image, which must hold it as
      procedure NAME) and that its relocation table lists exactly the
      bytes where the two links differ; prints nothing if all is well,
      else what is wrong (exit status 1)
  ob3tool.py srec FILE.OB3 ADDR
      prints S-records of the procedure's Q code at ADDR (hex), followed
      by its variable space zeroed, as OPL loads it (for
      tests/psion/fakeos.s)

The formats: https://www.jaapsch.net/psion/fileform.htm (OB3 4.3, OPK
4.5, packs 1.1, records 2.1-2.5, procedure files 3.2),
https://www.jaapsch.net/psion/qcodes.htm (the procedure's object code,
3), and the Technical Reference Manual, chapter 17
(https://www.jaapsch.net/psion/tech17.htm): the Q codes plmob3 uses."""
import sys

errors = []


def err(msg):
    errors.append(msg)


def w16(b, i):
    return b[i] << 8 | b[i + 1]


def read_srec(path):
    mem = {}
    entry = None
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            n = int(line[2:4], 16)
            rec = bytes.fromhex(line[4:4 + 2 * n])
            if line[1] == '1':
                a = w16(rec, 0)
                for i, v in enumerate(rec[2:-1]):
                    mem[a + i] = v
            elif line[1] == '9':
                entry = w16(rec, 0)
    lo, hi = min(mem), max(mem) + 1
    return lo, bytes(mem.get(a, 0) for a in range(lo, hi)), entry


def parse_ob3(data):
    """the procedure file's data block from an OB3 file"""
    if data[:3] != b'ORG':
        err('OB3: no "ORG"')
    if w16(data, 3) != len(data) - 6:
        err('OB3: length word %d, file %d' % (w16(data, 3), len(data)))
    if data[5] != 0x83:
        err('OB3: file type $%02X, not $83 (a procedure)' % data[5])
    return data[6:]


def parse_block(blk):
    """the object code (header and Q code) from a procedure's data block"""
    olen = w16(blk, 0)
    obj = blk[2:2 + olen]
    if 2 + olen + 2 > len(blk):
        err('data block: object code longer than the block')
        return None, None
    slen = w16(blk, 2 + olen)
    if slen != 0 or 4 + olen != len(blk):
        err('data block: a source part (%d bytes) or extra bytes' % slen)
    vars_, qlen, npar = w16(obj, 0), w16(obj, 2), obj[4]
    if npar != 0:
        err('header: %d parameters' % npar)
    for i, what in ((5, 'globals'), (7, 'externals'), (9, 'string fix-ups'),
                    (11, 'array fix-ups')):
        if w16(obj, i):
            err('header: %s table not empty' % what)
    if 13 + qlen != len(obj):
        err('header: Q code length %d, object code %d' % (qlen, len(obj)))
    return vars_, obj[13:]


def check(args):
    ob3, lo_path, hi_path = args[0], args[1], args[2]
    rest = args[3:]
    mem, stack = 0, 256              # plmob3's defaults
    wait = False
    opk = name = None
    while rest:
        a = rest.pop(0)
        if a == '-m':
            mem = int(rest.pop(0), 0)
        elif a == '-s':
            stack = int(rest.pop(0), 0)
        elif a == '-w':
            wait = True
        else:
            opk, name = a, rest.pop(0)
    data = open(ob3, 'rb').read()
    blk = parse_ob3(data)
    vars_, q = parse_block(blk)
    if q is None:
        return
    if vars_ != mem + stack + 2:
        err('header: variable space %d, not %d' % (vars_, mem + stack + 2))
    if q[0] != 0x89:
        err('Q code: starts with $%02X, not QCO_RUN_ASSEM' % q[0])
    lo_base, lo, lo_entry = read_srec(lo_path)
    hi_base, hi, hi_entry = read_srec(hi_path)
    if hi_base != lo_base + 0x101 or len(hi) != len(lo) or hi_entry != lo_entry + 0x101:
        err('the links: not the same program $0101 apart')
        return
    # the image ends the Q code
    img = len(q) - len(lo)
    if q[img:] != lo:
        err('Q code: does not end with the program as linked at $%04X' % lo_base)
        return
    # the tail: after the stub ([GET, DROP_WORD] INT_CON w INT_TO_NUM RETURN)
    # then the relocation table, which runs up to the image
    diffs = [i for i in range(len(lo)) if lo[i] != hi[i]]
    want = []
    i = 0
    while i < len(diffs):
        a = diffs[i]
        if i + 1 >= len(diffs) or diffs[i + 1] != a + 1 or \
           (w16(hi, a) - w16(lo, a)) & 0xFFFF != 0x101:
            err('the links differ at $%04X in a way plmob3 should have refused' % a)
            return
        want.append(a)
        i += 2
    table = bytearray()
    last = -1
    for a in want:
        d = a - last
        while d > 255:
            table.append(0)
            d -= 255
        table.append(d)
        last = a
    tbl = img - len(table)
    if bytes(q[tbl:img]) != bytes(table):
        err('Q code: the relocation table does not list the addresses where the links differ')
    tail = bytes([0x91, 0x83]) if wait else b''
    tail += bytes([0x22, 0, 0, 0x86, 0x79])
    if q[tbl - len(tail):tbl] != tail:
        err('Q code: not %s before the relocation table' % tail.hex(' '))
    stub = q[1:tbl - len(tail)]
    if len(stub) > 254:
        err('Q code: the stub is %d bytes' % len(stub))
    if opk:
        check_opk(open(opk, 'rb').read(), name, blk)


def check_opk(data, name, blk):
    if data[:3] != b'OPK':
        err('OPK: no "OPK"')
    n = data[3] << 16 | w16(data, 4)
    pack = data[6:]
    if n != len(pack):
        err('OPK: length %d, pack data %d' % (n, len(pack)))
    flags, size = pack[0], pack[1]
    if flags & 0x01 or not flags & 0x02 or not flags & 0x08 or not flags & 0x10:
        err('pack header: flags $%02X (not a valid, writable, non-bootable datapak)' % flags)
    if size * 8192 < len(pack) or size not in (1, 2, 4, 8, 16):
        err('pack header: size %d (8K blocks) for %d bytes' % (size, len(pack)))
    if bool(flags & 0x04) != (size > 2):
        err('pack header: paged flag for a %dK pack' % (size * 8))
    if (w16(pack, 0) + w16(pack, 2) + w16(pack, 4) + w16(pack, 6)) & 0xFFFF != w16(pack, 8):
        err('pack header: checksum')
    if pack[10:21] != b'\x09\x81MAIN    \x90':
        err('pack: no MAIN file header after the pack header')
    if pack[21:23] != b'\x09\x83' or pack[23:31] != ('%-8s' % name).encode() or pack[31] != 0:
        err('pack: no procedure %s after MAIN' % name)
    if pack[32:34] != b'\x02\x80' or w16(pack, 34) != len(blk):
        err('pack: no long record of %d bytes after the procedure\'s name' % len(blk))
    if pack[36:36 + len(blk)] != blk:
        err('pack: the long record is not the OB3 file\'s data block')
    if pack[36 + len(blk):] != b'\xff\xff':
        err('pack: not $FFFF after the procedure')


def srec(args):
    data = open(args[0], 'rb').read()
    vars_, q = parse_block(parse_ob3(data))
    if errors:
        return
    addr = int(args[1], 16)
    image = q + bytes(vars_)
    out = []
    for off in range(0, len(image), 16):
        chunk = image[off:off + 16]
        a = addr + off
        rec = bytes([len(chunk) + 3, a >> 8, a & 0xFF]) + chunk
        out.append('S1' + rec.hex().upper() + '%02X' % (~sum(rec) & 0xFF))
    rec = bytes([3, addr >> 8, addr & 0xFF])
    out.append('S9' + rec.hex().upper() + '%02X' % (~sum(rec) & 0xFF))
    print('\n'.join(out))


def main():
    if len(sys.argv) >= 5 and sys.argv[1] == 'check':
        check(sys.argv[2:])
    elif len(sys.argv) == 4 and sys.argv[1] == 'srec':
        srec(sys.argv[2:])
    else:
        print(__doc__.split('\n\n')[1], file=sys.stderr)
        sys.exit(2)
    for e in errors:
        print(e)
    sys.exit(1 if errors else 0)


main()
