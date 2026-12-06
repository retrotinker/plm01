/* plmob3: turn a plm01 program for the Psion Organiser II XP into an OB3
   file, a translated OPL procedure that the Comms Link can load, and
   optionally into an OPK datapak image holding that procedure.

   The program is linked twice by ld01 with runtime/psion/psion.ld, at
   0 and at $0101, as S-records; the bytes that differ between the two
   are the 16-bit addresses to relocate.  The OPL procedure's Q code is
   QCO_RUN_ASSEM ($89) and a position-independent stub of machine code,
   which relocates the program wherever OPL loaded the procedure, runs
   it and leaves its exit status in the Q code that follows: the
   procedure returns it (OPL's GET first with -w).  docs/DESIGN.md "The
   Psion Organiser II XP target" has the design and its sources.

   Q code (the procedure's object code, after its header):
       89          QCO_RUN_ASSEM
       stub        machine code, ending with a data word (the OS's S)
       [91 83]     with -w: RTF_GET, QCO_DROP_WORD (OPL's GET)
       22 hh ll    QI_INT_CON: the exit status (stored by the stub)
       86 79       QCO_INT_TO_NUM, QCO_RETURN
       table       the relocation table (its length is in the stub): a
                   byte per address, its distance from the previous one
                   (the first from the byte before the image); 0 = 255
                   further on, with nothing to relocate there
       image       the program, as linked at the lower address
   The procedure's variable space, which OPL puts right after the Q code
   and zeroes, holds -m bytes for MEMORY, then -s bytes of stack, then
   the 2-byte length of the (empty) global name table. */
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef PLM01_VERSION
#define PLM01_VERSION "unknown"
#endif

#define HIGH_OFFSET 0x0101      /* the second link's address, from the first's */

static const char *progname = "plmob3";

static _Noreturn void fatal(const char *fmt, ...)
{
    va_list ap;
    fprintf(stderr, "%s: ", progname);
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    exit(1);
}

static void usage(FILE *f)
{
    fprintf(f,
            "usage: plmob3 [options] low.s19 high.s19\n"
            "  (the program linked by ld01 with its script psion.ld at 0 and at $0101)\n"
            "  -o FILE       the OB3 file (default: NAME.OB3)\n"
            "  -n NAME       the procedure's name (default: from -o, or from low.s19)\n"
            "  -m BYTES      reserve BYTES after the program, for MEMORY (default 0)\n"
            "  -s BYTES      give the program a stack of its own of BYTES (default 256;\n"
            "                0: it runs on the operating system's, about 200 bytes)\n"
            "  -w            wait for a key (OPL's GET) when the program ends\n"
            "  --opk FILE    also write a datapak image (OPK) holding the procedure\n"
            "  -h, --help    print this summary\n"
            "  --version     print the version\n");
}

/* ---- S-records ---- */

typedef struct {
    unsigned base, len;         /* the lowest address and the image's size */
    unsigned entry;
    unsigned char *data;
} Image;

static int hexval(const char *s, const char *path, int line)
{
    int v = 0;
    for (int i = 0; i < 2; i++) {
        int c = s[i], d;
        if (c >= '0' && c <= '9') d = c - '0';
        else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
        else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
        else fatal("%s:%d: not an S-record", path, line);
        v = v * 16 + d;
    }
    return v;
}

/* read S1 and S9 records (S0 and S5 are ignored; anything else is an
   error) into one contiguous image */
