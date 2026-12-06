/* plmc01: PL/M-80 (tiny core) to MC6801 assembly compiler -- driver */
#include "ast.h"
#include "codegen.h"
#include "lexer.h"
#include "parser.h"
#include "sema.h"
#include "util.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void usage(FILE *f)
{
    fprintf(f,
            "usage: plmc01 [options] file.plm\n"
            "  -o FILE       output assembly file, for as01 (default: stdout)\n"
            "  -I DIR        look for $INCLUDE files in DIR too\n"
            "  --cpu CPU     the processor: 6801 or 6803 (the default), or 6301 or 6303\n"
            "                (the HD6301's instructions too)\n"
            "  --vectors     also emit the vector table, $FFF0-$FFFF (main module only)\n"
            "  --tokens      print the token stream and stop\n"
            "  --ast         print the syntax tree and stop\n"
            "  -h, --help    print this summary\n"
            "  --version     print the version\n");
}

static char *read_file(const char *path)
{
    char *text = read_text(path);

    if (!text)
        fatal("%s: %s", path, strerror(errno));
    return text;
}

int main(int argc, char **argv)
{
    const char *path = NULL, *out_path = NULL;
    int tokens = 0, ast = 0, vectors = 0, hd6301 = 0;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "-h") || !strcmp(a, "--help")) {
            usage(stdout);
            return 0;
        } else if (!strcmp(a, "--version")) {
            printf("%s (plm01) %s\n", "plmc01", PLM01_VERSION);
            return 0;
        } else if (!strcmp(a, "--tokens")) {
            tokens = 1;
        } else if (!strcmp(a, "--ast")) {
            ast = 1;
        } else if (!strcmp(a, "--vectors")) {
            vectors = 1;
        } else if (!strcmp(a, "--cpu") && i + 1 < argc) {
            const char *c = argv[++i];
            if (!strcmp(c, "6801") || !strcmp(c, "6803")) {
                hd6301 = 0;
            } else if (!strcmp(c, "6301") || !strcmp(c, "6303")) {
                hd6301 = 1;
            } else {
                fprintf(stderr, "plmc01: unknown processor '%s' for --cpu "
                        "(6801, 6803, 6301 or 6303)\n", c);
                return 2;
            }
        } else if (!strcmp(a, "-I") && i + 1 < argc) {
            lex_add_include_dir(argv[++i]);
        } else if (!strcmp(a, "-o") && i + 1 < argc) {
            out_path = argv[++i];
        } else if (a[0] != '-' && !path) {
            path = a;
        } else {
            usage(stderr);
            return 2;
        }
    }
    if (!path) {
        usage(stderr);
        return 2;
    }

    src_name = path;
    char *text = read_file(path);
    if (tokens) {
        lex_dump(text);
        return 0;
    }
    Program *prog = parse_program(text);
    if (ast) {
        ast_dump(prog);
        return 0;
    }
    sema_program(prog);

    CodegenOptions opt = { vectors, hd6301 };
    FILE *f = stdout;
    if (out_path && !(f = fopen(out_path, "w")))
        fatal("%s: %s", out_path, strerror(errno));
    output_path = out_path;
    codegen(f, prog, &opt);
    if (ferror(f) || (f != stdout && fclose(f) != 0)) {
        fatal("error writing %s", out_path ? out_path : "output");
    }
    return 0;
}
