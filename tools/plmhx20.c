/* plmhx20: turn a plm01 program for the Epson HX-20 into a cassette file,
   a WAV recording for the HX-20's external audio cassette interface,
   which BASIC's LOADM "CAS1:..." (or the monitor's R command) loads.

   The program is linked by ld01 with runtime/hx20/hx20.ld, which writes
   S-records covering everything it occupies.  The recording is what the
   HX-20's ROM writes when the monitor's W command saves memory
   (docs/DESIGN.md "The Epson HX-20 target" has the details and the
   sources: the Software Reference Manual's chapters 6, "Cassette
   input/output", and 9, "Load module"):

   - the file: a header block (80 bytes), data blocks of 256 bytes and an
     EOF block (80 bytes), each recorded twice, with gaps of '1' bits
     between them;
   - a block: 80 '0' bits, then bytes of 8 bits (bit 0 first) and a '1'
     stop bit each: 00 FF AA (the preamble), the block's 4-byte
     identification (H, D or E, the block number high byte first, the
     copy number 0 or 1), its data, the CRC-CCITT of the identification
     and data (polynomial $8408 bit by bit from bit 0, starting at 0;
     low byte first), AA 00 (the postamble);
   - a bit: a rising edge, high for half its period, low for the other
     half; '1' has a period of 626 cycles of the HX-20's 614.4 kHz E
     clock (1.02 ms), '0' 312 (0.51 ms);
   - the file's data: the binary load module, records of a length byte
     (up to 64 data bytes, as the monitor writes them), the address
     (high byte first), the data and a checksum making the record's sum
     0; a last record of length 0 holds the entry point.

   The WAV file is 8-bit mono PCM at 44100 Hz (the only form the hex20
   emulator reads; anything else plays it too). */
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef PLM01_VERSION
#define PLM01_VERSION "unknown"
#endif

#define E_CLOCK     614400UL    /* the HX-20's E clock: 2.4576 MHz / 4 */
#define HALF_ONE    313         /* half a '1' bit, in E cycles (the slave ROM's) */
#define HALF_ZERO   156         /* half a '0' bit */
#define RATE        44100UL     /* the WAV file's sample rate */
#define HIGH        0xE0        /* sample values */
#define LOW         0x20

#define GAP_FILE    625         /* gaps, in bytes of '1' bits: before and after the file */
#define GAP_LONG    125         /* where the tape may stop */
#define GAP_SHORT   15          /* where it doesn't */

#define RECORD_MAX  64          /* data bytes per load module record (the monitor's) */
#define BLOCK_DATA  256         /* data bytes per data block */
#define HEADER_DATA 80          /* in the header and EOF blocks */

#define RAM_LOW     0x0A40      /* the machine-language area BASIC's LOADM loads into */
#define STACK_TOP   0x0C40      /* above the hooks' stack, $0A40-$0C3F */
#define RAM_END     0x4000      /* the end of the 16K RAM */

static const char *progname = "plmhx20";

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
            "usage: plmhx20 [options] prog.s19\n"
            "  (the program linked by ld01 with its script hx20.ld)\n"
            "  -o FILE       the WAV file (default: NAME.wav, in lower case)\n"
            "  -n NAME[.EXT] the file's name and type on the tape (default: from\n"
            "                prog.s19, type BIN): up to 8 and 3 letters and digits\n"
            "  -l            long gaps between the data blocks, where the tape\n"
            "                may stop (by default the short gaps the monitor's W\n"
            "                command writes)\n"
            "  -q            don't print the program's addresses and MEMSET\n"
            "  -h, --help    print this summary\n"
            "  --version     print the version\n");
}

/* ---- S-records ---- */

static unsigned char mem[0x10000];
static unsigned char used[0x10000];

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
   error) into mem/used; returns the entry point */