static void read_srec(const char *path, Image *im)
{
    FILE *f = fopen(path, "r");
    if (!f)
        fatal("%s: %s", path, strerror(errno));
    static unsigned char mem[0x10000];
    static unsigned char used[0x10000];
    memset(used, 0, sizeof used);
    char buf[600];
    int line = 0, have_entry = 0;
    unsigned lo = 0x10000, hi = 0;
    while (fgets(buf, sizeof buf, f)) {
        line++;
        size_t n = strcspn(buf, "\r\n");
        buf[n] = 0;
        if (n == 0)
            continue;
        if (buf[0] != 'S' || n < 4 || (n & 1))
            fatal("%s:%d: not an S-record", path, line);
        int count = hexval(buf + 2, path, line);
        if ((size_t)(4 + 2 * count) != n)
            fatal("%s:%d: wrong length", path, line);
        unsigned char rec[256];
        unsigned sum = count;
        for (int i = 0; i < count; i++) {
            rec[i] = (unsigned char)hexval(buf + 4 + 2 * i, path, line);
            sum += rec[i];
        }
        if ((sum & 0xFF) != 0xFF)
            fatal("%s:%d: bad checksum", path, line);
        switch (buf[1]) {
        case '0': case '5':
            break;
        case '1': {
            if (count < 3)
                fatal("%s:%d: short record", path, line);
            unsigned a = rec[0] << 8 | rec[1];
            for (int i = 2; i < count - 1; i++, a++) {
                if (a > 0xFFFF)
                    fatal("%s:%d: past $FFFF", path, line);
                if (used[a])
                    fatal("%s:%d: $%04X written twice", path, line, a);
                used[a] = 1;
                mem[a] = rec[i];
                if (a < lo) lo = a;
                if (a + 1 > hi) hi = a + 1;
            }
            break;
        }
        case '9':
            if (count != 3)
                fatal("%s:%d: bad S9 record", path, line);
            im->entry = rec[0] << 8 | rec[1];
            have_entry = 1;
            break;
        default:
            fatal("%s:%d: S%c records aren't supported (link with psion.ld)",
                  path, line, buf[1]);
        }
    }
    fclose(f);
    if (lo >= hi)
        fatal("%s: no data", path);
    if (!have_entry)
        fatal("%s: no entry point (S9 record)", path);
    for (unsigned a = lo; a < hi; a++)
        if (!used[a])
            fatal("%s: the program isn't one block ($%04X is missing): link with psion.ld",
                  path, a);
    im->base = lo;
    im->len = hi - lo;
    im->data = malloc(im->len);
    if (!im->data)
        fatal("out of memory");
    memcpy(im->data, mem + lo, im->len);
}

/* ---- output buffer ---- */

typedef struct {
    unsigned char *p;
    size_t len, cap;
} Buf;

static void put(Buf *b, int c)
{
    if (b->len == b->cap) {
        b->cap = b->cap ? 2 * b->cap : 1024;
        b->p = realloc(b->p, b->cap);
        if (!b->p)
            fatal("out of memory");
    }
    b->p[b->len++] = (unsigned char)c;
}

static void put16(Buf *b, unsigned w)
{
    put(b, (w >> 8) & 0xFF);
    put(b, w & 0xFF);
}

static void putbuf(Buf *b, const unsigned char *p, size_t n)
{
    for (size_t i = 0; i < n; i++)
        put(b, p[i]);
}

static void set16(Buf *b, size_t at, unsigned w)
{
    b->p[at] = (w >> 8) & 0xFF;
    b->p[at + 1] = w & 0xFF;
}

/* ---- the stub ---- */

