/* ld01 script for tests/hx20/fakerom.s: each part at the ROM's address,
   written as S-records (ld01 -A PROG=0x0C40 gives the program's address) */
OUTPUT_FORMAT(srec)
ENTRY(FBASIC)
SECTIONS
{
    .code 0xE000 : { *(LOC0) }
    .dspscr 0xFF4F : { *(LOC1) }
    .keyin 0xFF9A : { *(LOC2) }
    .vectors 0xFFEE : { *(LOC15) }
}
