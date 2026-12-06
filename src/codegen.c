/* plmc01 code generator: annotated AST -> MC6801 assembly for as01 and ld01.
 *
 * Expression results: BYTE in B (A undefined), ADDRESS in D.
 * Binary operators evaluate the right operand first and push it (PSHB, or
 * PSHB PSHA: a word is big-endian on the stack), unless it is a constant
 * or a variable of the operation's width, in which case it is used
 * directly as the instruction operand; then the left operand, and the two
 * are combined through TSX (the 6801 has no n,S addressing): the operand
 * pushed last is at 0,X.  `depth` counts the bytes pushed at each point.
 * X is a scratch register: nothing is kept in it across the evaluation of
 * an expression.  Procedures use static parameter/local slots; REENTRANT
 * ones a frame on the stack, reached the same way: TSX, then the
 * variable's offset in the frame plus `depth`.
 * With --cpu 6303 (hd6301), the HD6301's instructions are used too: XGDX
 * where D and X trade values, and AIM/OIM/EIM/TIM on a byte in memory.
 * See docs/DESIGN.md and docs/plmc01.md, "Generated code".
 */
#include "codegen.h"
#include "lexer.h"
#include "sema.h"

#include <stdarg.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

static FILE *out;
static int hd6301;          /* --cpu 6301/6303: XGDX, AIM, OIM, EIM, TIM too */
static int label_no;
static int last_comment_line, last_comment_file;

/* Bytes the code of the current statement has pushed so far (operands,
   arguments, saved values), as the code runs at the point being emitted.
   Every statement starts and ends at 0.  A byte pushed k bytes before the
   last one is at k,X after TSX, and so is a REENTRANT procedure's variable
   at offset k - depth in its frame (see frame_x). */
static int depth;

static int new_label(void)
{
    return ++label_no;
}