/* The stub's machine code, for the HD6303 (XGDX is its only instruction
   the MC6801 lacks).  S1 and S2 are the addresses its two BSR/PULX pairs
   find; everything else is reached from them.  It keeps its variables on
   the stack, not in the operating system's scratch words ($41-$4C),
   which the keyboard interrupt changes.  RTA_PC ($A9) is OPL's program
   counter, which points at the QCO_RUN_ASSEM (the ROM calls the code
   after it with JSR).  The manual says B on return is how far OPL moves
   it, and carry clear means no error (Technical Reference Manual
   17.7.32), but the XP's ROM (3.1, in MAME) adds 1 whatever B is; so
   the stub sets RTA_PC to the byte before the next Q code itself, and
   returns B = 1, which works either way.

           BSR   S1
   S1      PULX                    X = S1
           STS   SAVE-S1,X         the OS's stack pointer
           XGDX                    D = S1
           LDX   #COUNT            the relocation table's length
           PSHX                    6,X: N, the table bytes left
           ADDD  #IMG-S1           D = the image's address
           SUBD  #LOW              - the address it was linked at
           PSHB/PSHA               4,X: DELTA, added to each address
           ADDD  #LOW-1
           PSHB/PSHA               2,X: P, the last address relocated
           SUBD  #IMG-1-TBL
           PSHB/PSHA               0,X: T, the next table byte
   LOOP    TSX
           LDD   6,X
           BEQ   DONE
           SUBD  #1
           STD   6,X
           LDD   0,X
           ADDD  #1
           STD   0,X
           SUBD  #1
           XGDX
           LDAB  0,X               the distance to the next address
           TSX
           BEQ   SKIP              (0: 255 further on, nothing there)
           CLRA
           ADDD  2,X
           STD   2,X
           XGDX                    X = P
           LDD   0,X
           PSHX
           TSX
           ADDD  6,X               + DELTA
           PULX
           STD   0,X
           BRA   LOOP
   SKIP    LDD   2,X
           ADDD  #255
           STD   2,X
           BRA   LOOP
   DONE    LDD   4,X               DELTA
           ADDD  #ENTRY            the program's entry point, relocated
         [with -s: PSHB/PSHA / LDD 4,X / ADDD #LOW+SIZE+MEM+STK / XGDX /
          PULA/PULB / TXS: the stack below LOW+SIZE+MEM+STK, relocated]
           XGDX
           JSR   0,X               crtplm.o's RT_START; PLM_EXIT returns
           BSR   S2                with B = the exit status
   S2      PULX
           LDS   SAVE-S2,X         the OS's stack again
           STAB  LIT+2-S2,X        the exit status into the QI_INT_CON
           CLR   LIT+1-S2,X
           XGDX
           ADDD  #TAIL-1-S2
           STD   RTA_PC            OPL goes on at TAIL: RTA_PC + B
           LDAB  #1
           CLC
           RTS
   SAVE    FDB   0
*/
#define RTA_PC 0xA9

typedef struct {
    size_t s1, s2, save, tail, lit, tbl, img;   /* Q code offsets */
    size_t fix_count, fix_img, fix_tbl, fix_entry, fix_stk, fix_tail;
    size_t fix_save1, fix_save2, fix_lit_lo, fix_lit_hi;
    size_t fix_low1, fix_low2;
    size_t beq_done, beq_skip, bra_loop1, bra_loop2, loop, skip, done;
} Stub;

static void branch(Buf *b, size_t at, size_t to)
{
    long d = (long)to - (long)(at + 1);
    if (d < -128 || d > 127)
        fatal("internal error: a branch out of reach in the stub");
    b->p[at] = (unsigned char)(d & 0xFF);
}