static unsigned read_srec(const char *path, unsigned *lo, unsigned *hi)
{
    FILE *f = fopen(path, "r");
    if (!f)
        fatal("%s: %s", path, strerror(errno));
    char buf[600];
    int line = 0, have_entry = 0;
    unsigned entry = 0;
    *lo = 0x10000;
    *hi = 0;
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
        unsigned sum = (unsigned)count;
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
            unsigned a = (unsigned)(rec[0] << 8 | rec[1]);
            for (int i = 2; i < count - 1; i++, a++) {
                if (a > 0xFFFF)
                    fatal("%s:%d: past $FFFF", path, line);
                if (used[a])
                    fatal("%s:%d: $%04X written twice", path, line, a);
                used[a] = 1;
                mem[a] = rec[i];
                if (a < *lo) *lo = a;
                if (a + 1 > *hi) *hi = a + 1;
            }
            break;
        }
        case '9':
            if (count != 3)
                fatal("%s:%d: bad S9 record", path, line);
            entry = (unsigned)(rec[0] << 8 | rec[1]);
            have_entry = 1;
            break;
        default:
            fatal("%s:%d: S%c records aren't supported", path, line, buf[1]);
        }
    }
    fclose(f);
    if (*lo >= *hi)
        fatal("%s: no data", path);
    if (!have_entry)
        fatal("%s: no entry point (S9 record)", path);
    return entry;
}

/* ---- byte buffers ---- */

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

/* ---- the recording ---- */

static FILE *wav;
static uint64_t cycles;         /* E cycles recorded so far */
static uint64_t samples;        /* samples written so far */

/* the signal at level v until cycle `until` */
static void level(int v, uint64_t until)
{
    while (samples * E_CLOCK < until * RATE) {
        if (putc(v, wav) == EOF)
            fatal("write error");
        samples++;
    }
    cycles = until;
}

static void bit(int one)
{
    unsigned half = one ? HALF_ONE : HALF_ZERO;
    level(HIGH, cycles + half);
    level(LOW, cycles + half);
}

static void gap(int bytes)
{
    for (int i = 0; i < bytes * 8; i++)
        bit(1);
}

static unsigned crc;

/* a byte with its stop bit; the CRC covers the 8 data bits */
static void byte(unsigned v, int with_crc)
{
    for (int i = 0; i < 8; i++) {
        int b = (v >> i) & 1;
        if (with_crc) {
            unsigned c = (crc ^ (unsigned)b) & 1;
            crc >>= 1;
            if (c)
                crc ^= 0x8408;
        }
        bit(b);
    }
    bit(1);
}

/* a block: kind (H, D, E), its number, the copy (0, 1), the data */
static void block(int kind, unsigned number, int copy, const unsigned char *data, size_t n)
{
    for (int i = 0; i < 72; i++)
        bit(0);
    byte(0x00, 0);              /* 8 more '0' bits, and the '1' the sync follows */
    byte(0xFF, 0);
    byte(0xAA, 0);
    crc = 0;
    byte((unsigned)kind, 1);
    byte(number >> 8, 1);
    byte(number & 0xFF, 1);
    byte((unsigned)copy, 1);
    for (size_t i = 0; i < n; i++)
        byte(data[i], 1);
    unsigned c = crc;
    byte(c & 0xFF, 1);
    byte(c >> 8, 1);
    byte(0xAA, 0);
    byte(0x00, 0);
}

/* a block twice, with the gaps the ROM puts around each copy */
static void block2(int kind, unsigned number, const unsigned char *data, size_t n,
                   int before, int after)
{
    gap(before);
    block(kind, number, 0, data, n);
    gap(GAP_SHORT);
    gap(GAP_SHORT);
    block(kind, number, 1, data, n);
    gap(after);
}

static void put_le(unsigned char *p, uint32_t v, int n)
{
    for (int i = 0; i < n; i++)
        p[i] = (unsigned char)(v >> (8 * i));
}

/* ---- names ---- */