/* emit one instruction: "\tMNEMONIC\toperand" */
static void emit(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void emit(const char *fmt, ...)
{
    va_list ap;
    fputc('\t', out);
    va_start(ap, fmt);
    vfprintf(out, fmt, ap);
    va_end(ap);
    fputc('\n', out);
}

static void emit_label(int n)
{
    fprintf(out, "L%d\n", n);
}

/* source line as a comment, once per line */
static void emit_source(Loc loc)
{
    const char *text = src_line(loc);

    if (!text || (loc.line == last_comment_line && loc.file == last_comment_file))
        return;
    last_comment_line = loc.line;
    last_comment_file = loc.file;
    while (*text == ' ' || *text == '\t')
        text++;
    if (loc.file)                       /* a line of an INCLUDE file */
        fprintf(out, "; %s:%d: %s\n", loc_file(loc), loc.line, text);
    else
        fprintf(out, "; %d: %s\n", loc.line, text);
}

/* a REENTRANT procedure's parameter or local (or an alias of one): in its
   frame on the stack (a BASED variable has no storage of its own) */
static int in_frame(const Symbol *v)
{
    return v && v->storage == ST_FRAME && !v->base;
}

/* operand naming a variable, or the byte `offset` bytes into it (direct or
   extended addressing: as01 chooses direct for an address in page zero) */
static const char *var_ref(const char *name, unsigned offset)
{
    static char bufs[4][80];
    static int k;
    char *b = bufs[k++ & 3];

    if (offset)
        snprintf(b, sizeof bufs[0], "%s+%u", name, offset & 0xffff);
    else
        snprintf(b, sizeof bufs[0], "%s", name);
    return b;
}

static const Symbol *at_root(const Symbol *v, long *off);

/* a frame variable's offset from S + 1 between statements (sema's
   layout_frame; an alias's from the variable it is AT) */
static unsigned frame_offset(const Symbol *v)
{
    long off;
    const Symbol *root = at_root(v, &off);
    return (unsigned)((long)root->frame_off + off);
}

/* Where X points after frame_x() or gen_elem_x(): xop(k) is the operand
   for the byte k bytes after the one asked for, `name+d,X` (name being a
   frame variable's EQU, its offset in the frame) or `d,X`. */
static const char *xop_name;
static unsigned xop_disp;

static const char *xop(unsigned k)
{
    static char bufs[2][80];
    static int i;
    char *b = bufs[i++ & 1];
    unsigned d = xop_disp + k;

    if (!xop_name)
        snprintf(b, sizeof bufs[0], "%u,X", d);
    else if (d)
        snprintf(b, sizeof bufs[0], "%s+%u,X", xop_name, d);
    else
        snprintf(b, sizeof bufs[0], "%s,X", xop_name);
    return b;
}

/* what frame_x() and var_op() must keep while they compute an address */
enum { KEEP_D = 1, KEEP_CC = 2 };

static void push(int w);
static void pull(int w);
static void d_to_x(void);
static void x_to_d(void);
static void d_to_x_lose(void);
static void x_to_d_lose(void);

/* Point X for byte `off` of frame variable v, for instructions that reach
   `span` bytes further (xop(0) to xop(span)).  TSX gives X = S + 1, and
   the byte is at its frame offset plus `depth` from there; an indexed
   offset is 0 to 255, so past that X = S + 1 + offset is computed in D
   (saved around it with KEEP_D, and CC with it with KEEP_CC).  TSX
   changes no register but X, and no flag. */
static void frame_x(const Symbol *v, unsigned off, unsigned span, int keep)
{
    if ((unsigned long)frame_offset(v) + off + depth + span <= 255) {
        emit("TSX");
        xop_name = v->asm_name;
        xop_disp = off + depth;
        return;
    }
    if (hd6301 && !(keep & KEEP_CC)) {
        /* XGDX twice: D comes back as it was */
        emit("TSX");
        emit("XGDX");
        emit("ADDD\t#%s", var_ref(v->asm_name, off + depth));
        emit("XGDX");
        xop_name = NULL;
        xop_disp = 0;
        return;
    }
    if (keep & (KEEP_D | KEEP_CC))
        push(16);
    if (keep & KEEP_CC) {
        emit("TPA");
        emit("PSHA");
        depth++;
    }
    emit("TSX");
    x_to_d_lose();
    emit("ADDD\t#%s", var_ref(v->asm_name, off + depth));
    d_to_x_lose();
    if (keep & KEEP_CC) {
        emit("PULA");
        emit("TAP");
        depth--;
    }
    if (keep & (KEEP_D | KEEP_CC))
        pull(16);                       /* pulls leave X alone */
    xop_name = NULL;
    xop_disp = 0;
}

/* "mn operand" for byte `off` of variable v, static or in a frame; for a
   frame variable, `keep` says what must survive (see frame_x) */
static void var_op(const char *mn, const Symbol *v, unsigned off, int keep)
{
    if (in_frame(v)) {
        frame_x(v, off, 0, keep);
        emit("%s\t%s", mn, xop(0));
    } else {
        emit("%s\t%s", mn, var_ref(v->asm_name, off));
    }
}

/* the names this module uses but other modules define (the runtime, the
   hooks, EXTERNAL procedures and labels): IMPORTed at the end, under the
   location counter that defines them (ld01 warns otherwise): code in
   .TEXT, RT_CDST in .BSS */
static Vec imports, bss_imports;

static void add_name(Vec *v, const char *name)
{
    for (int i = 0; i < v->len; i++)
        if (!strcmp(v->items[i], name))
            return;
    vec_push(v, (void *)name);
}

static void need(const char *name)
{
    add_name(&imports, name);
}

/* a symbol's label, noting it if another module defines it */
static const char *ext(const Symbol *s)
{
    if ((s->kind == SYM_PROC && s->proc && s->proc->external)
        || (s->kind == SYM_LABEL && s->label_attr == LBL_EXTERNAL))
        need(s->asm_name);
    return s->asm_name;
}

/* call or jump to a label: as01 makes LBSR/LBRA a BSR/BRA when the target
   is in reach, and a JSR/JMP otherwise (and for an import) */
static void emit_call(const char *label)
{
    emit("LBSR\t%s", label);
}

static void emit_jump(const char *label)
{
    emit("LBRA\t%s", label);
}

/* the same for a routine of the runtime or the hooks */
static void call_rt(const char *label)
{
    need(label);
    emit_call(label);
}

static int width(Type t)
{
    return t == TY_BYTE ? 8 : 16;
}

/* --------------------------------------------------------------- stack */

/* push B, or D (low byte first, so the word is big-endian in memory) */
static void push(int w)
{
    emit("PSHB");
    if (w == 16)
        emit("PSHA");
    depth += w / 8;
}

static void pull(int w)
{
    if (w == 16)
        emit("PULA");
    emit("PULB");
    depth -= w / 8;
}

/* drop n pushed bytes; leaves A, B and CC alone (PULX and INS change no
   flags), but not X */
static void drop_bytes(int n)
{
    depth -= n;
    for (; n >= 2; n -= 2)
        emit("PULX");
    if (n)
        emit("INS");
}

/* X = D, through the stack (the 6801 has no TFR); D is kept */
static void d_to_x(void)
{
    emit("PSHB");
    emit("PSHA");
    emit("PULX");
}

/* D = X, through the stack */
static void x_to_d(void)
{
    emit("PSHX");
    emit("PULA");
    emit("PULB");
}

/* X = D where D isn't needed afterwards: XGDX on the HD6301 */
static void d_to_x_lose(void)
{
    if (hd6301)
        emit("XGDX");
    else
        d_to_x();
}

/* D = X where X isn't needed afterwards */
static void x_to_d_lose(void)
{
    if (hd6301)
        emit("XGDX");
    else
        x_to_d();
}

/* the HD6301's stack_down/stack_up for n over this: TSX, XGDX, ADDD or
   SUBD #n, XGDX, TXS (7 bytes, 9 cycles, D kept), no longer than the
   PSHX/PULX run and faster from 4 bytes on */
#define HD6301_STACK_LOOP 12

/* S -= n: a REENTRANT procedure's locals (whose contents are undefined),
   a byte at a time for a small frame, otherwise S + 1 - n computed in D
   (TXS makes S = X - 1).  Everything stays on the stack, so an interrupt
   can come at any point.  `depth` isn't changed (the frame is below the
   statements' pushes). */
static void stack_down(unsigned n)
{
    if (hd6301 && n > HD6301_STACK_LOOP) {
        emit("TSX");
        emit("XGDX");
        emit("SUBD\t#%u", n);
        emit("XGDX");
        emit("TXS");                    /* S = X - 1 */
        return;
    }
    if (n <= 16) {
        for (; n >= 2; n -= 2)
            emit("PSHX");
        if (n)
            emit("DES");
        return;
    }
    emit("TSX");
    x_to_d();
    emit("SUBD\t#%u", n);
    d_to_x();
    emit("TXS");
}

/* S += n, keeping D (a result), not X or CC; `depth` isn't changed.  For
   more than a few bytes, D is saved, X = S + n - 1 computed, D stored at
   0,X (the top two bytes of what is dropped), S = X - 1, and D pulled
   from there.  n >= 2 then. */
static void stack_up(unsigned n)
{
    if (hd6301 && n > HD6301_STACK_LOOP) {
        emit("TSX");                    /* X = S0 + 1 */
        emit("XGDX");                   /* X = the result */
        emit("ADDD\t#%u", n);
        emit("XGDX");                   /* D = the result again */
        emit("TXS");                    /* S = S0 + n */
        return;
    }
    if (n <= 16) {
        for (; n >= 2; n -= 2)
            emit("PULX");
        if (n)
            emit("INS");
        return;
    }
    emit("PSHB");
    emit("PSHA");
    emit("TSX");                        /* X = S0 - 1 (S0: S before PSHB) */
    x_to_d();
    emit("ADDD\t#%u", n);
    d_to_x();                           /* X = S0 + n - 1 */
    emit("PULA");
    emit("PULB");
    emit("STD\t0,X");
    emit("TXS");                        /* S = S0 + n - 2 */
    emit("PULA");
    emit("PULB");                       /* S = S0 + n */
}

/* ------------------------------------------------------------- operands */

/* the right-hand operand of an accumulator instruction */
typedef enum { OPND_STACK, OPND_MEM, OPND_IMM } OpndKind;

typedef struct Opnd {
    OpndKind kind;
    const Symbol *sym;  /* OPND_MEM: variable (static or in a frame) */
    unsigned value;     /* OPND_MEM: byte offset into it; OPND_IMM: value */
} Opnd;

enum { WHOLE, HIGH, LOW };

/* operand text; part selects the high or low byte of a 16-bit operand.
   A stacked operand is on top of the stack, and a frame variable in its
   frame, reached through X after opnd_begin(). */
static const char *opnd_text(const Opnd *o, int w, int part)
{
    static char buf[80];

    switch (o->kind) {
    case OPND_STACK:
        return w == 16 && part == LOW ? "1,X" : "0,X";
    case OPND_MEM:
        if (in_frame(o->sym))
            return xop(w == 16 && part == LOW);
        return var_ref(o->sym->asm_name, o->value + (w == 16 && part == LOW));
    default:
        if (w == 16 && part == WHOLE)
            snprintf(buf, sizeof buf, "#$%04X", o->value & 0xffff);
        else
            snprintf(buf, sizeof buf, "#$%02X",
                     (part == HIGH ? o->value >> 8 : o->value) & 0xff);
        return buf;
    }
}

/* before the instructions that use w-bit operand o: X = S + 1 points at
   a stacked one, or X at a frame variable (D, the other operand, kept) */
static void opnd_begin(const Opnd *o, int w)
{
    if (o->kind == OPND_STACK)
        emit("TSX");
    else if (o->kind == OPND_MEM && in_frame(o->sym))
        frame_x(o->sym, o->value, w == 16, KEEP_D);
}

/* after them: drop a stacked w-bit operand (CC, A and B are kept) */
static void opnd_end(const Opnd *o, int w)
{
    if (o->kind == OPND_STACK)
        drop_bytes(w / 8);
}

static int is_var(const Expr *e)
{
    return e->kind == E_NAME && e->sym->kind == SYM_VAR;
}

static unsigned type_size(Type t)
{
    return t == TY_BYTE ? 1 : 2;
}

/* bytes in one element of a variable: a structure's size, or 1 or 2 */
static unsigned elem_size(const Expr *e)
{
    return e->sym->st ? e->sym->st->size : type_size(e->sym->type);
}

/* a reference to (part of) a variable: E_NAME, E_INDEX or E_MEMBER */
static int is_ref(const Expr *e)
{
    return is_var(e) || e->kind == E_INDEX || e->kind == E_MEMBER;
}

/* byte offset of a reference from the start of its variable, if every
   subscript in it is constant */
static int const_offset(const Expr *e, unsigned *offset)
{
    unsigned long off = 0;

    if (!is_ref(e))
        return 0;
    if (e->kind == E_INDEX) {
        if (e->lhs->kind != E_NUM)
            return 0;
        off = (unsigned long)e->lhs->value * elem_size(e);
    } else if (e->kind == E_MEMBER) {
        if ((e->lhs && e->lhs->kind != E_NUM) || (e->rhs && e->rhs->kind != E_NUM))
            return 0;
        off = e->member->offset;
        if (e->lhs)
            off += (unsigned long)e->lhs->value * e->sym->st->size;
        if (e->rhs)
            off += (unsigned long)e->rhs->value * type_size(e->member->type);
    }
    *offset = (unsigned)(off & 0xffff);
    return 1;
}

/* a (non-BASED) variable, element or member at a constant offset: a fixed
   location, described by the variable and a byte offset */
static int fixed_location(const Expr *e, unsigned *offset)
{
    return !e->sym->base && const_offset(e, offset);
}

/* the same for a BASED variable: reached as `n,X` once based_x() has
   loaded X */
static int based_location(const Expr *e, unsigned *offset)
{
    return e->sym->base && const_offset(e, offset);
}

/* Load X for the byte `off` bytes into BASED variable sym, and return the
   n for `n,X`.  An indexed offset is 0 to 255 on the 6801, so a larger one
   is added to the base in D, which is saved around that if keep_d. */
static unsigned based_x(const Symbol *sym, unsigned off, int keep_d)
{
    if (off <= 255) {
        var_op("LDX", sym->base, 0, keep_d ? KEEP_D : 0);
        return off;
    }
    if (hd6301) {                       /* XGDX twice keeps D */
        var_op("LDX", sym->base, 0, keep_d ? KEEP_D : 0);
        emit("XGDX");
        emit("ADDD\t#%u", off & 0xffff);
        emit("XGDX");
        return 0;
    }
    if (keep_d)
        push(16);
    var_op("LDD", sym->base, 0, 0);
    emit("ADDD\t#%u", off & 0xffff);
    d_to_x();
    if (keep_d)
        pull(16);
    return 0;
}

/* can e be used directly as a w-bit instruction operand? */
static int simple_operand(const Expr *e, int w, Opnd *o)
{
    if (e->kind == E_NUM) {
        o->kind = OPND_IMM;
        o->value = e->value;
        return 1;
    }
    if (is_ref(e) && fixed_location(e, &o->value) && width(e->type) == w) {
        o->kind = OPND_MEM;
        o->sym = e->sym;
        return 1;
    }
    return 0;
}

static int contains_call(const Expr *e)
{
    switch (e->kind) {
    case E_NUM:
        return 0;
    case E_NAME:
        return e->sym->kind == SYM_PROC;
    case E_CALL:
        return 1;
    case E_UNARY:
        return contains_call(e->lhs);
    case E_BINARY:
        return contains_call(e->lhs) || contains_call(e->rhs);
    case E_INDEX:
        return contains_call(e->lhs);
    case E_ADDR:
        return e->lhs && e->lhs->sym->kind == SYM_VAR && contains_call(e->lhs);
    case E_MEMBER:
    case E_BUILTIN:
        return (e->lhs && contains_call(e->lhs)) || (e->rhs && contains_call(e->rhs));
    }
    return 1;
}

/* ---------------------------------------------------------- expressions */

static void gen_expr(const Expr *e);

/* evaluate e and widen it to w bits */
static void gen_as(const Expr *e, int w)
{
    if (w == 16 && e->kind == E_NUM) {      /* a BYTE constant, as a word */
        emit("LDD\t#$%04X", e->value);
        return;
    }
    gen_expr(e);
    if (w == 16 && e->type == TY_BYTE)
        emit("CLRA");
}

/* evaluate lhs into the accumulator and describe rhs as an operand,
   both at width w; the caller brackets its use of the operand with
   opnd_begin() and opnd_end() */
static void gen_operands(const Expr *lhs, const Expr *rhs, int w, Opnd *o)
{
    if (simple_operand(rhs, w, o)) {
        gen_as(lhs, w);
        return;
    }
    gen_as(rhs, w);
    push(w);
    gen_as(lhs, w);
    o->kind = OPND_STACK;
}

static const char *branch_for(Op op)
{
    switch (op) {
    case OP_EQ: return "BEQ";
    case OP_NE: return "BNE";
    case OP_LT: return "BLO";
    case OP_GT: return "BHI";
    case OP_LE: return "BLS";
    default: return "BHS";     /* OP_GE */
    }
}

static Op inverse(Op op)
{
    switch (op) {
    case OP_EQ: return OP_NE;
    case OP_NE: return OP_EQ;
    case OP_LT: return OP_GE;
    case OP_GT: return OP_LE;
    case OP_LE: return OP_GT;
    default: return OP_LT;      /* OP_GE */
    }
}

/* compare lhs with rhs, setting CC for an unsigned branch: CMPB, or for
   16 bits SUBD (the 6801 has no CMPD; D is lost) */
static void gen_compare(const Expr *e)
{
    int w = e->lhs->type == TY_BYTE && e->rhs->type == TY_BYTE ? 8 : 16;
    Opnd o;

    gen_operands(e->lhs, e->rhs, w, &o);
    opnd_begin(&o, w);
    emit("%s\t%s", w == 8 ? "CMPB" : "SUBD", opnd_text(&o, w, WHOLE));
    opnd_end(&o, w);
}

/* D = D * n, for an element size n */
static void scale_d(unsigned n)
{
    if (n && !(n & (n - 1))) {              /* a power of two: shift */
        for (; n > 1; n >>= 1)
            emit("ASLD");
        return;
    }
    emit("LDX\t#%u", n);                    /* X * D, and the product is */
    call_rt("RT_MUL16");                    /* the same either way round */
}

/* D = subscript sub (any type) times n */
static void gen_scaled(const Expr *sub, unsigned n)
{
    if (sub->type == TY_BYTE && n <= 255 && (n & (n - 1))) {
        gen_expr(sub);                      /* 8 x 8 bits: MUL */
        emit("LDAA\t#%u", n);
        emit("MUL");
        return;
    }
    gen_as(sub, 16);
    scale_d(n);
}

/* element or member with a computed subscript: leave its byte offset from
   the start of the variable in D, but for a constant part, returned */
static unsigned gen_elem_offset(const Expr *e)
{
    if (e->kind == E_INDEX) {
        gen_scaled(e->lhs, elem_size(e));
        return 0;
    } else {                                /* E_MEMBER */
        const Member *m = e->member;
        unsigned long c = m->offset;
        int have = 0;
        if (e->lhs) {
            if (e->lhs->kind == E_NUM) {
                c += (unsigned long)e->lhs->value * e->sym->st->size;
            } else {
                gen_scaled(e->lhs, e->sym->st->size);
                have = 1;
            }
        }
        if (e->rhs) {
            if (e->rhs->kind == E_NUM) {
                c += (unsigned long)e->rhs->value * type_size(m->type);
            } else {
                if (have)
                    push(16);
                gen_scaled(e->rhs, type_size(m->type));
                if (have) {
                    emit("TSX");
                    emit("ADDD\t0,X");
                    drop_bytes(2);
                }
                have = 1;
            }
        }
        c &= 0xffff;
        if (!have) {
            emit("LDD\t#%lu", c);
            return 0;
        }
        return (unsigned)c;
    }
}

/* D = the address of an element or member with a computed subscript */
static void gen_elem_addr(const Expr *e)
{
    unsigned c = gen_elem_offset(e);

    if (e->sym->base) {
        if (c)
            emit("ADDD\t#%u", c);
        var_op("ADDD", e->sym->base, 0, KEEP_D);
    } else if (in_frame(e->sym)) {
        /* + S + 1 + the variable's frame offset + depth */
        push(16);
        emit("TSX");
        x_to_d_lose();
        if (hd6301)
            emit("TSX");                /* XGDX lost it */
        emit("ADDD\t0,X");
        emit("ADDD\t#%s", var_ref(e->sym->asm_name, c + depth));
        emit("PULX");
        depth -= 2;
    } else {
        emit("ADDD\t#%s", var_ref(e->sym->asm_name, c));
    }
}

/* X for an element or member with a computed subscript, reached as
   xop(0).  A BYTE subscript of an array of 1 to 4-byte elements is added
   to the start with ABX (for an array in a frame, to S + 1, the rest being
   xop's offset); otherwise the address is computed in D.  D is lost. */
static void gen_elem_x(const Expr *e)
{
    unsigned n = elem_size(e);

    if (e->kind == E_INDEX && e->lhs->type == TY_BYTE && n <= 4
        && !(in_frame(e->sym) && frame_offset(e->sym) + depth > 255)) {
        gen_expr(e->lhs);
        if (e->sym->base) {
            var_op("LDX", e->sym->base, 0, KEEP_D);
            xop_name = NULL;
            xop_disp = 0;
        } else if (in_frame(e->sym)) {
            emit("TSX");
            xop_name = e->sym->asm_name;
            xop_disp = depth;
        } else {
            emit("LDX\t#%s", e->sym->asm_name);
            xop_name = NULL;
            xop_disp = 0;
        }
        while (n--)
            emit("ABX");
        return;
    }
    gen_elem_addr(e);
    d_to_x_lose();
    xop_name = NULL;
    xop_disp = 0;
}

/* constant lists of .(...) operands, emitted with the code */
typedef struct Pool {
    int label;
    const Expr *e;
} Pool;

static Pool *pools;
static int npools;

/* label of the data for a .(constant list), emitted with the code */
static int pool_label(const Expr *e)
{
    pools = xrealloc(pools, (npools + 1) * sizeof *pools);
    pools[npools].label = new_label();
    pools[npools].e = e;
    return pools[npools++].label;
}

/* D = the address given by a dot operator */
static void gen_addr(const Expr *e)
{
    const Expr *v = e->lhs;
    unsigned off;

    if (!v) {                                   /* .(constant list) */
        int l = pool_label(e);
        emit("LDD\t#L%d", l);
        return;
    }
    if (v->sym->kind == SYM_PROC) {             /* entry point */
        emit("LDD\t#%s", ext(v->sym));
        return;
    }
    if (fixed_location(v, &off) && in_frame(v->sym)) {
        emit("TSX");                            /* S + 1 + frame offset */
        x_to_d_lose();
        emit("ADDD\t#%s", var_ref(v->sym->asm_name, off + depth));
        return;
    }
    if (fixed_location(v, &off)) {
        emit("LDD\t#%s", var_ref(v->sym->asm_name, off));
        return;
    }
    if (based_location(v, &off)) {              /* the base's value */
        var_op("LDD", v->sym->base, 0, 0);
        if (off)
            emit("ADDD\t#%u", off);
        return;
    }
    gen_elem_addr(v);                           /* computed subscript */
}

static void gen_call(const Expr *e);

/* The "flags" of PL/M-80 chapter 12, made well defined: after each + -
   PLUS MINUS SCL SCR and DEC, and only as far as the program needs them,
   RT_CC keeps the carry in bit 0 (ROL puts C there without touching any
   register; LSR gets it back) or, for a BYTE operation when DEC needs the
   half carry too, the whole CC (TPA: A is free in BYTE code; H is bit 5,
   C bit 0); and RT_RES keeps the result (a BYTE twice, so its sign is
   bit 7 of either). */
static void save_flags(int w)
{
    if (sema_carry || sema_half) {
        if (w == 8 && sema_half) {
            emit("TPA");
            emit("STAA\t%s\t\t; keep C and H", var_ref("RT_CC", 0));
        } else {
            emit("ROL\t%s\t\t; keep the carry", var_ref("RT_CC", 0));
        }
    }
    if (sema_result) {
        if (w == 8) {
            emit("STAB\t%s\t\t; keep the result", var_ref("RT_RES", 0));
            emit("STAB\t%s", var_ref("RT_RES", 1));
        } else {
            emit("STD\t%s\t\t; keep the result", var_ref("RT_RES", 0));
        }
    }
}

/* C = the kept carry */
static void load_carry(void)
{
    emit("LSR\t%s\t\t; C = the last carry", var_ref("RT_CC", 0));
}

/* X = lhs and D = rhs, both 16-bit, for RT_DIV16 */
static void gen_x_d(const Expr *lhs, const Expr *rhs)
{
    Opnd o;

    if (simple_operand(rhs, 16, &o)) {
        gen_as(lhs, 16);
        if (o.kind == OPND_MEM && in_frame(o.sym)) {
            push(16);                   /* X is needed for the frame */
            opnd_begin(&o, 16);
            emit("LDD\t%s", opnd_text(&o, 16, WHOLE));
            emit("PULX");
            depth -= 2;
            return;
        }
        d_to_x_lose();
        emit("LDD\t%s", opnd_text(&o, 16, WHOLE));
        return;
    }
    gen_as(rhs, 16);
    push(16);
    gen_as(lhs, 16);
    d_to_x_lose();
    pull(16);
}

static void gen_binary(const Expr *e)
{
    int w = width(e->type);
    Opnd o;

    if (op_is_relational(e->op)) {
        int t = new_label(), end = new_label();
        gen_compare(e);
        emit("%s\tL%d", branch_for(e->op), t);
        emit("CLRB");
        emit("BRA\tL%d", end);
        emit_label(t);
        emit("LDAB\t#$FF");
        emit_label(end);
        return;
    }

    switch (e->op) {
    case OP_MUL:
        if (e->lhs->type == TY_BYTE && e->rhs->type == TY_BYTE) {
            if (simple_operand(e->rhs, 8, &o)) {
                gen_expr(e->lhs);
                opnd_begin(&o, 8);
                emit("TBA");
                emit("LDAB\t%s", opnd_text(&o, 8, WHOLE));
            } else {
                gen_expr(e->rhs);
                push(8);
                gen_expr(e->lhs);
                emit("TBA");
                pull(8);
            }
            emit("MUL");
            return;
        }
        /* RT_MUL16 multiplies X by D: the right operand goes in X */
        if (simple_operand(e->rhs, 16, &o)) {
            gen_as(e->lhs, 16);
            opnd_begin(&o, 16);
            emit("LDX\t%s", opnd_text(&o, 16, WHOLE));
        } else {
            gen_as(e->rhs, 16);
            push(16);
            gen_as(e->lhs, 16);
            emit("PULX");
            depth -= 2;
        }
        call_rt("RT_MUL16");
        return;
    case OP_DIV:
    case OP_MOD:
        gen_x_d(e->lhs, e->rhs);
        call_rt("RT_DIV16");
        if (e->op == OP_MOD)
            x_to_d_lose();
        return;
    default:
        break;
    }

    gen_operands(e->lhs, e->rhs, w, &o);
    opnd_begin(&o, w);
    switch (e->op) {
    case OP_ADD:
    case OP_SUB: {
        const char *mn = e->op == OP_ADD ? "ADD" : "SUB";
        emit("%s%s\t%s", mn, w == 8 ? "B" : "D", opnd_text(&o, w, WHOLE));
        opnd_end(&o, w);
        save_flags(w);
        break;
    }
    case OP_PLUS:
    case OP_MINUS: {
        const char *mn = e->op == OP_PLUS ? "ADC" : "SBC";
        load_carry();
        emit("%sB\t%s", mn, opnd_text(&o, w, w == 16 ? LOW : WHOLE));
        if (w == 16)
            emit("%sA\t%s", mn, opnd_text(&o, 16, HIGH));
        opnd_end(&o, w);
        save_flags(w);
        break;
    }
    default: {
        const char *mn = e->op == OP_AND ? "AND" : e->op == OP_OR ? "ORA" : "EOR";
        if (w == 16)
            emit("%sA\t%s", mn, opnd_text(&o, w, HIGH));
        emit("%sB\t%s", mn, opnd_text(&o, w, w == 16 ? LOW : WHOLE));
        opnd_end(&o, w);
        break;
    }
    }
}

/* one bit of SHL, SHR (8 or 16 bits), ROL or ROR (8 bits) on B or D */
static void shift_step(Builtin b, int w)
{
    switch (b) {
    case BI_SHL:
        emit(w == 16 ? "ASLD" : "ASLB");
        break;
    case BI_SHR:
        emit(w == 16 ? "LSRD" : "LSRB");
        break;
    default:                            /* the bit that leaves comes back in */
        emit("TBA");
        emit(b == BI_ROL ? "ASLA" : "LSRA");
        emit(b == BI_ROL ? "ROLB" : "RORB");
        break;
    }
}

/* one bit of SCL or SCR on B or D, through C */
static void carry_step(Builtin b, int w)
{
    if (b == BI_SCL) {
        emit("ROLB");
        if (w == 16)
            emit("ROLA");
    } else {
        if (w == 16)
            emit("RORA");
        emit("RORB");
    }
}

/* SCL, SCR (manual 12.3): rotations through the carry, 9 or 17 bits.
   The kept carry goes in and the last bit out is kept.  A computed count
   is counted down on the stack with INC and DEC, which leave C alone (the
   6801's TST clears it): INC first, so that the loop's DEC and BEQ end it
   after count passes. */
static void gen_carry_rotate(const Expr *e)
{
    int w = width(e->type);

    if (e->rhs->kind == E_NUM) {
        unsigned n = (e->rhs->value & 0xff) % (unsigned)(w + 1);
        gen_expr(e->lhs);
        load_carry();
        while (n--)
            carry_step(e->builtin, w);
        save_flags(w);
        return;
    }
    int top = new_label(), end = new_label();
    gen_as(e->rhs, 8);
    push(8);
    gen_expr(e->lhs);
    emit("TSX");
    load_carry();
    emit("INC\t0,X");
    emit_label(top);
    emit("DEC\t0,X");
    emit("BEQ\tL%d", end);
    carry_step(e->builtin, w);
    emit("BRA\tL%d", top);
    emit_label(end);
    drop_bytes(1);                      /* INS leaves C alone */
    save_flags(w);
}

/* HIGH, LOW, DOUBLE, SHL, SHR, ROL, ROR (PL/M-80 manual 11.1.3, 11.1.4).
   A count of 0 (undefined in PL/M-80) leaves the pattern unchanged. */
static void gen_builtin(const Expr *e)
{
    Builtin b = e->builtin;
    int shift = b == BI_SHL || b == BI_SHR;
    int w = shift ? width(e->type) : 8;

    switch (b) {
    case BI_LOW:                        /* the low byte is in B already */
        gen_expr(e->lhs);
        return;
    case BI_HIGH:
        gen_expr(e->lhs);
        emit(e->lhs->type == TY_BYTE ? "CLRB" : "TAB");
        return;
    case BI_DOUBLE:
        gen_as(e->lhs, 16);
        return;
    case BI_STACKPTR:                   /* D = S: TSX gives S + 1 */
        emit("TSX");
        emit("DEX");
        x_to_d_lose();
        return;
    case BI_CARRY:                      /* 0FFH if bit 0 is set */
        emit("LDAB\t%s", var_ref("RT_CC", 0));
        emit("ANDB\t#1");
        emit("NEGB");
        return;
    case BI_ZERO:                       /* SUBD #1 borrows only for 0; */
        emit("LDD\t%s", var_ref("RT_RES", 0));
        emit("SUBD\t#1");
        emit("LDAB\t#0");               /* LDAB leaves C alone, and */
        emit("SBCB\t#0");               /* 0 - C is 0FFH or 0 */
        return;
    case BI_SIGN:                       /* the top bit, everywhere */
        emit("LDAB\t%s", var_ref("RT_RES", 0));
        emit("ASLB");
        emit("LDAB\t#0");
        emit("SBCB\t#0");
        return;
    case BI_PARITY:
        emit("LDAB\t%s", var_ref("RT_RES", 1));
        call_rt("RT_PARITY");
        return;
    case BI_DEC:
        /* DAA with the kept carry and half carry; I stays as it is */
        gen_as(e->lhs, 8);
        emit("LDAA\t%s", var_ref("RT_CC", 0));
        emit("ANDA\t#$21");
        emit("PSHA");
        depth++;
        emit("TPA");
        emit("ANDA\t#$DE");
        emit("TSX");
        emit("ORAA\t0,X");
        drop_bytes(1);
        emit("TAP");
        emit("TBA");
        emit("DAA");
        emit("TAB");                    /* leaves C and H alone */
        save_flags(8);
        return;
    case BI_TIME:
        gen_as(e->lhs, 8);
        call_rt("RT_TIME");
        return;
    case BI_MOVE:
        /* RT_COPY: D bytes from X to the address in RT_CDST */
        gen_as(e->args.items[0], 16);   /* count */
        push(16);
        gen_as(e->args.items[1], 16);   /* source */
        push(16);
        gen_as(e->args.items[2], 16);   /* destination */
        add_name(&bss_imports, "RT_CDST");
        emit("STD\tRT_CDST");
        emit("PULX");
        depth -= 2;
        pull(16);
        call_rt("RT_COPY");
        return;
    case BI_SCL:
    case BI_SCR:
        gen_carry_rotate(e);
        return;
    default:
        break;
    }

    if (e->rhs->kind == E_NUM) {        /* a constant count: straight-line code */
        unsigned n = e->rhs->value & 0xff;
        gen_expr(e->lhs);
        if (shift && n >= (unsigned)w) {
            emit(w == 8 ? "CLRB" : "LDD\t#0");
            return;
        }
        if (shift && w == 16 && n >= 8) {   /* a whole byte at once */
            emit(b == BI_SHL ? "TBA" : "TAB");
            emit(b == BI_SHL ? "CLRB" : "CLRA");
            n -= 8;
        }
        if (!shift) {
            n %= 8;
            if (n > 4) {                    /* the shorter way round */
                b = b == BI_ROL ? BI_ROR : BI_ROL;
                n = 8 - n;
            }
        }
        while (n--)
            shift_step(b, w);
        return;
    }

    /* a computed count, on the stack, counted down */
    int top = new_label(), end = new_label();
    gen_as(e->rhs, 8);
    push(8);
    gen_expr(e->lhs);
    emit("TSX");
    emit("TST\t0,X");
    emit("BEQ\tL%d", end);
    emit_label(top);
    shift_step(b, w);
    emit("DEC\t0,X");
    emit("BNE\tL%d", top);
    emit_label(end);
    drop_bytes(1);
}

static void gen_expr(const Expr *e)
{
    switch (e->kind) {
    case E_NUM:
        if (e->type == TY_BYTE)
            emit("LDAB\t#$%02X", e->value);
        else
            emit("LDD\t#$%04X", e->value);
        break;
    case E_NAME:
        if (e->sym->kind == SYM_PROC) {
            gen_call(e);
            break;
        }
        if (e->sym->base) {
            var_op("LDX", e->sym->base, 0, 0);
            emit("%s\t0,X", e->type == TY_BYTE ? "LDAB" : "LDD");
            break;
        }
        var_op(e->type == TY_BYTE ? "LDAB" : "LDD", e->sym, 0, 0);
        break;
    case E_CALL:
        gen_call(e);
        break;
    case E_UNARY:
        gen_expr(e->lhs);
        if (e->op == OP_NEG) {
            if (e->type == TY_BYTE) {
                emit("NEGB");
            } else {                    /* NEGB sets C unless B was 0 */
                emit("NEGA");
                emit("NEGB");
                emit("SBCA\t#0");
            }
        } else {
            if (e->type != TY_BYTE)
                emit("COMA");
            emit("COMB");
        }
        break;
    case E_BINARY:
        gen_binary(e);
        break;
    case E_INDEX:
    case E_MEMBER: {
        unsigned off;
        const char *ld = e->type == TY_BYTE ? "LDAB" : "LDD";
        if (fixed_location(e, &off)) {
            var_op(ld, e->sym, off, 0);
        } else if (based_location(e, &off)) {
            emit("%s\t%u,X", ld, based_x(e->sym, off, 0));
        } else {
            gen_elem_x(e);
            emit("%s\t%s", ld, xop(0));
        }
        break;
    }
    case E_ADDR:
        gen_addr(e);
        break;
    case E_BUILTIN:
        gen_builtin(e);
        break;
    }
}

/* call of a procedure (E_NAME or E_CALL); result, if any, in B or D */
static void gen_call(const Expr *e)
{
    const Proc *p = e->sym->proc;
    int n = e->args.len;

    if (p->external) {
        /* hook ABI: every argument pushed as a word, the last one also in
           D; the caller drops them (PULX leaves the result in D alone) */
        for (int i = 0; i < n; i++) {
            gen_as(e->args.items[i], 16);
            push(16);
        }
        emit_call(ext(p->sym));
        drop_bytes(2 * n);
        return;
    }

    if (p->reentrant) {
        /* the arguments on the stack in their declared widths, the first
           deepest (see sema's layout_frame); dropped after the call */
        for (int i = 0; i < n; i++) {
            const Symbol *param = ((VarDecl *)p->params.items[i])->sym;
            gen_as(e->args.items[i], width(param->type));
            push(width(param->type));
        }
        emit_call(p->sym->asm_name);
        stack_up(p->arg_size);              /* keeps the result in D */
        depth -= (int)p->arg_size;
        return;
    }

    int nested = 0;
    for (int i = 0; i < n; i++)
        nested |= contains_call(e->args.items[i]);
    if (!nested) {
        /* no argument can disturb the parameter slots: store directly */
        for (int i = 0; i < n; i++) {
            const Symbol *param = ((VarDecl *)p->params.items[i])->sym;
            gen_as(e->args.items[i], width(param->type));
            emit("%s\t%s", param->type == TY_BYTE ? "STAB" : "STD",
                 var_ref(param->asm_name, 0));
        }
    } else {
        /* evaluate everything first: an argument may call this procedure */
        for (int i = 0; i < n; i++) {
            const Symbol *param = ((VarDecl *)p->params.items[i])->sym;
            gen_as(e->args.items[i], width(param->type));
            push(width(param->type));
        }
        for (int i = n - 1; i >= 0; i--) {
            const Symbol *param = ((VarDecl *)p->params.items[i])->sym;
            pull(width(param->type));
            emit("%s\t%s", param->type == TY_BYTE ? "STAB" : "STD",
                 var_ref(param->asm_name, 0));
        }
    }
    emit_call(p->sym->asm_name);
}

/* ------------------------------------- the HD6301's AIM, OIM, EIM, TIM */

/* the numeric address of a variable AT a number (through any aliases) */
static int abs_address(const Symbol *v, unsigned *addr)
{
    unsigned long off = 0;

    while (v->at) {
        const InitVal *iv = &v->at->val;
        unsigned o = 0;
        if (!iv->addr) {
            *addr = (unsigned)((iv->value + v->at_off + off) & 0xffff);
            return 1;
        }
        const Expr *t = iv->addr->lhs;
        const_offset(t, &o);
        off += o + iv->value + v->at_off;
        v = t->sym;
    }
    return 0;
}

/* are a and b the same reference, subscripts and all? */
static int same_expr(const Expr *a, const Expr *b)
{
    if (!a || !b)
        return a == b;
    if (a->kind != b->kind || a->type != b->type)
        return 0;
    switch (a->kind) {
    case E_NUM:
        return a->value == b->value;
    case E_NAME:
        return a->sym == b->sym && a->sym->kind == SYM_VAR;
    case E_INDEX:
        return a->sym == b->sym && same_expr(a->lhs, b->lhs);
    case E_MEMBER:
        return a->sym == b->sym && a->member == b->member
            && same_expr(a->lhs, b->lhs) && same_expr(a->rhs, b->rhs);
    case E_UNARY:
        return a->op == b->op && same_expr(a->lhs, b->lhs);
    case E_BINARY:
        return a->op == b->op && same_expr(a->lhs, b->lhs) && same_expr(a->rhs, b->rhs);
    default:
        return 0;
    }
}

/* How AIM, OIM, EIM and TIM (direct or n,X only) reach byte `k` (0 or 1)
   of reference r: in page zero (a variable AT a number up to $FF), through
   X loaded with an extended variable's address, or through X as the
   6801 code reaches it (a frame, a base, a computed subscript). */
enum { REACH_NONE, REACH_DIRECT, REACH_EXT, REACH_X };

static int bit_reach(const Expr *r, unsigned k)
{
    unsigned off, addr;

    if (!is_ref(r) || r->sym->kind != SYM_VAR || r->sym->predef || contains_call(r))
        return REACH_NONE;
    if (fixed_location(r, &off)) {
        if (in_frame(r->sym))
            return REACH_X;
        if (r->sym->absolute && abs_address(r->sym, &addr) && addr + off + k <= 255)
            return REACH_DIRECT;
        return REACH_EXT;
    }
    if (based_location(r, &off))
        return off + k <= 255 ? REACH_X : REACH_NONE;
    if (in_frame(r->sym) && frame_offset(r->sym) <= 255 && frame_offset(r->sym) + k > 255)
        return REACH_NONE;                  /* gen_elem_x's TSX/ABX, k past 255 */
    return REACH_X;
}

static int bit_direct;          /* bit_at() gives a direct address */
static const Expr *bit_ref;
static unsigned bit_off;

/* code that makes byte `k` of r reachable as bit_at(k) */
static void bit_setup(const Expr *r, int reach, unsigned k)
{
    unsigned off;

    bit_direct = reach == REACH_DIRECT;
    bit_ref = r;
    if (fixed_location(r, &off)) {
        bit_off = off;
        if (in_frame(r->sym)) {
            frame_x(r->sym, off, k, 0);
        } else if (!bit_direct) {
            emit("LDX\t#%s", var_ref(r->sym->asm_name, off));
            xop_name = NULL;
            xop_disp = 0;
        }
    } else if (based_location(r, &off)) {
        xop_disp = based_x(r->sym, off, 0);
        xop_name = NULL;
    } else {
        gen_elem_x(r);
    }
}

static const char *bit_at(unsigned k)
{
    return bit_direct ? var_ref(bit_ref->sym->asm_name, bit_off + k) : xop(k);
}

/* the constant and the other operand of a binary operator, if one is a
   constant */
static int const_operand(const Expr *e, const Expr **c, const Expr **v)
{
    if (e->rhs->kind == E_NUM) {
        *c = e->rhs;
        *v = e->lhs;
    } else if (e->lhs->kind == E_NUM) {
        *c = e->lhs;
        *v = e->rhs;
    } else {
        return 0;
    }
    return 1;
}

/* V = V AND/OR/XOR constant (either way round) with AIM/OIM/EIM on V's
   bytes that change, where V can be reached: it needs neither B nor D,
   and the flags of PL/M (only + - PLUS MINUS SCL SCR DEC set them) are
   left alone, as by the 6801 code.  An ADDRESS in an extended variable
   whose bytes both change is left to LDD/ANDA/ANDB/STD, a bit faster. */
static int gen_bit_assign(const Stmt *s)
{
    const Expr *t, *e = s->expr, *c, *v;

    if (s->targets.len != 1)
        return 0;
    t = s->targets.items[0];
    if (e->kind != E_BINARY || (e->op != OP_AND && e->op != OP_OR && e->op != OP_XOR)
        || e->type != t->type || !const_operand(e, &c, &v) || !same_expr(v, t))
        return 0;

    unsigned identity = e->op == OP_AND ? 0xff : 0, m[2];
    int change[2], n = 0, last = 0;
    if (t->type == TY_BYTE) {
        m[0] = c->value & 0xff;
        change[0] = 1;
        change[1] = 0;
    } else {
        m[0] = (c->value >> 8) & 0xff;
        m[1] = c->value & 0xff;
        change[0] = m[0] != identity;
        change[1] = m[1] != identity;
    }
    for (int k = 0; k < 2; k++)
        if (change[k]) {
            n++;
            last = k;
        }
    if (!n)
        return 0;
    int reach = bit_reach(t, (unsigned)last);
    if (reach == REACH_NONE || (reach == REACH_EXT && n == 2))
        return 0;
    const char *mn = e->op == OP_AND ? "AIM" : e->op == OP_OR ? "OIM" : "EIM";
    bit_setup(t, reach, (unsigned)last);
    for (int k = 0; k < 2; k++)
        if (change[k])
            emit("%s\t#$%02X,%s", mn, m[k], bit_at((unsigned)k));
    return 1;
}

/* IF/WHILE (V AND constant) = 0, <> 0 (either way round), or V AND
   constant alone (its bit 0), with TIM on the byte the constant's bits
   are in: branch to false_label unless the condition holds.  V AND
   constant alone in an extended variable is left to LDAB/ANDB/LSRB,
   which is as short. */
static int gen_bit_test(const Expr *e, int false_label)
{
    const Expr *a = e, *c, *v;
    int when_zero = 0, bare = 1;

    if (e->kind == E_BINARY && (e->op == OP_EQ || e->op == OP_NE)) {
        if (e->rhs->kind == E_NUM && e->rhs->value == 0)
            a = e->lhs;
        else if (e->lhs->kind == E_NUM && e->lhs->value == 0)
            a = e->rhs;
        else
            return 0;
        when_zero = e->op == OP_EQ;
        bare = 0;
    }
    if (a->kind != E_BINARY || a->op != OP_AND || !const_operand(a, &c, &v)
        || v->type != a->type)
        return 0;
    unsigned mask = c->value & (a->type == TY_BYTE ? 0xff : 0xffff), k = 0;
    if (bare)
        mask &= 1;                      /* IF tests bit 0 */
    if (a->type == TY_ADDRESS) {
        if ((mask >> 8) && (mask & 0xff))
            return 0;                   /* bits in both bytes */
        if (mask >> 8)
            mask >>= 8;
        else
            k = 1;
    }
    int reach = bit_reach(v, k);
    if (reach == REACH_NONE || (bare && reach == REACH_EXT))
        return 0;
    bit_setup(v, reach, k);
    emit("TIM\t#$%02X,%s", mask, bit_at(k));
    emit("%s\tL%d", when_zero ? "LBNE" : "LBEQ", false_label);
    return 1;
}

/* ------------------------------------------------------------ statements */

/* branch to label `false_label` unless e is true (bit 0 set) */
static void gen_cond_false(const Expr *e, int false_label)
{
    if (hd6301 && gen_bit_test(e, false_label))
        return;
    if (e->kind == E_BINARY && op_is_relational(e->op)) {
        gen_compare(e);
        emit("L%s\tL%d", branch_for(inverse(e->op)), false_label);
        return;
    }
    gen_expr(e);
    emit("LSRB");
    emit("LBCC\tL%d", false_label);
}

static void gen_block(const Block *b);
static void gen_stmt(const Stmt *s);

/* the 6801's interrupts, by vector: INTERRUPT n is at $FFF0 + 2n */
static const char *const int_name[INTERRUPTS] = {
    "SCI", "timer overflow", "output compare", "input capture", "IRQ", "SWI", "NMI"
};

static int has_interrupts(void)
{
    for (int n = 0; n < INTERRUPTS; n++)
        if (sema_interrupt[n])
            return 1;
    return 0;
}

/* return from a procedure; B/D (the result) are left alone */
static void gen_epilogue(const Proc *p)
{
    if (p->reentrant)
        stack_up(p->frame_size);
    emit("RTS");
}

/* DO var = from TO to [BY by]; body END  (PL/M-80 manual 5.1.4):
   from is evaluated once; to is evaluated and compared before every pass
   (exit when var > to); by (default 1) is evaluated after every pass and
   added to var, and the loop ends when that addition wraps around.  All
   three are converted to var's type. */
static void gen_iter(const Stmt *s)
{
    const Symbol *var = s->var->sym;
    int w = width(s->var->type);
    const char *ld = w == 8 ? "LDAB" : "LDD", *st = w == 8 ? "STAB" : "STD";
    const char *cmp = w == 8 ? "CMPB" : "SUBD", *add = w == 8 ? "ADDB" : "ADDD";
    int top = new_label(), end = new_label();
    Opnd o;

    gen_as(s->from, w);
    var_op(st, var, 0, KEEP_D);
    emit_label(top);
    if (simple_operand(s->to, w, &o)) {
        var_op(ld, var, 0, 0);
        opnd_begin(&o, w);
        emit("%s\t%s", cmp, opnd_text(&o, w, WHOLE));
        emit("LBHI\tL%d", end);
    } else {
        gen_as(s->to, w);
        var_op(cmp, var, 0, KEEP_D);
        emit("LBLO\tL%d", end);             /* limit < var */
    }
    gen_block(s->block);
    if (!s->by || simple_operand(s->by, w, &o)) {
        var_op(ld, var, 0, 0);
        if (s->by) {
            opnd_begin(&o, w);
            emit("%s\t%s", add, opnd_text(&o, w, WHOLE));
        } else {
            emit("%s\t#1", add);
        }
    } else {
        gen_as(s->by, w);
        var_op(add, var, 0, KEEP_D);
    }
    var_op(st, var, 0, KEEP_D | KEEP_CC);    /* ST leaves C alone */
    emit("LBCC\tL%d", top);                  /* carry out: wrapped, done */
    emit_label(end);
}

/* DO CASE sel; s0; s1; ... END: a table of the cases' addresses, indexed
   through X (the 6801 has no PC-relative addressing; ld01 relocates the
   table).  A selector out of range (undefined in PL/M) runs no case. */
static void gen_case(const Stmt *s)
{
    const Vec *cases = &s->block->stmts;
    int n = cases->len;
    int end = new_label(), tab = new_label();
    int *lab = xmalloc((n ? n : 1) * sizeof *lab);

    if (s->expr->type == TY_BYTE) {
        gen_expr(s->expr);
        if (n < 256) {
            emit("CMPB\t#%d", n);
            emit("LBHS\tL%d", end);
        }
        emit("LDX\t#L%d", tab);
        emit("ABX");
        emit("ABX");
    } else {
        /* D - n borrows if D < n; then 2 * (D - n) + table + 2n is the
           entry's address (mod 2^16) */
        gen_as(s->expr, 16);
        emit("SUBD\t#%d", n);
        emit("LBHS\tL%d", end);
        emit("ASLD");
        emit("ADDD\t#L%d+%d", tab, 2 * n);
        d_to_x_lose();
    }
    emit("LDX\t0,X");
    emit("JMP\t0,X");
    emit_label(tab);
    for (int i = 0; i < n; i++) {
        lab[i] = new_label();
        emit("FDB\tL%d", lab[i]);
    }
    for (int i = 0; i < n; i++) {
        emit_label(lab[i]);
        gen_stmt(cases->items[i]);
        if (i + 1 < n)
            emit("LBRA\tL%d", end);
    }
    emit_label(end);
    free(lab);
}

static void gen_stmt(const Stmt *s)
{
    if (depth)
        fatal("internal error: stack depth %d at a statement", depth);
    if (s->kind != S_DO)
        emit_source(s->loc);
    for (int i = 0; i < s->labels.len; i++)
        fprintf(out, "%s\n", ((Expr *)s->labels.items[i])->sym->asm_name);

    switch (s->kind) {
    case S_ASSIGN: {
        int widen = 0, w;
        if (hd6301 && gen_bit_assign(s))
            break;
        gen_expr(s->expr);
        for (int i = 0; i < s->targets.len; i++)
            widen |= ((Expr *)s->targets.items[i])->type == TY_ADDRESS;
        if (widen && s->expr->type == TY_BYTE)
            emit("CLRA");
        w = widen || s->expr->type == TY_ADDRESS ? 16 : 8;  /* width held in B/D */
        for (int i = 0; i < s->targets.len; i++) {
            const Expr *t = s->targets.items[i];
            const char *st = t->type == TY_BYTE ? "STAB" : "STD";
            unsigned off;
            if (t->sym->predef == PRE_STACKPTR) {
                /* S = D: TXS gives S = X - 1 */
                d_to_x_lose();
                emit("INX");
                emit("TXS");
                if (hd6301 && i + 1 < s->targets.len) {
                    emit("DEX");        /* D again, for the next target */
                    emit("XGDX");
                }
                continue;
            }
            if (fixed_location(t, &off)) {
                var_op(st, t->sym, off, KEEP_D);
            } else if (based_location(t, &off)) {
                emit("%s\t%u,X", st, based_x(t->sym, off, 1));  /* keeps D */
            } else {
                /* computing the element's address needs D: save the value */
                push(w);
                gen_elem_x(t);
                pull(w);
                emit("%s\t%s", st, xop(0));
            }
        }
        break;
    }
    case S_CALL:
        if (s->expr->kind == E_BUILTIN) {   /* CALL TIME(n), CALL MOVE(...) */
            gen_builtin(s->expr);
            break;
        }
        gen_call(s->expr);
        if (s->expr->sym->proc->interrupt)
            emit("CLI\t\t\t; a CALLed INTERRUPT procedure enables interrupts");
        break;
    case S_ENABLE:
        emit("CLI");
        break;
    case S_DISABLE:
        emit("SEI");
        break;
    case S_IF: {
        int else_label = new_label();
        gen_cond_false(s->expr, else_label);
        gen_stmt(s->then_s);
        if (s->else_s) {
            int end = new_label();
            emit("LBRA\tL%d", end);
            emit_label(else_label);
            gen_stmt(s->else_s);
            emit_label(end);
        } else {
            emit_label(else_label);
        }
        break;
    }
    case S_DO:
        gen_block(s->block);
        break;
    case S_WHILE: {
        int top = new_label(), end = new_label();
        emit_label(top);
        gen_cond_false(s->expr, end);
        gen_block(s->block);
        emit("LBRA\tL%d", top);
        emit_label(end);
        break;
    }
    case S_ITER:
        gen_iter(s);
        break;
    case S_CASE:
        gen_case(s);
        break;
    case S_RETURN:
        if (s->expr)
            gen_as(s->expr, width(s->proc->ret));
        gen_epilogue(s->proc);
        break;
    case S_GOTO:
        /* Statements leave the stack balanced, so a jump within a procedure
           needs nothing else.  Leaving a procedure (only to the main
           program's outer level) restores the main program's S. */
        if (s->goto_out)
            emit("LDS\t%s", var_ref("RT_MAINS", 0));
        emit_jump(ext(s->expr->sym));
        break;
    case S_HALT:
        if (has_interrupts())
            emit("CLI\t\t\t; HALT enables interrupts");
        need("PLM_HALT");
        emit_jump("PLM_HALT");
        break;
    case S_NULL:
        break;
    }
    if (depth)
        fatal("internal error: stack depth %d after a statement", depth);
}

static void gen_block(const Block *b)
{
    for (int i = 0; i < b->stmts.len; i++)
        gen_stmt(b->stmts.items[i]);
}

/* ------------------------------------------------ INITIAL and DATA */

static unsigned var_bytes(const Symbol *v)
{
    return (v->dim ? (unsigned)v->dim : 1) * (v->st ? v->st->size : type_size(v->type));
}

/* an initial address as an assembler expression (absolute programs) */
static const char *addr_text(const InitVal *iv)
{
    static char buf[96];
    const Expr *e = iv->addr, *v = e->lhs;
    char base[80];
    unsigned off = 0;

    if (!v)
        snprintf(base, sizeof base, "L%d", pool_label(e));
    else if (v->sym->kind == SYM_PROC)
        snprintf(base, sizeof base, "%s", ext(v->sym));
    else {
        const_offset(v, &off);
        snprintf(base, sizeof base, "%s", v->sym->asm_name);
    }
    unsigned add = (off + iv->value) & 0xffff;
    if (!add)
        snprintf(buf, sizeof buf, "%s", base);
    else if (add < 0x8000)
        snprintf(buf, sizeof buf, "%s+%u", base, add);
    else
        snprintf(buf, sizeof buf, "%s-%u", base, 0x10000 - add);
    return buf;
}

/* the initialized bytes of v, as FCB/FDB lines after `label`.  A template
   (for copying to an INITIAL AT a number) has 0 for addresses, which the
   startup code fills in, and stops after the last initialized byte. */
static void emit_init(const Symbol *v, const char *label, int is_template)
{
    unsigned used = 0, run = 0;
    unsigned last = 0;

    fprintf(out, "%s", label);
    for (int i = 0; i < v->init_vals.len; i++) {
        const InitVal *iv = v->init_vals.items[i];
        char val[100];
        if (iv->addr)
            snprintf(val, sizeof val, "%s", is_template ? "0" : addr_text(iv));
        else
            snprintf(val, sizeof val, iv->size == 1 ? "$%02X" : "$%04X", iv->value);
        if (iv->size != last || run == 8) {
            fprintf(out, "%s\t%s\t%s", i ? "\n" : "", iv->size == 1 ? "FCB" : "FDB", val);
            run = 1;
        } else {
            fprintf(out, ",%s", val);
            run++;
        }
        last = iv->size;
        used += iv->size;
    }
    fputc('\n', out);
    unsigned rest = var_bytes(v) - used;
    if (!is_template && rest)       /* the uninitialized remainder (zeros in */
        emit("RMB\t%u", rest);      /* the image, so DATA's rest reads as 0) */
}

static int *tpl;                    /* template label per sema_vars entry */

/* INITIAL values copied in at start-up: those AT a number (which an object
   file can't ORG to) */
static int needs_template(const Symbol *v)
{
    return v->absolute && v->init == INIT_INITIAL && v->init_vals.len;
}

/* copy each template into its variable, then store the initial addresses */
static void emit_initial_prologue(void)
{
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        if (!needs_template(v))
            continue;
        unsigned n = 0;
        for (int k = 0; k < v->init_vals.len; k++)
            n += ((InitVal *)v->init_vals.items[k])->size;
        fprintf(out, "; INITIAL %s\n", v->name);
        add_name(&bss_imports, "RT_CDST");
        emit("LDD\t#%s", v->asm_name);
        emit("STD\tRT_CDST");
        emit("LDX\t#L%d", tpl[i]);
        emit("LDD\t#%u", n);
        call_rt("RT_COPY");
        unsigned off = 0;
        for (int k = 0; k < v->init_vals.len; k++) {
            const InitVal *iv = v->init_vals.items[k];
            if (iv->addr) {
                gen_addr(iv->addr);
                if (iv->value)
                    emit("ADDD\t#%u", iv->value);
                emit("STD\t%s", var_ref(v->asm_name, off));
            }
            off += iv->size;
        }
    }
}

