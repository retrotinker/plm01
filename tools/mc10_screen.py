#!/usr/bin/env python3
"""Print the 32x16 text screen of an MC-10 or Alice from an XRoar snapshot.

usage: mc10_screen.py SNAPSHOT

The text screen is RAM at $4000-$41FF.  Rather than parsing XRoar's
snapshot format, the internal RAM is located by a byte pattern that
Micro Color BASIC writes at $4200 when it starts (the same in the MC-10's
and the Alice's ROM): the RAM interrupt vectors, an RTI and two zero
bytes for each of SCI, timer overflow, output compare, input capture,
IRQ, SWI and NMI, then JMP $EC2E (the USR vector).  The screen is the 512
bytes before it.  The pattern is there only while the vectors are BASIC's
own, which plm01's mc10 hooks restore when the program returns: so take
the snapshot after that.

Screen codes are decoded the way the ROM's CHROUT stores them: $40-$5F
letters, $60-$7F space, digits and punctuation, $00-$3F inverse (lower
case), $80-$FF semigraphics (#).  Trailing blanks are trimmed; trailing
empty lines are dropped.
"""
import sys

VECTORS = bytes([0x3B, 0, 0] * 7 + [0x7E, 0xEC, 0x2E])

snap = open(sys.argv[1], "rb").read()
pos = snap.rfind(VECTORS)
if pos < 0x200:
    sys.exit("BASIC's RAM vectors at $4200 not found in the snapshot "
             "(not put back?)")
screen = snap[pos - 0x200:pos]


def decode(v):
    if 0x40 <= v <= 0x5F:
        return chr(v)
    if 0x60 <= v <= 0x7F:
        return chr(v - 0x40)
    if 0x00 <= v <= 0x1F:
        return chr(v + 0x60)        # inverse video: lower case
    if 0x20 <= v <= 0x3F:
        return chr(v)
    return "#"                      # semigraphics


rows = ["".join(decode(screen[32 * r + c]) for c in range(32)).rstrip()
        for r in range(16)]
while rows and not rows[-1]:
    rows.pop()
print("\n".join(rows))
