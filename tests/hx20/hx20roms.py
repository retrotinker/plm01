#!/usr/bin/env python3
"""Gather the Epson HX-20 ROM files hex20 wants, by their CRC-32s (those
of hex20's table, which MAME's ROM set ehx20.zip has under other names),
from a MAME zip or a directory, into DEST/v11 and DEST/v10 (whichever
version is complete; the slave CPU's ROM goes with both).

    hx20roms.py SOURCE DEST

Prints the directories made, one per line (v11 first); none if no
version is complete.  Nothing is copied into the repository: DEST is
under build/tests.
"""
import os
import sys
import zipfile
import zlib

# hex20's file names and the CRC-32 of each version (hex20's main.c)
WANT = {
    'v11': {'basic1.rom': 0x4de0b4b6, 'basic2.rom': 0x10d6ae76,
            'utility.rom': 0x26c203a1, 'monitor.rom': 0x101cb3e8},
    'v10': {'basic1.rom': 0x33fbb1ab, 'basic2.rom': 0x27d743ed,
            'utility.rom': 0xf5cc8868, 'monitor.rom': 0xed7482c6},
}
SLAVE = ('slave.rom', 0xb36f5b99)


def members(source):
    """the files of SOURCE (zip or directory) by CRC-32"""
    found = {}
    if os.path.isdir(source):
        for name in sorted(os.listdir(source)):
            path = os.path.join(source, name)
            if os.path.isfile(path) and os.path.getsize(path) <= 65536:
                data = open(path, 'rb').read()
                found.setdefault(zlib.crc32(data), data)
    else:
        with zipfile.ZipFile(source) as z:
            for info in z.infolist():
                if info.file_size <= 65536:
                    found.setdefault(info.CRC, z.read(info))
    return found


def main():
    if len(sys.argv) != 3:
        sys.stderr.write(__doc__)
        sys.exit(2)
    source, dest = sys.argv[1:]
    try:
        found = members(source)
    except (OSError, zipfile.BadZipFile) as e:
        sys.stderr.write('hx20roms.py: %s: %s\n' % (source, e))
        sys.exit(1)
    if SLAVE[1] not in found:
        return
    for version in ('v11', 'v10'):
        files = dict(WANT[version])
        files[SLAVE[0]] = SLAVE[1]
        if not all(crc in found for crc in files.values()):
            continue
        d = os.path.join(dest, version)
        os.makedirs(d, exist_ok=True)
        for name, crc in files.items():
            with open(os.path.join(d, name), 'wb') as f:
                f.write(found[crc])
        print(d)


if __name__ == '__main__':
    main()