/* where an AT variable is: a number, or another variable's label */
static const char *at_text(const Symbol *v)
{
    static char buf[96];
    const InitVal *iv = &v->at->val;
    unsigned off = 0;

    if (!iv->addr) {
        snprintf(buf, sizeof buf, "$%04X", (iv->value + v->at_off) & 0xffff);
        return buf;
    }
    const Expr *t = iv->addr->lhs;
    const_offset(t, &off);
    unsigned add = (off + iv->value + v->at_off) & 0xffff;
    if (!add)
        snprintf(buf, sizeof buf, "%s", t->sym->asm_name);
    else if (add < 0x8000)
        snprintf(buf, sizeof buf, "%s+%u", t->sym->asm_name, add);
    else
        snprintf(buf, sizeof buf, "%s-%u", t->sym->asm_name, 0x10000 - add);
    return buf;
}

/* INITIAL AT a variable (absolute programs): the values are written into
   the storage they land in, so no ORG is needed.  Each variable they touch
   gets an image, a cell per byte, emitted by emit_image() in place of
   emit_init()/RMB.  The variables are laid out one after another in two
   regions: the data section, and DATA among the code. */
enum { C_NONE, C_BYTE, C_WORD, C_ADDR, C_CONT };
typedef struct {
    unsigned char kind;
    unsigned value;                 /* C_BYTE, C_WORD */
    const InitVal *iv;              /* C_ADDR */
} Cell;