/* NAME[.EXT]: up to 8 and 3 letters and digits, in upper case */
static void make_name(const char *src, int from_file, char name[9], char ext[4])
{
    const char *p = src;
    if (from_file) {
        const char *s = strrchr(src, '/');
        if (s)
            p = s + 1;
    }
    size_t n = 0;
    for (; *p && *p != '.'; p++) {
        if (!isalnum((unsigned char)*p) || n == 8) {
            if (from_file)
                fatal("can't make a file name of \"%s\" (use -n)", src);
            fatal("bad file name \"%s\": up to 8 letters and digits, a dot, up to 3", src);
        }
        name[n++] = (char)toupper((unsigned char)*p);
    }
    name[n] = 0;
    if (n == 0) {
        if (from_file)
            fatal("can't make a file name of \"%s\" (use -n)", src);
        fatal("bad file name \"%s\": up to 8 letters and digits, a dot, up to 3", src);
    }
    if (from_file || !*p) {
        strcpy(ext, "BIN");
        return;
    }
    n = 0;
    for (p++; *p; p++) {
        if (!isalnum((unsigned char)*p) || n == 3)
            fatal("bad file name \"%s\": up to 8 letters and digits, a dot, up to 3", src);
        ext[n++] = (char)toupper((unsigned char)*p);
    }
    ext[n] = 0;
}

