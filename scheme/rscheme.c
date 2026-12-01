/* rscheme.c — Ratchet 核のための最小 Scheme インタプリタ
 * SUBSET.md の実装。アリーナ確保（GC なし）、末尾最適化なし。
 * 使い方: rscheme <file.scm> [args...]  （引数は *args* に文字列のリストで渡る）
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

typedef enum { T_INT, T_SYM, T_STR, T_PAIR, T_NIL, T_BOOL, T_CLOS, T_BLTN, T_VOID } Type;
typedef struct Val Val;
typedef Val *(*BuiltinFn)(Val *args);
struct Val {
    Type t;
    long i;
    char *s;              /* SYM / STR */
    Val *a, *d;           /* PAIR */
    Val *params, *body, *env; /* CLOS */
    BuiltinFn fn;         /* BLTN */
};

static Val NILv = { .t = T_NIL };
static Val TRUEv = { .t = T_BOOL, .i = 1 };
static Val FALSEv = { .t = T_BOOL, .i = 0 };
static Val VOIDv = { .t = T_VOID };
#define NIL (&NILv)
#define TRUEV (&TRUEv)
#define FALSEV (&FALSEv)
#define VOIDV (&VOIDv)

static void die(const char *msg) { fprintf(stderr, "rscheme: %s\n", msg); exit(1); }

/* アリーナ確保 */
#define ARENA_N 65536
typedef struct Block { struct Block *next; Val vals[ARENA_N]; int used; } Block;
static Block *arena = NULL;
static Val *alloc(void) {
    if (!arena || arena->used >= ARENA_N) {
        Block *b = malloc(sizeof(Block));
        if (!b) die("out of memory");
        b->next = arena; b->used = 0; arena = b;
    }
    return &arena->vals[arena->used++];
}
static char *xstrdup(const char *s) {
    size_t n = strlen(s) + 1; char *p = malloc(n);
    if (!p) die("out of memory");
    memcpy(p, s, n); return p;
}
static Val *mk(Type t) { Val *v = alloc(); memset(v, 0, sizeof(Val)); v->t = t; return v; }
static Val *mkint(long i) { Val *v = mk(T_INT); v->i = i; return v; }
static Val *mkstr(const char *s) { Val *v = mk(T_STR); v->s = xstrdup(s); return v; }
static Val *cons(Val *a, Val *d) { Val *v = mk(T_PAIR); v->a = a; v->d = d; return v; }

/* シンボルのインターン */
#define SYM_MAX 8192
static char *symtab[SYM_MAX]; static int nsyms = 0;
static Val *intern(const char *s) {
    for (int i = 0; i < nsyms; i++) if (!strcmp(symtab[i], s)) { Val *v = mk(T_SYM); v->s = symtab[i]; return v; }
    if (nsyms >= SYM_MAX) die("too many symbols");
    symtab[nsyms] = xstrdup(s);
    Val *v = mk(T_SYM); v->s = symtab[nsyms]; nsyms++; return v;
}
static int is_sym(Val *v, const char *s) { return v->t == T_SYM && !strcmp(v->s, s); }
static int truthy(Val *v) { return v != FALSEV; }