static void emit_stub(Buf *q, Stub *st, int stack)
{
    put(q, 0x8D); put(q, 0x00);                 /* BSR S1 */
    st->s1 = q->len;
    put(q, 0x38);                               /* PULX */
    put(q, 0xAF); st->fix_save1 = q->len; put(q, 0);   /* STS SAVE-S1,X */
    put(q, 0x18);                               /* XGDX */
    put(q, 0xCE); st->fix_count = q->len; put16(q, 0); /* LDX #COUNT */
    put(q, 0x3C);                               /* PSHX */
    put(q, 0xC3); st->fix_img = q->len; put16(q, 0);   /* ADDD #IMG-S1 */
    put(q, 0x83); st->fix_low1 = q->len; put16(q, 0);  /* SUBD #LOW */
    put(q, 0x37); put(q, 0x36);                 /* PSHB PSHA */
    put(q, 0xC3); st->fix_low2 = q->len; put16(q, 0);  /* ADDD #LOW-1 */
    put(q, 0x37); put(q, 0x36);                 /* PSHB PSHA */
    put(q, 0x83); st->fix_tbl = q->len; put16(q, 0);   /* SUBD #IMG-1-TBL */
    put(q, 0x37); put(q, 0x36);                 /* PSHB PSHA */
    st->loop = q->len;
    put(q, 0x30);                               /* TSX */
    put(q, 0xEC); put(q, 6);                    /* LDD 6,X */
    put(q, 0x27); st->beq_done = q->len; put(q, 0);    /* BEQ DONE */
    put(q, 0x83); put16(q, 1);                  /* SUBD #1 */
    put(q, 0xED); put(q, 6);                    /* STD 6,X */
    put(q, 0xEC); put(q, 0);                    /* LDD 0,X */
    put(q, 0xC3); put16(q, 1);                  /* ADDD #1 */
    put(q, 0xED); put(q, 0);                    /* STD 0,X */
    put(q, 0x83); put16(q, 1);                  /* SUBD #1 */
    put(q, 0x18);                               /* XGDX */
    put(q, 0xE6); put(q, 0);                    /* LDAB 0,X */
    put(q, 0x30);                               /* TSX */
    put(q, 0x27); st->beq_skip = q->len; put(q, 0);    /* BEQ SKIP */
    put(q, 0x4F);                               /* CLRA */
    put(q, 0xE3); put(q, 2);                    /* ADDD 2,X */
    put(q, 0xED); put(q, 2);                    /* STD 2,X */
    put(q, 0x18);                               /* XGDX */
    put(q, 0xEC); put(q, 0);                    /* LDD 0,X */
    put(q, 0x3C);                               /* PSHX */
    put(q, 0x30);                               /* TSX */
    put(q, 0xE3); put(q, 6);                    /* ADDD 6,X */
    put(q, 0x38);                               /* PULX */
    put(q, 0xED); put(q, 0);                    /* STD 0,X */
    put(q, 0x20); st->bra_loop1 = q->len; put(q, 0);   /* BRA LOOP */
    st->skip = q->len;
    put(q, 0xEC); put(q, 2);                    /* LDD 2,X */
    put(q, 0xC3); put16(q, 255);                /* ADDD #255 */
    put(q, 0xED); put(q, 2);                    /* STD 2,X */
    put(q, 0x20); st->bra_loop2 = q->len; put(q, 0);   /* BRA LOOP */
    st->done = q->len;
    put(q, 0xEC); put(q, 4);                    /* LDD 4,X */
    put(q, 0xC3); st->fix_entry = q->len; put16(q, 0); /* ADDD #ENTRY */
    st->fix_stk = 0;
    if (stack) {
        put(q, 0x37); put(q, 0x36);             /* PSHB PSHA */
        put(q, 0xEC); put(q, 4);                /* LDD 4,X */
        put(q, 0xC3); st->fix_stk = q->len; put16(q, 0);   /* ADDD #stack top */
        put(q, 0x18);                           /* XGDX */
        put(q, 0x32); put(q, 0x33);             /* PULA PULB */
        put(q, 0x35);                           /* TXS */
    }
    put(q, 0x18);                               /* XGDX */
    put(q, 0xAD); put(q, 0x00);                 /* JSR 0,X */
    put(q, 0x8D); put(q, 0x00);                 /* BSR S2 */
    st->s2 = q->len;
    put(q, 0x38);                               /* PULX */
    put(q, 0xAE); st->fix_save2 = q->len; put(q, 0);   /* LDS SAVE-S2,X */
    put(q, 0xE7); st->fix_lit_lo = q->len; put(q, 0);  /* STAB LIT+2-S2,X */
    put(q, 0x6F); st->fix_lit_hi = q->len; put(q, 0);  /* CLR LIT+1-S2,X */
    put(q, 0x18);                               /* XGDX */
    put(q, 0xC3); st->fix_tail = q->len; put16(q, 0);  /* ADDD #TAIL-1-S2 */
    put(q, 0xDD); put(q, RTA_PC);               /* STD RTA_PC */
    put(q, 0xC6); put(q, 1);                    /* LDAB #1 */
    put(q, 0x0C);                               /* CLC */
    put(q, 0x39);                               /* RTS */
    st->save = q->len;
    put16(q, 0);                                /* SAVE */
    branch(q, st->beq_done, st->done);
    branch(q, st->beq_skip, st->skip);
    branch(q, st->bra_loop1, st->loop);
    branch(q, st->bra_loop2, st->loop);
}