int main(int argc, char **argv)
{
    const char *out = NULL, *namearg = NULL, *file = NULL;
    int longgaps = 0, quiet = 0;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "-h") || !strcmp(a, "--help")) {
            usage(stdout);
            return 0;
        } else if (!strcmp(a, "--version")) {
            printf("plmhx20 (plm01) %s\n", PLM01_VERSION);
            return 0;
        } else if (!strcmp(a, "-l")) {
            longgaps = 1;
        } else if (!strcmp(a, "-q")) {
            quiet = 1;
        } else if (!strcmp(a, "-o") || !strcmp(a, "-n")) {
            if (i + 1 >= argc) {
                fprintf(stderr, "%s: %s needs an argument\n", progname, a);
                usage(stderr);
                return 1;
            }
            const char *v = argv[++i];
            if (!strcmp(a, "-o")) out = v;
            else namearg = v;
        } else if (a[0] == '-' && a[1]) {
            fprintf(stderr, "%s: unknown option %s\n", progname, a);
            usage(stderr);
            return 1;
        } else if (!file) {
            file = a;
        } else {
            usage(stderr);
            return 1;
        }
    }
    if (!file) {
        usage(stderr);
        return 1;
    }

    char name[9], ext[4];
    make_name(namearg ? namearg : file, !namearg, name, ext);
    char *outpath = NULL;
    if (!out) {
        outpath = malloc(strlen(name) + 5);
        if (!outpath)
            fatal("out of memory");
        size_t k = 0;
        for (; name[k]; k++)
            outpath[k] = (char)tolower((unsigned char)name[k]);
        strcpy(outpath + k, ".wav");
        out = outpath;
    }

    unsigned lo, hi;
    unsigned entry = read_srec(file, &lo, &hi);
    if (lo < STACK_TOP)
        fatal("%s: the program starts at $%04X, below $%04X: the HX-20 hooks' stack is "
              "$%04X-$%04X (link at $%04X or above)", file, lo, STACK_TOP, RAM_LOW,
              STACK_TOP - 1, STACK_TOP);
    if (hi > RAM_END)
        fatal("%s: the program ends at $%04X, past the HX-20's RAM ($%04X-$%04X)",
              file, hi - 1, RAM_LOW, RAM_END - 1);
    if (entry < lo || entry >= hi || !used[entry])
        fatal("%s: the entry point $%04X isn't in the program", file, entry);

    /* the file's data: the binary load module */
    Buf lm = {0};
    for (unsigned a = lo; a < hi;) {
        if (!used[a]) {
            a++;
            continue;
        }
        unsigned n = 0;
        while (n < RECORD_MAX && a + n < hi && used[a + n])
            n++;
        unsigned sum = n + (a >> 8) + (a & 0xFF);
        put(&lm, (int)n);
        put(&lm, (int)(a >> 8));
        put(&lm, (int)(a & 0xFF));
        for (unsigned i = 0; i < n; i++) {
            put(&lm, mem[a + i]);
            sum += mem[a + i];
        }
        put(&lm, (int)((0x100 - (sum & 0xFF)) & 0xFF));
        a += n;
    }
    put(&lm, 0);
    put(&lm, (int)(entry >> 8));
    put(&lm, (int)(entry & 0xFF));
    put(&lm, (int)((0x100 - (((entry >> 8) + (entry & 0xFF)) & 0xFF)) & 0xFF));
    size_t nblocks = (lm.len + BLOCK_DATA - 1) / BLOCK_DATA;
    while (lm.len < nblocks * BLOCK_DATA)
        put(&lm, 0);
    if (nblocks + 1 > 0xFFFF)
        fatal("the program is too big");

    /* the header block's data (Software Reference Manual 6.6; as the
       ROM's OPNWCS fills it) */
    unsigned char hdr[HEADER_DATA];
    memset(hdr, ' ', sizeof hdr);
    memcpy(hdr, "HDR1", 4);
    memcpy(hdr + 4, name, strlen(name));
    memcpy(hdr + 12, ext, strlen(ext));
    hdr[15] = 0x02;             /* a machine-language file, as LOADM wants */
    hdr[16] = 0x00;
    hdr[17] = 0x00;
    hdr[18] = '*';              /* (what the monitor's W writes here) */
    hdr[20] = '2';              /* record type: blocks written twice */
    hdr[21] = longgaps ? ' ' : 'S';
    memcpy(hdr + 24, "256", 3);
    time_t now = time(NULL);
    const char *sde = getenv("SOURCE_DATE_EPOCH");
    struct tm *tm;
    if (sde && *sde) {
        now = (time_t)strtoll(sde, NULL, 10);
        tm = gmtime(&now);
    } else {
        tm = localtime(&now);
    }
    if (tm) {
        char dt[64];
        snprintf(dt, sizeof dt, "%02u%02u%02u%02u%02u%02u",
                 (unsigned)(tm->tm_mon + 1) % 100, (unsigned)tm->tm_mday % 100,
                 (unsigned)tm->tm_year % 100, (unsigned)tm->tm_hour % 100,
                 (unsigned)tm->tm_min % 100, (unsigned)tm->tm_sec % 100);
        memcpy(hdr + 32, dt, 12);
    }
    memcpy(hdr + 52, "HX-20", 5);
    unsigned char eof[HEADER_DATA];
    memcpy(eof, hdr, sizeof eof);   /* the ROM writes it from the header's buffer */
    memcpy(eof, "EOF ", 4);

    wav = fopen(out, "wb");
    if (!wav)
        fatal("%s: %s", out, strerror(errno));
    unsigned char wh[44] = {0};
    fwrite(wh, 1, sizeof wh, wav);          /* (written again at the end) */
    level(LOW, E_CLOCK / 2);                /* half a second before */
    int data_gap = longgaps ? GAP_LONG : GAP_SHORT;
    block2('H', 0, hdr, sizeof hdr, GAP_FILE, GAP_LONG);
    for (size_t k = 0; k < nblocks; k++)
        block2('D', (unsigned)(k + 1), lm.p + k * BLOCK_DATA, BLOCK_DATA, data_gap, data_gap);
    block2('E', (unsigned)(nblocks + 1), eof, sizeof eof, GAP_LONG, GAP_FILE);
    level(LOW, cycles + E_CLOCK / 2);       /* and after */
    uint32_t total = (uint32_t)samples;
    memcpy(wh, "RIFF", 4);
    put_le(wh + 4, 36 + total, 4);
    memcpy(wh + 8, "WAVEfmt ", 8);
    put_le(wh + 16, 16, 4);                 /* the fmt chunk's size */
    put_le(wh + 20, 1, 2);                  /* PCM */
    put_le(wh + 22, 1, 2);                  /* mono */
    put_le(wh + 24, RATE, 4);
    put_le(wh + 28, RATE, 4);               /* bytes per second */
    put_le(wh + 32, 1, 2);                  /* bytes per sample */
    put_le(wh + 34, 8, 2);                  /* bits per sample */
    memcpy(wh + 36, "data", 4);
    put_le(wh + 40, total, 4);
    if (fseek(wav, 0, SEEK_SET) != 0 || fwrite(wh, 1, sizeof wh, wav) != sizeof wh ||
        fclose(wav) != 0)
        fatal("%s: write error", out);

    if (!quiet)
        printf("%s.%s: $%04X-$%04X, entry $%04X; MEMSET &H%04X or above\n",
               name, ext, lo, hi - 1, entry, hi);
    free(outpath);
    free(lm.p);
    return 0;
}