static Cell **image;                /* per sema_vars entry, or NULL */

/* a variable with storage of its own in region `code` (DATA) or not */
static int region_var(const Symbol *v, int code)
{
    return !v->at && !in_frame(v) && (v->init == INIT_DATA) == code;
}

/* the variable an alias's storage belongs to, and the alias's offset in
   it (NULL if the chain of aliases ends at a number) */
static const Symbol *at_root(const Symbol *v, long *off)
{
    *off = 0;
    while (v->at) {
        const InitVal *iv = &v->at->val;
        unsigned o = 0;
        if (!iv->addr)
            return NULL;
        const Expr *t = iv->addr->lhs;
        const_offset(t, &o);
        *off += (short)((o + iv->value + v->at_off) & 0xffff);
        v = t->sym;
    }
    return v;
}

static void fill_cells(Cell *c, const Symbol *v)
{
    unsigned at = 0;
    for (int k = 0; k < v->init_vals.len; k++) {
        const InitVal *iv = v->init_vals.items[k];
        if (iv->size == 1)
            c[at] = (Cell){ C_BYTE, iv->value & 0xff, NULL };
        else {
            c[at] = iv->addr ? (Cell){ C_ADDR, 0, iv } : (Cell){ C_WORD, iv->value & 0xffff, NULL };
            c[at + 1] = (Cell){ C_CONT, 0, NULL };
        }
        at += iv->size;
    }
}