static unsigned char offset8(size_t to, size_t from)
{
    if (to < from || to - from > 255)
        fatal("internal error: an offset out of reach in the stub");
    return (unsigned char)(to - from);
}

/* ---- names ---- */

/* the procedure's name: up to 8 letters and digits, starting with a
   letter, in upper case (OPL's rule for procedure and file names) */
static void make_name(const char *src, char *name, int from_file)
{
    const char *p = src;
    if (from_file) {
        const char *s = strrchr(src, '/');
        if (s)
            p = s + 1;
    }
    size_t n = 0;
    for (; *p && !(from_file && *p == '.'); p++) {
        if (!isalnum((unsigned char)*p) || n == 8) {
            if (from_file)
                fatal("can't make an OPL procedure name of \"%s\" (use -n)", src);
            fatal("bad procedure name \"%s\": up to 8 letters and digits, starting with a letter", src);
        }
        name[n++] = (char)toupper((unsigned char)*p);
    }
    name[n] = 0;
    if (n == 0 || !isalpha((unsigned char)name[0])) {
        if (from_file)
            fatal("can't make an OPL procedure name of \"%s\" (use -n)", src);
        fatal("bad procedure name \"%s\": up to 8 letters and digits, starting with a letter", src);
    }
}

static unsigned long number(const char *s, const char *what)
{
    char *end;
    errno = 0;
    unsigned long v = strtoul(s, &end, 0);
    if (errno || *end || !*s || v > 0xFFFF)
        fatal("bad %s \"%s\"", what, s);
    return v;
}

static void write_file(const char *path, const Buf *b)
{
    FILE *f = fopen(path, "wb");
    if (!f)
        fatal("%s: %s", path, strerror(errno));
    if (fwrite(b->p, 1, b->len, f) != b->len || fclose(f) != 0)
        fatal("%s: write error", path);
}