/* ---------- リーダ ---------- */
typedef struct { const char *p; } Reader;
static void skip_ws(Reader *r) {
    for (;;) {
        while (*r->p && isspace((unsigned char)*r->p)) r->p++;
        if (*r->p == ';') { while (*r->p && *r->p != '\n') r->p++; continue; }
        break;
    }
}
static Val *read_form(Reader *r);
static Val *read_list(Reader *r) {
    skip_ws(r);
    if (*r->p == ')') { r->p++; return NIL; }
    if (*r->p == '.' && (r->p[1] == ' ' || r->p[1] == ')' || r->p[1] == '\t' || r->p[1] == '\n')) {
        r->p++; Val *tail = read_form(r); skip_ws(r);
        if (*r->p == ')') r->p++;
        return tail;
    }
    Val *first = read_form(r);
    return cons(first, read_list(r));
}
static Val *read_form(Reader *r) {
    skip_ws(r);
    char c = *r->p;
    if (!c) die("unexpected EOF");
    if (c == '(') { r->p++; return read_list(r); }
    if (c == ')') die("unexpected )");
    if (c == '\'') { r->p++; return cons(intern("quote"), cons(read_form(r), NIL)); }
    if (c == '"') {
        r->p++;
        static char buf[65536]; int n = 0;
        while (*r->p && *r->p != '"') {
            if (*r->p == '\\' && r->p[1]) { r->p++; if (*r->p == 'n') buf[n++] = '\n'; else if (*r->p == 't') buf[n++] = '\t'; else buf[n++] = *r->p; r->p++; }
            else buf[n++] = *r->p++;
        }
        if (*r->p == '"') r->p++;
        buf[n] = 0;
        return mkstr(buf);
    }
    if (c == '#' && r->p[1] == 't') { r->p += 2; return TRUEV; }
    if (c == '#' && r->p[1] == 'f') { r->p += 2; return FALSEV; }
    static char buf[4096]; int n = 0;
    while (*r->p && !isspace((unsigned char)*r->p) && *r->p != '(' && *r->p != ')' && *r->p != ';' && *r->p != '"') buf[n++] = *r->p++;
    buf[n] = 0;
    if (n == 0) die("reader stuck");
    char *end; long v = strtol(buf, &end, 10);
    if (end != buf && *end == 0 && n > 0 && !(n == 1 && (buf[0] == '+' || buf[0] == '-'))) return mkint(v);
    if (!strcmp(buf, "+") || !strcmp(buf, "-")) return intern(buf);
    /* 数字っぽいが読み切れないもの（120s 等）はシンボルとして返す */
    return intern(buf);
}

/* ---------- 環境 ---------- */
static Val *env_lookup(Val *env, const char *name) {
    for (Val *e = env; e->t == T_PAIR; e = e->d)
        for (Val *f = e->a; f->t == T_PAIR; f = f->d)
            if (!strcmp(f->a->a->s, name)) return f->a->d;
    return NULL;
}
static void env_define(Val *env, Val *sym, Val *val) {
    Val *frame = env->a;
    for (Val *f = frame; f->t == T_PAIR; f = f->d)
        if (!strcmp(f->a->a->s, sym->s)) { f->a->d = val; return; }
    env->a = cons(cons(sym, val), frame);
}
static Val *env_extend(Val *env, Val *params, Val *args) {
    Val *frame = NIL;
    Val *p = params, *a = args;
    while (p->t == T_PAIR && a->t == T_PAIR) { frame = cons(cons(p->a, a->a), frame); p = p->d; a = a->d; }
    if (p->t == T_SYM) frame = cons(cons(p, a), frame);
    return cons(frame, env);
}

/* ---------- 表示 ---------- */
static void print_val(FILE *out, Val *v, int write_mode) {
    switch (v->t) {
        case T_INT: fprintf(out, "%ld", v->i); break;
        case T_SYM: fprintf(out, "%s", v->s); break;
        case T_STR:
            if (write_mode) { fputc('"', out); for (char *p = v->s; *p; p++) { if (*p == '"' || *p == '\\') fputc('\\', out); fputc(*p, out); } fputc('"', out); }
            else fprintf(out, "%s", v->s);
            break;
        case T_NIL: fprintf(out, "()"); break;
        case T_BOOL: fprintf(out, v->i ? "#t" : "#f"); break;
        case T_VOID: break;
        case T_CLOS: fprintf(out, "#<closure>"); break;
        case T_BLTN: fprintf(out, "#<builtin>"); break;
        case T_PAIR: {
            fputc('(', out);
            Val *cur = v;
            int first = 1;
            while (cur->t == T_PAIR) { if (!first) fputc(' ', out); print_val(out, cur->a, write_mode); first = 0; cur = cur->d; }
            if (cur != NIL) { fprintf(out, " . "); print_val(out, cur, write_mode); }
            fputc(')', out);
            break;
        }
    }
}

