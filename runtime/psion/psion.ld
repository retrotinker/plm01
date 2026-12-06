/* ld01 script for plm01 programs for the Psion Organiser II XP: ld01's
   default layout (the code at -T's address, then the data, then .BSS)
   with .BSS loaded, as zeros, so that the program is one block that
   plmob3 can put in an OPL procedure and relocate (it needs .BSS's size,
   which an S-record file wouldn't have otherwise).  It writes S-records
   itself.  Link each program twice, at 0 and at $0101:

       ld01 -T0 -Spsion.ld -L... -o prog.lo -Cplm prog.o -lhooks -lplm
       ld01 -T0x0101 -Spsion.ld -L... -o prog.hi -Cplm prog.o -lhooks -lplm
       plmob3 -o PROG.OB3 prog.lo prog.hi

   Made from "ld01 -P -T0" (mc6801-tools 2.3.0): only the output format,
   .bss without NOLOAD and this comment differ. */

OUTPUT_FORMAT(srec)

SECTIONS
{
    .text 0x0000 :
    {
        __btext = .;
        PROVIDE(__segoff = 0);
        PROVIDE(__seg0DL = .);
        *(LOC0)
        PROVIDE(__seg0DH = .);
        PROVIDE(__seg1DL = .);
        *(LOC1)
        PROVIDE(__seg1DH = .);
        __etext = .;
    }

    .data __etext :
    {
        __bdata = .;
        ONEPAGE
        {
            PROVIDE(__seg2DL = .);
            *(LOC2)
            PROVIDE(__seg2DH = .);
        }
        PROVIDE(__seg3DL = .);
        *(LOC3)
        PROVIDE(__seg3DH = .);
        PROVIDE(__seg5DL = .);
        *(LOC5)
        PROVIDE(__seg5DH = .);
        PROVIDE(__seg6DL = .);
        *(LOC6)
        PROVIDE(__seg6DH = .);
        PROVIDE(__seg7DL = .);
        *(LOC7)
        PROVIDE(__seg7DH = .);
        PROVIDE(__seg8DL = .);
        *(LOC8)
        PROVIDE(__seg8DH = .);
        PROVIDE(__seg9DL = .);
        *(LOC9)
        PROVIDE(__seg9DH = .);
        PROVIDE(__segADL = .);
        *(LOC10)
        PROVIDE(__segADH = .);
        PROVIDE(__segBDL = .);
        *(LOC11)
        PROVIDE(__segBDH = .);
        PROVIDE(__segCDL = .);
        *(LOC12)
        PROVIDE(__segCDH = .);
        PROVIDE(__segDDL = .);
        *(LOC13)
        PROVIDE(__segDDH = .);
        PROVIDE(__segEDL = .);
        *(LOC14)
        PROVIDE(__segEDH = .);
        PROVIDE(__segFDL = .);
        *(LOC15)
        PROVIDE(__segFDH = .);
        __edata = .;
    }

    .bss :
    {
        PROVIDE(__seg4DL = .);
        *(LOC4)
        PROVIDE(__seg4DH = .);
        PROVIDE(__seg0CL = .);
        *(COMMON0)
        PROVIDE(__seg0CH = .);
        PROVIDE(__seg1CL = .);
        *(COMMON1)
        PROVIDE(__seg1CH = .);
        PROVIDE(__seg2CL = .);
        *(COMMON2)
        PROVIDE(__seg2CH = .);
        PROVIDE(__seg3CL = .);
        *(COMMON3)
        PROVIDE(__seg3CH = .);
        PROVIDE(__seg4CL = .);
        *(COMMON4)
        PROVIDE(__seg4CH = .);
        PROVIDE(__seg5CL = .);
        *(COMMON5)
        PROVIDE(__seg5CH = .);
        PROVIDE(__seg6CL = .);
        *(COMMON6)
        PROVIDE(__seg6CH = .);
        PROVIDE(__seg7CL = .);
        *(COMMON7)
        PROVIDE(__seg7CH = .);
        PROVIDE(__seg8CL = .);
        *(COMMON8)
        PROVIDE(__seg8CH = .);
        PROVIDE(__seg9CL = .);
        *(COMMON9)
        PROVIDE(__seg9CH = .);
        PROVIDE(__segACL = .);
        *(COMMON10)
        PROVIDE(__segACH = .);
        PROVIDE(__segBCL = .);
        *(COMMON11)
        PROVIDE(__segBCH = .);
        PROVIDE(__segCCL = .);
        *(COMMON12)
        PROVIDE(__segCCH = .);
        PROVIDE(__segDCL = .);
        *(COMMON13)
        PROVIDE(__segDCH = .);
        PROVIDE(__segECL = .);
        *(COMMON14)
        PROVIDE(__segECH = .);
        PROVIDE(__segFCL = .);
        *(COMMON15)
        PROVIDE(__segFCH = .);
        __end = .;
    }

    PROVIDE(__heap_top = __end + 0x0000);
}
