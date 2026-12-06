#!/usr/bin/env python3
"""Decode and check an Epson HX-20 cassette recording (a WAV file written
by plmhx20), independently of plmhx20, against the HX-20's documented
cassette format (Software Reference Manual, chapter 6, "Cassette
input/output"; chapter 9, "Load module") and what its ROM writes.

    castool.py check FILE.wav PROG.s19 NAME EXT S|L
        decode FILE.wav and check every block, the header (file NAME.EXT,
        short (S) or long (L) gaps between data blocks), the gaps, the bit
        timing and the load module, whose memory image and entry point
        must be exactly PROG.s19's
    castool.py srec FILE.wav
        print the decoded program as S-records (S1, then S9 with its entry
        point), to be loaded into the simulator

The format:
  bits     a rising edge, high for half the period, low for the other half;
           the period (rising edge to rising edge) is 626 E cycles (614.4
           kHz: 1.019 ms) for '1', 312 (0.508 ms) for '0'; the HX-20 takes
           a period of more than about 750 us as '1' (6.2.4)
  bytes    8 bits, bit 0 first, then a '1' stop bit (6.2.1)
  block    80 '0' bits, a '1', then the bytes FF AA (synchronization,
           6.2.2, table 6.3), the identification (H/D/E, the block number
           high byte first, the copy number 0/1), the data (80 bytes for H
           and E, the header's block length, 256, for D), the CRC-CCITT
           (polynomial x^16+x^12+x^5+1, 6.13.1) of identification and data,
           low byte first, so that the CRC over them all is 0 (6.9), then
           AA 00 (table 6.3)
  file     the header block, the data blocks, the EOF block, each written
           twice (6.5, 6.10.1), with gaps of '1' bits: 5 s (625 bytes)
           before and after the file (6.5), 15 bytes around each copy, and
           between blocks the header's interblock gap: short (15 bytes,
           'S' in column 21) or long (125 bytes) (6.6, 6.7); the gap after
           the header and before the EOF block is always long
  header   columns 0-3 HDR1, 4-11 the name, 12-19 the type (3 characters,
           then 02, which BASIC's LOADM wants of a machine-language file),
           20 '2', 21 the gap, 22-26 the block length, 32-43 the date and
           time, 52-59 "HX-20   " (table 6.4); EOF: "EOF " (table 6.5)
  data     the binary load module (9.2): records of a length n, the
           address (high byte first), n data bytes and a checksum that
           makes the record's sum 0; a last record of length 0 gives the
           entry point
"""
import re
import struct
import sys

E_CLOCK = 614400
ONE, ZERO = 626, 312            # bit periods in E cycles
GAP_FILE, GAP_LONG, GAP_SHORT = 625, 125, 15


class Bad(Exception):
    pass


def read_wav(path):
    data = open(path, 'rb').read()
    if data[:4] != b'RIFF' or data[8:12] != b'WAVE':
        raise Bad('not a WAV file')
    pos, fmt, samples = 12, None, None
    while pos + 8 <= len(data):
        cid, size = data[pos:pos + 4], struct.unpack('<I', data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + size]
        if cid == b'fmt ':
            fmt = struct.unpack('<HHIIHH', body[:16])
        elif cid == b'data':
            samples = body
        pos += 8 + size + (size & 1)
    if fmt is None or samples is None:
        raise Bad('no fmt or data chunk')
    tag, channels, rate, byterate, align, bits = fmt
    if (tag, channels, bits, align) != (1, 1, 8, 1) or byterate != rate:
        raise Bad('not 8-bit mono PCM: %r' % (fmt,))
    if rate != 44100:
        raise Bad('sample rate %d, not 44100' % rate)
    return rate, samples


def bits_of(rate, samples, strict):
    """the bits, from the rising edges; with strict, check the timing"""
    level = bytes(1 if v >= 128 else 0 for v in range(256))
    s = samples.translate(level)
    rises = [m.start() + 1 for m in re.finditer(b'\x00\x01', s)]
    falls = [m.start() + 1 for m in re.finditer(b'\x01\x00', s)]
    if len(rises) < 2:
        raise Bad('no signal')
    tol = 1.5 / rate                        # a sample and a half
    bits = []
    fi = 0
    for a, b in zip(rises, rises[1:]):
        period = (b - a) / rate
        one = period > 750e-6
        bits.append(1 if one else 0)
        if strict:
            want = (ONE if one else ZERO) / E_CLOCK
            if abs(period - want) > tol:
                raise Bad('a bit of %.1f us at sample %d (%.1f us expected)'
                          % (period * 1e6, a, want * 1e6))
            while fi < len(falls) and falls[fi] <= a:
                fi += 1
            if fi >= len(falls) or falls[fi] >= b:
                raise Bad('no falling edge in the bit at sample %d' % a)
            high = (falls[fi] - a) / rate
            if abs(high - want / 2) > tol:
                raise Bad('high for %.1f us at sample %d (%.1f us expected)'
                          % (high * 1e6, a, want / 2 * 1e6))
    return bits