/* ---------- 評価 ---------- */
static Val *eval(Val *x, Val *env);
static Val *evlist(Val *xs, Val *env) {
    if (xs->t != T_PAIR) return NIL;
    return cons(eval(xs->a, env), evlist(xs->d, env));
}
static Val *eval_body(Val *body, Val *env) {
    Val *r = VOIDV;
    for (Val *b = body; b->t == T_PAIR; b = b->d) r = eval(b->a, env);
    return r;
}
static Val *apply(Val *fn, Val *args) {
    if (fn->t == T_BLTN) return fn->fn(args);
    if (fn->t == T_CLOS) return eval_body(fn->body, env_extend(fn->env, fn->params, args));
    die("not a procedure"); return NULL;
}
static Val *eval(Val *x, Val *env) {
    if (x->t == T_SYM) { Val *v = env_lookup(env, x->s); if (!v) { fprintf(stderr, "unbound: %s\n", x->s); die("unbound variable"); } return v; }
    if (x->t != T_PAIR) return x;
    Val *head = x->a;
    if (head->t == T_SYM) {
        const char *h = head->s;
        if (!strcmp(h, "quote")) return x->d->a;
        if (!strcmp(h, "if")) { Val *c = eval(x->d->a, env); if (truthy(c)) return eval(x->d->d->a, env); return x->d->d->d->t == T_PAIR ? eval(x->d->d->d->a, env) : VOIDV; }
        if (!strcmp(h, "define")) {
            Val *target = x->d->a;
            if (target->t == T_PAIR) { /* (define (f a...) body...) */
                Val *clo = mk(T_CLOS); clo->params = target->d; clo->body = x->d->d; clo->env = env;
                env_define(env, target->a, clo); return VOIDV;
            }
            env_define(env, target, eval(x->d->d->a, env)); return VOIDV;
        }
        if (!strcmp(h, "set!")) {
            Val *val = eval(x->d->d->a, env);
            for (Val *e = env; e->t == T_PAIR; e = e->d)
                for (Val *f = e->a; f->t == T_PAIR; f = f->d)
                    if (!strcmp(f->a->a->s, x->d->a->s)) { f->a->d = val; return VOIDV; }
            die("set! on unbound"); }
        if (!strcmp(h, "lambda")) { Val *clo = mk(T_CLOS); clo->params = x->d->a; clo->body = x->d->d; clo->env = env; return clo; }
        if (!strcmp(h, "begin")) return eval_body(x->d, env);
        if (!strcmp(h, "let") || !strcmp(h, "let*")) {
            int star = !strcmp(h, "let*");
            Val *frame = NIL; Val *newenv = cons(NIL, env); newenv->a = NIL;
            Val *scope = star ? newenv : env;
            for (Val *b = x->d->a; b->t == T_PAIR; b = b->d)
                frame = cons(cons(b->a->a, eval(b->a->d->a, scope)), frame);
            newenv->a = frame;
            return eval_body(x->d->d, newenv);
        }
        if (!strcmp(h, "cond")) {
            for (Val *c = x->d; c->t == T_PAIR; c = c->d) {
                Val *clause = c->a;
                if (is_sym(clause->a, "else")) return eval_body(clause->d, env);
                if (truthy(eval(clause->a, env))) return eval_body(clause->d, env);
            }
            return VOIDV;
        }
        if (!strcmp(h, "and")) { Val *r = TRUEV; for (Val *b = x->d; b->t == T_PAIR; b = b->d) { r = eval(b->a, env); if (!truthy(r)) return FALSEV; } return r; }
        if (!strcmp(h, "or")) { for (Val *b = x->d; b->t == T_PAIR; b = b->d) { Val *r = eval(b->a, env); if (truthy(r)) return r; } return FALSEV; }
        if (!strcmp(h, "when")) { if (truthy(eval(x->d->a, env))) return eval_body(x->d->d, env); return VOIDV; }
        if (!strcmp(h, "unless")) { if (!truthy(eval(x->d->a, env))) return eval_body(x->d->d, env); return VOIDV; }
    }
    Val *fn = eval(head, env);
    return apply(fn, evlist(x->d, env));
}

