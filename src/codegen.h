/* plmc01 code generator */
#ifndef CODEGEN_H
#define CODEGEN_H

#include "ast.h"

#include <stdio.h>

typedef struct CodegenOptions {
    int vectors;        /* emit the vector table (reset and interrupts) */
} CodegenOptions;

/* write the assembly for a checked program: an as01 object for ld01 */
void codegen(FILE *f, const Program *prog, const CodegenOptions *opt);

#endif