/* store one value of alias `a` at byte `addr` of a region */
static void place_cell(const Symbol *a, int code, long addr, Cell val, unsigned size)
{
    long start = 0;
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        if (!region_var(v, code))
            continue;
        long n = var_bytes(v);
        if (addr < start || addr >= start + n) {
            start += n;
            continue;
        }
        if (addr + size > start + n) {      /* a word across two variables */
            if (val.kind == C_ADDR)
                error_at(a->at->loc, "an initial address of %s would be split between "
                         "two variables", a->name);
            place_cell(a, code, addr, (Cell){ C_BYTE, val.value >> 8, NULL }, 1);
            place_cell(a, code, addr + 1, (Cell){ C_BYTE, val.value & 0xff, NULL }, 1);
            return;
        }
        if (!image[i]) {
            image[i] = xcalloc((size_t)n, sizeof (Cell));
            fill_cells(image[i], v);
        }
        Cell *c = image[i];
        long at = addr - start;
        /* a word partly overwritten keeps its other byte */
        for (long k = at; k < at + (long)size; k++) {
            long first = c[k].kind == C_CONT ? k - 1 : k;
            if ((c[first].kind == C_WORD || c[first].kind == C_ADDR)
                && (first < at || first + 1 >= at + (long)size)) {
                if (c[first].kind == C_ADDR)
                    error_at(a->at->loc, "the INITIAL values of %s overwrite part of an "
                             "initial address", a->name);
                unsigned w = c[first].value;
                c[first] = (Cell){ C_BYTE, w >> 8, NULL };
                c[first + 1] = (Cell){ C_BYTE, w & 0xff, NULL };
            }
        }
        c[at] = val;
        if (size == 2)
            c[at + 1] = (Cell){ C_CONT, 0, NULL };
        return;
    }
    error_at(a->at->loc, "the INITIAL values of %s fall outside the program's variables",
             a->name);
}