/* ---------- 組込み ---------- */
static Val *global_env;
static Val *arg1(Val *a) { return a->a; }
static Val *arg2(Val *a) { return a->d->a; }
static long length_of(Val *xs) { long n = 0; while (xs->t == T_PAIR) { n++; xs = xs->d; } return n; }
static int val_equal(Val *a, Val *b) {
    if (a->t != b->t) return 0;
    switch (a->t) {
        case T_INT: case T_BOOL: return a->i == b->i;
        case T_SYM: case T_STR: return !strcmp(a->s, b->s);
        case T_NIL: case T_VOID: return 1;
        case T_PAIR: return val_equal(a->a, b->a) && val_equal(a->d, b->d);
        default: return a == b;
    }
}
static char *slurp(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
    char *buf = malloc(n + 1);
    if (fread(buf, 1, n, f) != (size_t)n) { fclose(f); free(buf); return NULL; }
    buf[n] = 0; fclose(f); return buf;
}
static Val *b_cons(Val *a) { return cons(arg1(a), arg2(a)); }
static Val *b_car(Val *a) { return arg1(a)->a; }
static Val *b_cdr(Val *a) { return arg1(a)->d; }
static Val *b_nullp(Val *a) { return arg1(a)->t == T_NIL ? TRUEV : FALSEV; }
static Val *b_pairp(Val *a) { return arg1(a)->t == T_PAIR ? TRUEV : FALSEV; }
static Val *b_list(Val *a) { return a; }
static Val *b_length(Val *a) { return mkint(length_of(arg1(a))); }
static Val *b_append(Val *a) {
    if (a->t != T_PAIR) return NIL;
    if (a->d->t != T_PAIR) return arg1(a);
    Val *xs = arg1(a); Val *rest = b_append(a->d);
    if (xs->t != T_PAIR) return rest;
    return cons(xs->a, b_append(cons(xs->d, cons(rest, NIL))));
}
static Val *b_reverse(Val *a) { Val *r = NIL; for (Val *x = arg1(a); x->t == T_PAIR; x = x->d) r = cons(x->a, r); return r; }
static Val *b_map(Val *a) {
    Val *fn = arg1(a); Val *r = NIL;
    for (Val *x = arg2(a); x->t == T_PAIR; x = x->d) r = cons(apply(fn, cons(x->a, NIL)), r);
    return b_reverse(cons(r, NIL));
}
static Val *b_filter(Val *a) {
    Val *fn = arg1(a); Val *r = NIL;
    for (Val *x = arg2(a); x->t == T_PAIR; x = x->d) if (truthy(apply(fn, cons(x->a, NIL)))) r = cons(x->a, r);
    return b_reverse(cons(r, NIL));
}
static Val *b_fold(Val *a) {
    Val *fn = arg1(a); Val *acc = arg2(a);
    for (Val *x = a->d->d->a; x->t == T_PAIR; x = x->d) acc = apply(fn, cons(x->a, cons(acc, NIL)));
    return acc;
}
static Val *b_apply(Val *a) { return apply(arg1(a), arg2(a)); }
static Val *b_assoc(Val *a) {
    for (Val *x = arg2(a); x->t == T_PAIR; x = x->d) if (x->a->t == T_PAIR && val_equal(x->a->a, arg1(a))) return x->a;
    return FALSEV;
}
static Val *b_assq(Val *a) {
    for (Val *x = arg2(a); x->t == T_PAIR; x = x->d)
        if (x->a->t == T_PAIR && x->a->a->t == arg1(a)->t && ((arg1(a)->t == T_SYM && !strcmp(x->a->a->s, arg1(a)->s)) || x->a->a == arg1(a))) return x->a;
    return FALSEV;
}
static Val *b_member(Val *a) {
    for (Val *x = arg2(a); x->t == T_PAIR; x = x->d) if (val_equal(x->a, arg1(a))) return x;
    return FALSEV;
}
static Val *b_equalp(Val *a) { return val_equal(arg1(a), arg2(a)) ? TRUEV : FALSEV; }
static Val *b_eqp(Val *a) {
    Val *x = arg1(a), *y = arg2(a);
    if (x->t == T_SYM && y->t == T_SYM) return !strcmp(x->s, y->s) ? TRUEV : FALSEV;
    return x == y ? TRUEV : FALSEV;
}
static Val *b_not(Val *a) { return truthy(arg1(a)) ? FALSEV : TRUEV; }
static Val *b_symbolp(Val *a) { return arg1(a)->t == T_SYM ? TRUEV : FALSEV; }
static Val *b_stringp(Val *a) { return arg1(a)->t == T_STR ? TRUEV : FALSEV; }
static Val *b_integerp(Val *a) { return arg1(a)->t == T_INT ? TRUEV : FALSEV; }
static Val *b_procedurep(Val *a) { Type t = arg1(a)->t; return (t == T_CLOS || t == T_BLTN) ? TRUEV : FALSEV; }
static Val *b_zerop(Val *a) { return arg1(a)->i == 0 ? TRUEV : FALSEV; }
static Val *arith(Val *a, char op) {
    long r = (op == '*') ? 1 : 0; int first = 1;
    for (Val *x = a; x->t == T_PAIR; x = x->d) {
        long v = x->a->i;
        if (first && (op == '-' || op == '/' || op == '%')) { r = v; first = 0; continue; }
        first = 0;
        switch (op) { case '+': r += v; break; case '-': r -= v; break; case '*': r *= v; break; case '/': r = v ? r / v : 0; break; case '%': r = v ? ((r % v) + (v < 0 ? -v : v)) % (v < 0 ? -v : v) : 0; break; }
    }
    if (op == '-' && a->t == T_PAIR && a->d->t != T_PAIR) r = -a->a->i;
    return mkint(r);
}
static Val *b_add(Val *a) { return arith(a, '+'); }
static Val *b_sub(Val *a) { return arith(a, '-'); }
static Val *b_mul(Val *a) { return arith(a, '*'); }
static Val *b_quot(Val *a) { return arith(a, '/'); }
static Val *b_mod(Val *a) { return arith(a, '%'); }
static Val *cmp(Val *a, char op) {
    long x = arg1(a)->i, y = arg2(a)->i; int r = 0;
    switch (op) { case '=': r = x == y; break; case '<': r = x < y; break; case '>': r = x > y; break; case 'l': r = x <= y; break; case 'g': r = x >= y; break; }
    return r ? TRUEV : FALSEV;
}
static Val *b_numeq(Val *a) { return cmp(a, '='); }
static Val *b_lt(Val *a) { return cmp(a, '<'); }
static Val *b_gt(Val *a) { return cmp(a, '>'); }
static Val *b_le(Val *a) { return cmp(a, 'l'); }
static Val *b_ge(Val *a) { return cmp(a, 'g'); }
static Val *b_string_append(Val *a) {
    size_t total = 1;
    for (Val *x = a; x->t == T_PAIR; x = x->d) total += strlen(x->a->s);
    char *buf = malloc(total); buf[0] = 0;
    for (Val *x = a; x->t == T_PAIR; x = x->d) strcat(buf, x->a->s);
    Val *v = mkstr(buf); free(buf); return v;
}
static Val *b_string_length(Val *a) { return mkint(strlen(arg1(a)->s)); }
static Val *b_substring(Val *a) {
    const char *s = arg1(a)->s; long from = arg2(a)->i, to = a->d->d->a->i;
    if (from < 0) from = 0; if (to > (long)strlen(s)) to = strlen(s); if (to < from) to = from;
    char *buf = malloc(to - from + 1); memcpy(buf, s + from, to - from); buf[to - from] = 0;
    Val *v = mkstr(buf); free(buf); return v;
}
static Val *b_sym_to_str(Val *a) { return mkstr(arg1(a)->s); }
static Val *b_str_to_sym(Val *a) { return intern(arg1(a)->s); }
static Val *b_num_to_str(Val *a) { char buf[64]; snprintf(buf, 64, "%ld", arg1(a)->i); return mkstr(buf); }
static Val *b_str_to_num(Val *a) { return mkint(strtol(arg1(a)->s, NULL, 10)); }
static Val *b_string_eq(Val *a) { return !strcmp(arg1(a)->s, arg2(a)->s) ? TRUEV : FALSEV; }
static Val *b_string_lt(Val *a) { return strcmp(arg1(a)->s, arg2(a)->s) < 0 ? TRUEV : FALSEV; }
static Val *b_display(Val *a) { print_val(stdout, arg1(a), 0); fflush(stdout); return VOIDV; }
static Val *b_write(Val *a) { print_val(stdout, arg1(a), 1); fflush(stdout); return VOIDV; }
static Val *b_newline(Val *a) { (void)a; putchar('\n'); return VOIDV; }
static Val *b_read_forms(Val *a) {
    char *text = slurp(arg1(a)->s);
    if (!text) { fprintf(stderr, "cannot read %s\n", arg1(a)->s); die("read-forms failed"); }
    Reader r = { text };
    Val *forms = NIL;
    for (;;) { skip_ws(&r); if (!*r.p) break; forms = cons(read_form(&r), forms); }
    return b_reverse(cons(forms, NIL));
}
static Val *b_write_text(Val *a) {
    FILE *f = fopen(arg1(a)->s, "wb");
    if (!f) die("write-text failed");
    fputs(arg2(a)->s, f); fclose(f); return VOIDV;
}
static Val *b_file_exists(Val *a) { FILE *f = fopen(arg1(a)->s, "rb"); if (f) { fclose(f); return TRUEV; } return FALSEV; }
static Val *b_fatal(Val *a) { print_val(stderr, arg1(a), 0); fputc('\n', stderr); exit(1); }
static Val *b_string_to_forms(Val *a) {
    Reader r = { arg1(a)->s };
    Val *forms = NIL;
    for (;;) { skip_ws(&r); if (!*r.p) break; forms = cons(read_form(&r), forms); }
    return b_reverse(cons(forms, NIL));
}


