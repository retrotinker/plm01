/* ld01 script for tests/mc10/fakerom.s: each part at the ROM's address,
   written as S-records (ld01 -A PROG=0x5000 gives the program's address) */
OUTPUT_FORMAT(srec)
ENTRY(FBASIC)
SECTIONS
{
    .code 0xE000 : { *(LOC0) }
    .cls 0xFBD4 : { *(LOC2) }
    .vectors 0xFFDC : { *(LOC1) }
    .cpu 0xFFF0 : { *(LOC15) }
}