static void build_images(void)
{
    image = xcalloc(sema_vars.len ? (size_t)sema_vars.len : 1, sizeof *image);
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *a = sema_vars.items[i];
        long off;
        if (!a->at || a->init != INIT_INITIAL)
            continue;
        const Symbol *root = at_root(a, &off);
        if (!root)
            continue;                       /* AT a number: ORG there */
        int code = root->init == INIT_DATA;
        long addr = 0;
        for (int k = 0; k < sema_vars.len && sema_vars.items[k] != root; k++)
            if (region_var(sema_vars.items[k], code))
                addr += var_bytes(sema_vars.items[k]);
        addr += off;
        for (int k = 0; k < a->init_vals.len; k++) {
            const InitVal *iv = a->init_vals.items[k];
            Cell val = iv->size == 1 ? (Cell){ C_BYTE, iv->value & 0xff, NULL }
                     : iv->addr ? (Cell){ C_ADDR, 0, iv }
                     : (Cell){ C_WORD, iv->value & 0xffff, NULL };
            place_cell(a, code, addr, val, iv->size);
            addr += iv->size;
        }
    }
}

/* a variable's image as FCB/FDB/RMB lines after `label` */
static void emit_image(const char *label, const Cell *c, unsigned n)
{
    unsigned i = 0;
    int first = 1;

    fprintf(out, "%s", label);
    while (i < n) {
        const char *op;
        unsigned j = i;
        if (c[i].kind == C_NONE) {
            while (j < n && c[j].kind == C_NONE)
                j++;
            fprintf(out, "%s\tRMB\t%u", first ? "" : "\n", j - i);
        } else {
            op = c[i].kind == C_BYTE ? "FCB" : "FDB";
            fprintf(out, "%s\t%s\t", first ? "" : "\n", op);
            for (int run = 0; j < n && run < 8; run++) {
                if (c[j].kind == C_NONE || (c[j].kind == C_BYTE) != (c[i].kind == C_BYTE))
                    break;
                fprintf(out, "%s", run ? "," : "");
                if (c[j].kind == C_BYTE)
                    fprintf(out, "$%02X", c[j].value);
                else if (c[j].kind == C_WORD)
                    fprintf(out, "$%04X", c[j].value);
                else
                    fprintf(out, "%s", addr_text(c[j].iv));
                j += c[j].kind == C_BYTE ? 1 : 2;
            }
        }
        first = 0;
        i = j;
    }
    fputc('\n', out);
}

