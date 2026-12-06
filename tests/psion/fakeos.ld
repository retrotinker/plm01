/* ld01 script for tests/psion/fakeos.s: the code at $8000, where the
   XP's ROM starts, and the vectors at $FFEA, written as S-records (ld01
   -A PROC=0x... gives the procedure's address) */
OUTPUT_FORMAT(srec)
ENTRY(FOS)
SECTIONS
{
    .code 0x8000 : { *(LOC0) }
    .vectors 0xFFEA : { *(LOC15) }
}