def crc_ccitt(data):
    crc = 0
    for v in data:
        for i in range(8):
            c = (crc ^ (v >> i)) & 1
            crc >>= 1
            if c:
                crc ^= 0x8408
    return crc


def parse(bits):
    """the blocks: (gap of '1's before, kind, number, copy, data); and the
    '1's after the last"""
    blocks = []
    i, n = 0, len(bits)

    def byte():
        nonlocal i
        if i + 9 > n:
            raise Bad('the recording ends inside a byte')
        v = sum(bits[i + k] << k for k in range(8))
        if bits[i + 8] != 1:
            raise Bad('no stop bit at bit %d' % (i + 8))
        i += 9
        return v

    data_len = None
    while True:
        ones = 0
        while i < n and bits[i] == 1:
            ones += 1
            i += 1
        if i == n:
            return blocks, ones
        zeros = 0
        while i < n and bits[i] == 0:
            zeros += 1
            i += 1
        if zeros != 80:
            raise Bad('%d zero bits before a block at bit %d (80 expected)' % (zeros, i))
        i += 1                              # the '1' the bytes follow
        if byte() != 0xFF or byte() != 0xAA:
            raise Bad('no synchronization (FF AA) at bit %d' % i)
        ident = [byte() for _ in range(4)]
        kind = chr(ident[0])
        if kind in 'HE':
            length = 80
        elif kind == 'D':
            if data_len is None:
                raise Bad('a data block before the header')
            length = data_len
        else:
            raise Bad('block kind %r' % kind)
        body = [byte() for _ in range(length)]
        bcc = [byte(), byte()]
        if crc_ccitt(ident + body + bcc) != 0:
            raise Bad('CRC error in block %s %d copy %d' % (kind, ident[1] << 8 | ident[2], ident[3]))
        if crc_ccitt(ident + body) != bcc[0] | bcc[1] << 8:
            raise Bad('BCC not low byte first')
        if byte() != 0xAA or byte() != 0x00:
            raise Bad('no postamble (AA 00) after block %s' % kind)
        if kind == 'H':
            data_len = int(bytes(body[22:27]).decode('ascii'))
        blocks.append((ones, kind, ident[1] << 8 | ident[2], ident[3], bytes(body)))


def decode(path, strict):
    rate, samples = read_wav(path)
    bits = bits_of(rate, samples, strict)
    blocks, tail = parse(bits)
    if len(blocks) < 6 or len(blocks) % 2:
        raise Bad('%d blocks' % len(blocks))
    pairs = [blocks[k:k + 2] for k in range(0, len(blocks), 2)]
    for a, b in pairs:
        if a[1:3] != b[1:3] or a[3] != 0 or b[3] != 1 or a[4] != b[4]:
            raise Bad('block %s %d is not written twice (copies 0, 1)' % (a[1], a[2]))
    kinds = ''.join(p[0][1] for p in pairs)
    if not re.fullmatch('HD+E', kinds):
        raise Bad('blocks %s (H, D..., E expected)' % kinds)
    for k, p in enumerate(pairs):
        if p[0][2] != k:
            raise Bad('block %s numbered %d (%d expected)' % (p[0][1], p[0][2], k))
    return pairs, tail


def load_module(pairs):
    stream = b''.join(p[0][4] for p in pairs[1:-1])
    image, i, entry = {}, 0, None
    while True:
        if i + 4 > len(stream):
            raise Bad('the load module has no last record')
        n = stream[i]
        rec = stream[i:i + n + 4]
        if len(rec) != n + 4:
            raise Bad('a record past the data')
        if sum(rec) & 0xFF:
            raise Bad('bad checksum in the record at %d' % i)
        addr = rec[1] << 8 | rec[2]
        if n == 0:
            entry = addr
            i += 4
            break
        if n > 64:
            raise Bad('a record of %d bytes (the monitor writes up to 64)' % n)
        for k in range(n):
            if addr + k in image:
                raise Bad('$%04X loaded twice' % (addr + k))
            image[addr + k] = rec[3 + k]
        i += n + 4
    if any(stream[i:]):
        raise Bad('data after the last record')
    if len(stream) - i >= 256:
        raise Bad('a data block after the last record')
    return image, entry