static Val *b_bitand(Val *a) { long r = arg1(a)->i; for (Val *x = a->d; x->t == T_PAIR; x = x->d) r &= x->a->i; return mkint(r); }
static Val *b_bitor(Val *a) { long r = 0; for (Val *x = a; x->t == T_PAIR; x = x->d) r |= x->a->i; return mkint(r); }
static Val *b_bitxor(Val *a) { long r = 0; for (Val *x = a; x->t == T_PAIR; x = x->d) r ^= x->a->i; return mkint(r); }
static Val *b_bitnot(Val *a) { return mkint(~arg1(a)->i); }
static Val *b_ash(Val *a) { long v = arg1(a)->i, n = arg2(a)->i; return mkint(n >= 0 ? v << n : v >> -n); }
static Val *b_str_byte_ref(Val *a) { return mkint((unsigned char)arg1(a)->s[arg2(a)->i]); }
static Val *b_slurp(Val *a) { char *t = slurp(arg1(a)->s); if (!t) die("slurp failed"); Val *v = mkstr(t); free(t); return v; }

static void def_builtin(const char *name, BuiltinFn fn) {
    Val *v = mk(T_BLTN); v->fn = fn;
    env_define(global_env, intern(name), v);
}
static void init_builtins(void) {
    global_env = cons(NIL, NIL);
    def_builtin("cons", b_cons); def_builtin("car", b_car); def_builtin("cdr", b_cdr);
    def_builtin("null?", b_nullp); def_builtin("pair?", b_pairp); def_builtin("list", b_list);
    def_builtin("length", b_length); def_builtin("append", b_append); def_builtin("reverse", b_reverse);
    def_builtin("map", b_map); def_builtin("filter", b_filter); def_builtin("fold-left", b_fold);
    def_builtin("apply", b_apply); def_builtin("assoc", b_assoc); def_builtin("assq", b_assq);
    def_builtin("member", b_member); def_builtin("equal?", b_equalp); def_builtin("eq?", b_eqp);
    def_builtin("not", b_not); def_builtin("symbol?", b_symbolp); def_builtin("string?", b_stringp);
    def_builtin("integer?", b_integerp); def_builtin("procedure?", b_procedurep); def_builtin("zero?", b_zerop);
    def_builtin("+", b_add); def_builtin("-", b_sub); def_builtin("*", b_mul);
    def_builtin("quotient", b_quot); def_builtin("modulo", b_mod);
    def_builtin("=", b_numeq); def_builtin("<", b_lt); def_builtin(">", b_gt);
    def_builtin("<=", b_le); def_builtin(">=", b_ge);
    def_builtin("string-append", b_string_append); def_builtin("string-length", b_string_length);
    def_builtin("substring", b_substring); def_builtin("symbol->string", b_sym_to_str);
    def_builtin("string->symbol", b_str_to_sym); def_builtin("number->string", b_num_to_str);
    def_builtin("string->number", b_str_to_num); def_builtin("string=?", b_string_eq);
    def_builtin("string<?", b_string_lt);
    def_builtin("display", b_display); def_builtin("write", b_write); def_builtin("newline", b_newline);
    def_builtin("read-forms", b_read_forms); def_builtin("write-text", b_write_text);
    def_builtin("file-exists?", b_file_exists); def_builtin("fatal", b_fatal);
    def_builtin("string->forms", b_string_to_forms);
    def_builtin("bitwise-and", b_bitand); def_builtin("bitwise-ior", b_bitor);
    def_builtin("bitwise-xor", b_bitxor); def_builtin("bitwise-not", b_bitnot);
    def_builtin("arithmetic-shift", b_ash); def_builtin("string-byte-ref", b_str_byte_ref);
    def_builtin("slurp", b_slurp);
}