int main(int argc, char **argv)
{
    const char *out = NULL, *opk = NULL, *namearg = NULL;
    unsigned long mem = 0, stack = 256;
    int wait = 0;
    const char *files[2];
    int nfiles = 0;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "-h") || !strcmp(a, "--help")) {
            usage(stdout);
            return 0;
        } else if (!strcmp(a, "--version")) {
            printf("plmob3 (plm01) %s\n", PLM01_VERSION);
            return 0;
        } else if (!strcmp(a, "-w")) {
            wait = 1;
        } else if (!strcmp(a, "-o") || !strcmp(a, "-n") || !strcmp(a, "-m") ||
                   !strcmp(a, "-s") || !strcmp(a, "--opk")) {
            if (i + 1 >= argc) {
                fprintf(stderr, "%s: %s needs an argument\n", progname, a);
                usage(stderr);
                return 1;
            }
            const char *v = argv[++i];
            if (!strcmp(a, "-o")) out = v;
            else if (!strcmp(a, "-n")) namearg = v;
            else if (!strcmp(a, "-m")) mem = number(v, "size");
            else if (!strcmp(a, "-s")) stack = number(v, "size");
            else opk = v;
        } else if (a[0] == '-' && a[1]) {
            fprintf(stderr, "%s: unknown option %s\n", progname, a);
            usage(stderr);
            return 1;
        } else if (nfiles < 2) {
            files[nfiles++] = a;
        } else {
            usage(stderr);
            return 1;
        }
    }
    if (nfiles != 2) {
        usage(stderr);
        return 1;
    }

    char name[9];
    if (namearg)
        make_name(namearg, name, 0);
    else if (out)
        make_name(out, name, 1);
    else
        make_name(files[0], name, 1);
    char *outpath = NULL;
    if (!out) {
        outpath = malloc(strlen(name) + 5);
        if (!outpath)
            fatal("out of memory");
        sprintf(outpath, "%s.OB3", name);
        out = outpath;
    }

    Image lo, hi;
    read_srec(files[0], &lo);
    read_srec(files[1], &hi);
    if (hi.base != lo.base + HIGH_OFFSET || hi.len != lo.len ||
        hi.entry != lo.entry + HIGH_OFFSET)
        fatal("%s must be the program of %s linked $%04X higher (ld01 -T)",
              files[1], files[0], HIGH_OFFSET);
    if (lo.entry < lo.base || lo.entry >= lo.base + lo.len)
        fatal("%s: the entry point isn't in the program", files[0]);

    /* the relocation table: each differing pair of bytes must be an
       address HIGH_OFFSET higher in the second link */
    Buf rel = {0};
    long last = -1;             /* (so that the first distance is 1 or more) */
    for (unsigned i = 0; i < lo.len; i++) {
        if (lo.data[i] == hi.data[i])
            continue;
        unsigned wl = i + 1 < lo.len ? (lo.data[i] << 8 | lo.data[i + 1]) : 0;
        unsigned wh = i + 1 < lo.len ? (hi.data[i] << 8 | hi.data[i + 1]) : 0;
        if (i + 1 >= lo.len || ((wh - wl) & 0xFFFF) != HIGH_OFFSET)
            fatal("can't relocate the byte at $%04X (only 16-bit addresses can be)",
                  lo.base + i);
        long d = (long)i - last;
        while (d > 255) {
            put(&rel, 0);
            d -= 255;
        }
        put(&rel, (int)d);
        last = i;
        i++;
    }

    /* the Q code */
    Buf q = {0};
    Stub st;
    put(&q, 0x89);                              /* QCO_RUN_ASSEM */
    emit_stub(&q, &st, stack > 0);
    st.tail = q.len;
    if (wait) {
        put(&q, 0x91);                          /* RTF_GET */
        put(&q, 0x83);                          /* QCO_DROP_WORD */
    }
    st.lit = q.len;
    put(&q, 0x22); put16(&q, 0);                /* QI_INT_CON */
    put(&q, 0x86);                              /* QCO_INT_TO_NUM */
    put(&q, 0x79);                              /* QCO_RETURN */
    st.tbl = q.len;
    putbuf(&q, rel.p, rel.len);
    st.img = q.len;
    putbuf(&q, lo.data, lo.len);

    q.p[st.fix_save1] = offset8(st.save, st.s1);
    q.p[st.fix_save2] = offset8(st.save, st.s2);
    q.p[st.fix_lit_lo] = offset8(st.lit + 2, st.s2);
    q.p[st.fix_lit_hi] = offset8(st.lit + 1, st.s2);
    set16(&q, st.fix_img, (unsigned)(st.img - st.s1));
    set16(&q, st.fix_low1, lo.base);
    set16(&q, st.fix_low2, (lo.base - 1) & 0xFFFF);
    set16(&q, st.fix_tbl, (unsigned)(st.img - 1 - st.tbl));
    if (rel.len > 0xFFFF)
        fatal("the program is too big for an OPL procedure");
    set16(&q, st.fix_count, (unsigned)rel.len);
    set16(&q, st.fix_entry, lo.entry);
    set16(&q, st.fix_tail, (unsigned)(st.tail - 1 - st.s2));
    if (stack)
        set16(&q, st.fix_stk, (unsigned)((lo.base + lo.len + mem + stack) & 0xFFFF));

    unsigned long vars = mem + stack + 2;
    if (q.len > 0xFFFF - 13 || vars > 0xFFFF || q.len + vars > 0xFFFF)
        fatal("the program is too big for an OPL procedure");

    /* the procedure's object code: the header (Technical Reference
       Manual 17.21.1; jaapsch.net/psion/qcodes.htm, 3) and the Q code */
    Buf obj = {0};
    put16(&obj, (unsigned)vars);                /* variable space */
    put16(&obj, (unsigned)q.len);               /* Q code length */
    put(&obj, 0);                               /* no parameters */
    put16(&obj, 0);                             /* global name table */
    put16(&obj, 0);                             /* externals */
    put16(&obj, 0);                             /* string fix-ups */
    put16(&obj, 0);                             /* array fix-ups */
    putbuf(&obj, q.p, q.len);

    /* the procedure file's data block: the object code and the (empty)
       source, each after its length (jaapsch.net/psion/fileform.htm,
       3.2) */
    Buf blk = {0};
    put16(&blk, (unsigned)obj.len);
    putbuf(&blk, obj.p, obj.len);
    put16(&blk, 0);
    if (blk.len > 0xFFFF)
        fatal("the program is too big for an OPL procedure");

    /* OB3: "ORG", the data block's length, the file type $83 (a
       procedure), the data block (fileform.htm, 4.3) */
    Buf ob3 = {0};
    put(&ob3, 'O'); put(&ob3, 'R'); put(&ob3, 'G');
    put16(&ob3, (unsigned)blk.len);
    put(&ob3, 0x83);
    putbuf(&ob3, blk.p, blk.len);
    write_file(out, &ob3);

    if (opk) {
        /* a datapak: the 10-byte pack header, the MAIN file's header,
           the procedure as a block file (its name record and a long
           record holding the data block), and $FFFF where free space
           starts (fileform.htm 1.1, 2.4, 2.5; 4.5 for OPK) */
        Buf pk = {0};
        size_t need = 10 + 11 + 11 + 4 + blk.len + 2;
        int size8k = need <= 0x2000 ? 1 : need <= 0x4000 ? 2 : need <= 0x8000 ? 4 :
                     need <= 0x10000 ? 8 : 16;
        put(&pk, size8k <= 2 ? 0x7A : 0x7E);    /* datapak, paged above 16K */
        put(&pk, size8k);
        for (int i = 0; i < 6; i++)
            put(&pk, 0);                        /* when it was sized */
        unsigned sum = 0;
        for (int i = 0; i < 8; i += 2)
            sum += pk.p[i] << 8 | pk.p[i + 1];
        put16(&pk, sum & 0xFFFF);
        put(&pk, 9); put(&pk, 0x81);            /* the MAIN data file */
        putbuf(&pk, (const unsigned char *)"MAIN    ", 8);
        put(&pk, 0x90);
        put(&pk, 9); put(&pk, 0x83);            /* the procedure */
        char padded[9];
        snprintf(padded, sizeof padded, "%-8s", name);
        putbuf(&pk, (const unsigned char *)padded, 8);
        put(&pk, 0);
        put(&pk, 0x02); put(&pk, 0x80);         /* a long record */
        put16(&pk, (unsigned)blk.len);
        putbuf(&pk, blk.p, blk.len);
        put(&pk, 0xFF); put(&pk, 0xFF);
        Buf file = {0};
        put(&file, 'O'); put(&file, 'P'); put(&file, 'K');
        put(&file, (int)((pk.len >> 16) & 0xFF));
        put16(&file, (unsigned)(pk.len & 0xFFFF));
        putbuf(&file, pk.p, pk.len);
        write_file(opk, &file);
    }
    free(outpath);
    return 0;
}