/* the variables, in declaration order (an alias may span several), then
   the aliases, all in .DATA: loaded with the program, so a variable
   without INITIAL starts as 0 as in plm09 (ld01's .BSS isn't loaded or
   cleared), and INITIAL AT an alias can land in any of them */
static void emit_variables(void)
{
    fprintf(out, "\n; variables\n");
    if (sema_goto_out)
        fprintf(out, "RT_MAINS\tRMB\t2\t\t; main program's S\n");
    if (sema_carry || sema_half)
        fprintf(out, "RT_CC\tRMB\t1\t\t; carry (bit 0) and half carry of the last + - ...\n");
    if (sema_result)
        fprintf(out, "RT_RES\tRMB\t2\t\t; and its result, for ZERO SIGN PARITY\n");
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        if (v->init == INIT_DATA || in_frame(v))
            continue;                       /* stored with the code, or on the stack */
        if (v->at)                          /* no storage of its own: below */
            continue;
        if (image && image[i])              /* with INITIAL AT values in it */
            emit_image(v->asm_name, image[i], var_bytes(v));
        else if (v->init == INIT_INITIAL)
            emit_init(v, v->asm_name, 0);   /* loaded with the program */
        else
            fprintf(out, "%s\tRMB\t%u\n", v->asm_name, var_bytes(v));
    }
    /* the aliases, after everything they may refer to (an EQU may not
       refer forward) */
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        if (!v->at || v->init == INIT_DATA || in_frame(v))
            continue;
        fprintf(out, "%s\tEQU\t%s\n", v->asm_name, at_text(v));
    }
}

/* DATA variables, and INITIAL templates (see needs_template): part of the
   code */
static void emit_code_data(void)
{
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        char label[32];
        if (v->init == INIT_DATA) {
            fprintf(out, "\n; DATA %s\n", v->name);
            if (image && image[i])
                emit_image(v->asm_name, image[i], var_bytes(v));
            else
                emit_init(v, v->asm_name, 0);
        } else if (needs_template(v)) {
            fprintf(out, "\n; INITIAL values of %s\n", v->name);
            snprintf(label, sizeof label, "L%d", tpl[i]);
            emit_init(v, label, 1);
        }
    }
}

static void emit_pools(void)
{
    if (npools)
        fprintf(out, "\n; constant lists\n");
    for (int i = 0; i < npools; i++) {
        const Expr *e = pools[i].e;
        fprintf(out, "L%d", pools[i].label);
        for (int k = 0; k < e->ndata; k++) {
            if (k % 16 == 0)
                fprintf(out, "%s\tFCB\t", k ? "\n" : "");
            else
                fputc(',', out);
            fprintf(out, "$%02X", e->data[k]);
        }
        fputc('\n', out);
    }
}