def read_srec(path):
    image, entry = {}, None
    for line in open(path):
        line = line.strip()
        if not line:
            continue
        rec = bytes.fromhex(line[2:])
        if line[1] == '1':
            addr = rec[1] << 8 | rec[2]
            for k, v in enumerate(rec[3:-1]):
                image[addr + k] = v
        elif line[1] == '9':
            entry = rec[1] << 8 | rec[2]
    return image, entry


def check(wav, srec, name, ext, gaps):
    pairs, tail = decode(wav, True)
    h = pairs[0][0][4]
    if h[0:4] != b'HDR1':
        raise Bad('header: %r, not HDR1' % h[0:4])
    if h[4:12] != name.ljust(8).encode() or h[12:15] != ext.ljust(3).encode():
        raise Bad('header: file %r.%r' % (h[4:12], h[12:20]))
    if h[15] != 2:
        raise Bad('header: type byte 3 is %02X, not 02 (LOADM loads only those)' % h[15])
    if h[20:21] != b'2':
        raise Bad('header: record type %r, not 2' % h[20:21])
    short = {'S': True, 'L': False}[gaps]
    if h[21:22] != (b'S' if short else b' '):
        raise Bad('header: interblock gap %r' % h[21:22])
    if int(h[22:27]) != 256:
        raise Bad('header: block length %r' % h[22:27])
    if not h[32:44].isdigit():
        raise Bad('header: date and time %r' % h[32:44])
    if h[52:60] != b'HX-20   ':
        raise Bad('header: system name %r' % h[52:60])
    if pairs[-1][0][4][0:4] != b'EOF ':
        raise Bad('EOF block: %r' % pairs[-1][0][4][0:4])
    # the gaps: '1' bits before each block (after the previous block's
    # postamble and its stop bit come that block's gap after it, then the
    # next one's gap before it)
    g = GAP_SHORT if short else GAP_LONG
    want = []
    for k, p in enumerate(pairs):
        kind = p[0][1]
        before = GAP_FILE if kind == 'H' else GAP_LONG if kind == 'E' else g
        prev_after = GAP_LONG if k == 1 else g
        first = before * 8 if k == 0 else prev_after * 8 + before * 8
        want += [first, 2 * GAP_SHORT * 8]
    got = [b[0] for p in pairs for b in p]
    if got != want:
        raise Bad('gaps of %s bits (%s expected)' % (got, want))
    if tail != GAP_FILE * 8 - 1:            # (the last bit has no rising edge after it)
        raise Bad('%d bits after the file (%d expected)' % (tail + 1, GAP_FILE * 8))
    image, entry = load_module(pairs)
    simage, sentry = read_srec(srec)
    if image != simage:
        diff = sorted(set(image.items()) ^ set(simage.items()))
        raise Bad('the memory image differs from %s at $%04X' % (srec, diff[0][0]))
    if entry != sentry:
        raise Bad('entry point $%04X, not $%04X' % (entry, sentry))
    lo, hi = min(image), max(image)
    print('%s.%s: %d data blocks, $%04X-$%04X, entry $%04X'
          % (name, ext, len(pairs) - 2, lo, hi, entry))


def srec_out(wav):
    pairs, _ = decode(wav, False)
    image, entry = load_module(pairs)
    addrs = sorted(image)
    k = 0
    while k < len(addrs):
        a = addrs[k]
        run = []
        while k < len(addrs) and addrs[k] == a + len(run) and len(run) < 16:
            run.append(image[addrs[k]])
            k += 1
        rec = bytes([len(run) + 3, a >> 8, a & 0xFF] + run)
        print('S1%s%02X' % (rec.hex().upper(), 0xFF - (sum(rec) & 0xFF)))
    rec = bytes([3, entry >> 8, entry & 0xFF])
    print('S9%s%02X' % (rec.hex().upper(), 0xFF - (sum(rec) & 0xFF)))


def main():
    try:
        if len(sys.argv) == 7 and sys.argv[1] == 'check':
            check(*sys.argv[2:])
        elif len(sys.argv) == 3 and sys.argv[1] == 'srec':
            srec_out(sys.argv[2])
        else:
            print(__doc__.split('\n\n')[1], file=sys.stderr)
            return 2
    except Bad as e:
        print('castool.py: %s' % e, file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