/* 引数なしで起動したら REPL */
static int repl_main(void) {
    printf("rscheme REPL. Ctrl-D to exit.\n");
    static char buf[262144];
    for (;;) {
        printf("rscheme> "); fflush(stdout);
        size_t len = 0; int depth = 0; int instr = 0; int esc = 0; int got = 0;
        for (;;) {
            int ch = getchar();
            if (ch == EOF) { if (!got) return 0; break; }
            got = 1;
            if (len < sizeof(buf) - 1) buf[len++] = (char)ch;
            if (instr) { if (esc) esc = 0; else if (ch == '\\') esc = 1; else if (ch == '"') instr = 0; }
            else if (ch == '"') instr = 1;
            else if (ch == '(') depth++;
            else if (ch == ')') depth--;
            if (ch == '\n' && depth <= 0) break;
        }
        buf[len] = 0;
        Reader r = { buf };
        skip_ws(&r);
        if (!*r.p) continue;
        Val *v = eval(read_form(&r), global_env);
        if (v != VOIDV) { print_val(stdout, v, 1); putchar('\n'); }
    }
}

int main(int argc, char **argv) {
    init_builtins();
    if (argc < 2) return repl_main();
    Val *args = NIL;
    for (int i = argc - 1; i >= 2; i--) args = cons(mkstr(argv[i]), args);
    env_define(global_env, intern("*args*"), args);
    char *text = slurp(argv[1]);
    if (!text) { fprintf(stderr, "cannot read %s\n", argv[1]); return 2; }
    Reader r = { text };
    for (;;) { skip_ws(&r); if (!*r.p) break; eval(read_form(&r), global_env); }
    return 0;
}