/* A PUBLIC procedure's entry under its own name, for callers that use the
   EXTERNAL convention (other modules, assembly code): every argument
   pushed as a word, the last one also in D; the result in B or D.  After
   TSX the return address is at 0,X and argument i of n at
   2 + 2 * (n - 1 - i),X (n <= 126 keeps that in reach).  An ordinary
   procedure gets the arguments copied into its parameter slots and is
   jumped to; a REENTRANT one gets them pushed again in their declared
   widths, as its own callers do (X stays put while they are pushed), and
   is called. */
static void emit_public_entry(const Proc *p)
{
    int n = p->params.len;

    fprintf(out, "\n; PUBLIC %s: called by its name with the EXTERNAL convention\n%s\n",
            p->name, p->name);
    if (n)
        emit("TSX");
    for (int i = 0; i < n; i++) {
        const Symbol *param = ((VarDecl *)p->params.items[i])->sym;
        int off = 2 + 2 * (n - 1 - i);          /* past the return address */
        if (param->type == TY_BYTE) {
            emit("LDAB\t%d,X", off + 1);
            if (p->reentrant)
                emit("PSHB");
            else
                emit("STAB\t%s", var_ref(param->asm_name, 0));
        } else {
            emit("LDD\t%d,X", off);
            if (p->reentrant) {
                emit("PSHB");
                emit("PSHA");
            } else {
                emit("STD\t%s", var_ref(param->asm_name, 0));
            }
        }
    }
    if (!p->reentrant) {
        emit_jump(p->sym->asm_name);
        return;
    }
    emit_call(p->sym->asm_name);
    stack_up(p->arg_size);
    emit("RTS");
}

/* a REENTRANT procedure's variables: their offsets in the frame, from
   S + 1 between statements (see sema's layout_frame), as EQUs */
static void emit_frame(const Proc *p)
{
    for (int i = 0; i < sema_vars.len; i++) {
        const Symbol *v = sema_vars.items[i];
        if (!in_frame(v) || v->owner != p)
            continue;
        if (v->at)
            fprintf(out, "%s\tEQU\t%s\n", v->asm_name, at_text(v));
        else
            fprintf(out, "%s\tEQU\t%u\n", v->asm_name, v->frame_off);
    }
}

/* can procedure p run RT_COPY (MOVE), itself or through a procedure it
   calls?  An EXTERNAL procedure might (another module's MOVE). */
static int may_copy(const Proc *p, Vec *seen)
{
    for (int i = 0; i < seen->len; i++)
        if (seen->items[i] == p)
            return 0;
    vec_push(seen, (void *)p);
    if (p->moves || p->calls_external)
        return 1;
    for (int i = 0; i < p->callees.len; i++)
        if (may_copy(p->callees.items[i], seen))
            return 1;
    return 0;
}

/* Interrupt entries: RT_INTn calls INTERRUPT n's procedure and returns
   with RTI.  The 6801 stacks every register (A, B, X, CC and the return
   address) on any interrupt, so the entry saves only what lives in
   memory: the flags (RT_CC, RT_RES) of the interrupted code, and, if the
   procedure may MOVE, RT_COPY's three words (RT_CDST, RT_CSRC, RT_CEND),
   which an interrupted MOVE is using. */
static void emit_interrupt_entries(void)
{
    static const char *const copy_words[] = { "RT_CDST", "RT_CSRC", "RT_CEND" };

    for (int n = 0; n < INTERRUPTS; n++) {
        const Proc *p = sema_interrupt[n];
        if (!p)
            continue;
        Vec seen = { 0 };
        int copy = may_copy(p, &seen);
        free(seen.items);
        fprintf(out, "\n; %s interrupt: procedure %s (INTERRUPT %d, vector $%04X)\nRT_INT%d\n",
                int_name[n], p->name, n, 0xFFF0 + 2 * n, n);
        if (sema_carry || sema_half) {  /* the interrupted code's flags */
            emit("LDAA\tRT_CC");
            emit("PSHA");
        }
        if (sema_result) {
            emit("LDX\tRT_RES");
            emit("PSHX");
        }
        for (int k = 0; copy && k < 3; k++) {
            add_name(&bss_imports, copy_words[k]);
            emit("LDX\t%s%s", copy_words[k], k ? "" : "\t\t; RT_COPY's words, for MOVE");
            emit("PSHX");
        }
        emit_call(p->sym->asm_name);
        for (int k = 2; copy && k >= 0; k--) {
            emit("PULX");
            emit("STX\t%s", copy_words[k]);
        }
        if (sema_result) {
            emit("PULX");
            emit("STX\tRT_RES");
        }
        if (sema_carry || sema_half) {
            emit("PULA");
            emit("STAA\tRT_CC");
        }
        emit("RTI\t\t\t; restores the registers: interrupts enabled again");
    }
}

static void emit_code(const Program *prog, int with_main)
{
    if (!with_main)
        goto procedures;
    fprintf(out, "\n; program %s\nPLM_MAIN\n", prog->name);
    if (sema_goto_out)
        emit("STS\t%s\t; for GOTOs out of procedures", var_ref("RT_MAINS", 0));
    if (sema_carry || sema_half)
        emit("CLR\t%s\t\t; no carry yet", var_ref("RT_CC", 0));
    if (sema_result) {
        emit("CLR\t%s\t\t; and a result of 0", var_ref("RT_RES", 0));
        emit("CLR\t%s", var_ref("RT_RES", 1));
    }
    emit_initial_prologue();
    for (int n = 0; n < INTERRUPTS; n++) {
        if (!sema_interrupt[n])
            continue;
        emit("LDX\t#RT_INT%d\t\t; install the %s handler", n, int_name[n]);
        emit("LDAB\t#%d", n);
        call_rt("PLM_SETINT");
    }
    gen_block(prog->body);
    emit("RTS");

procedures:
    for (int i = 0; i < sema_procs.len; i++) {
        const Proc *p = sema_procs.items[i];
        if (p->external)
            continue;
        fprintf(out, "\n; procedure %s%s\n", p->name, p->reentrant ? " (REENTRANT)" : "");
        if (p->reentrant)
            emit_frame(p);
        fprintf(out, "%s\n", p->sym->asm_name);
        if (p->reentrant)
            stack_down(p->frame_size);
        gen_block(p->body);
        const Vec *body = &p->body->stmts;
        if (!body->len || ((Stmt *)body->items[body->len - 1])->kind != S_RETURN)
            gen_epilogue(p);
        if (p->public)
            emit_public_entry(p);
    }

    /* LABEL PUBLIC: the PL/M label under its own name, for assembly code */
    if (sema_public_labels.len)
        fputc('\n', out);
    for (int i = 0; i < sema_public_labels.len; i++) {
        const Symbol *l = sema_public_labels.items[i];
        fprintf(out, "%s\tEQU\t%s\t\t; LABEL PUBLIC\n", l->name, l->asm_name);
    }

    emit_interrupt_entries();
    emit_code_data();               /* ld01 links the runtime and the hooks */
}

void codegen(FILE *f, const Program *prog, const CodegenOptions *opt)
{
    out = f;
    hd6301 = opt->hd6301;
    label_no = 0;
    npools = 0;
    depth = 0;
    last_comment_line = last_comment_file = 0;
    imports.len = bss_imports.len = 0;
    if (opt->vectors && !sema_main)
        fatal("--vectors is only for the main module (the one with statements)");
    tpl = xcalloc(sema_vars.len ? (size_t)sema_vars.len : 1, sizeof *tpl);
    for (int i = 0; i < sema_vars.len; i++)
        if (needs_template(sema_vars.items[i]))
            tpl[i] = new_label();
    build_images();

    /* an object for as01 and ld01: code, DATA, templates and constant lists
       in .TEXT, the variables in .DATA, in declaration order (as one
       section, so that an alias may span several).  ld01 places it and
       links the runtime and the hooks.  The module with statements is the
       main module: crtplm.o calls its PLM_MAIN. */
    fprintf(out, "; generated by plmc01 from %s (%s module, for as01 and ld01)\n", src_name,
            sema_main ? "main" : "non-main");
    if (hd6301)
        emit("CPU\t6301\t\t; the HD6301/6303's instructions too");
    emit(".TEXT");
    if (sema_main)
        emit("EXPORT\tPLM_MAIN");
    for (int i = 0; i < sema_public_procs.len; i++)
        emit("EXPORT\t%s", ((const Proc *)sema_public_procs.items[i])->name);
    for (int i = 0; i < sema_public_labels.len; i++)
        emit("EXPORT\t%s", ((const Symbol *)sema_public_labels.items[i])->name);
    emit_code(prog, sema_main);

    fprintf(out, "\n\t.DATA\n");
    emit_variables();
    if (sema_uses_memory)
        emit("IMPORT\t__end\t\t; MEMORY (ld01 defines it after all data)");

    fprintf(out, "\n\t.TEXT\n");
    emit_pools();                   /* after anything that may use one */
    if (opt->vectors) {
        /* the 6801's vectors, $FFF0 to $FFFF: location counter 15, which
           runtime/vectors.ld places there */
        const char *v[8] = { "0", "0", "0", "0", "0", "0", "0", "RT_START" };
        static const char *const entry[INTERRUPTS] = {
            "RT_INT0", "RT_INT1", "RT_INT2", "RT_INT3", "RT_INT4", "RT_INT5", "RT_INT6"
        };
        for (int n = 0; n < INTERRUPTS; n++)
            if (sema_interrupt[n])
                v[n] = entry[n];
        need("RT_START");
        fprintf(out, "\n; vectors: SCI, timer overflow, output compare, input capture, IRQ, "
                "SWI, NMI, reset\n");
        emit("LOC\t15");
        emit("FDB\t%s,%s,%s,%s", v[0], v[1], v[2], v[3]);
        emit("FDB\t%s,%s,%s,%s", v[4], v[5], v[6], v[7]);
        emit(".TEXT");
    }
    if (imports.len)
        fputc('\n', out);
    for (int i = 0; i < imports.len; i++)
        emit("IMPORT\t%s", (const char *)imports.items[i]);
    if (bss_imports.len) {
        emit(".BSS");
        for (int i = 0; i < bss_imports.len; i++)
            emit("IMPORT\t%s", (const char *)bss_imports.items[i]);
    }
    emit("END");
}
