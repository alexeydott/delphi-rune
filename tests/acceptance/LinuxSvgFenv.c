/* Native consumer regression: release-mode SIMD in the pinned SVG backend
 * uses IEEE masked exceptions even for a normal 24x24 viewBox. Run only on
 * native Linux x86-64, as a subprocess (the old ELF terminates on SIGFPE).
 * Does not synthesize signals, install handlers, or alter the parent process. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fenv.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <xmmintrin.h>

typedef void (*event_fn)(void *, const char *, const char *, const char *);
typedef void *(*create_fn)(event_fn, void *);
typedef int32_t (*destroy_fn)(void *);
typedef int (*tree_fn)(void *, const char *);
typedef int (*ribbon_fn)(void *, const char *, const char *);
typedef int (*press_fn)(void *, const char *);

struct fp_state { uint16_t cw, sw; uint32_t mxcsr; };

static struct fp_state fp_state(void) {
    struct fp_state a;
    __asm__ volatile ("fnstcw %0" : "=m"(a.cw));
    __asm__ volatile ("fnstsw %0" : "=m"(a.sw));
    a.mxcsr = _mm_getcsr();
    return a;
}

static int same(struct fp_state a, struct fp_state b) {
    return a.cw == b.cw && a.sw == b.sw && a.mxcsr == b.mxcsr;
}

static int custom_fp(void) {
    /* Pre-existing sticky bits are masked individually; INVALID, DIVBYZERO
     * and OVERFLOW trap just as in an unmodified FPC application. Deliberately
     * use different x87 and SSE rounding and flags: a mask-only save cannot pass. */
    if (fedisableexcept(FE_ALL_EXCEPT) < 0 || feclearexcept(FE_ALL_EXCEPT) ||
        fesetround(FE_DOWNWARD) || feraiseexcept(FE_INEXACT) ||
        feenableexcept(FE_INVALID | FE_DIVBYZERO | FE_OVERFLOW) < 0) return 0;
    uint32_t csr = _mm_getcsr();
    csr &= ~(_MM_ROUND_MASK | 0x3fU);
    _mm_setcsr(csr | _MM_ROUND_UP | _MM_FLUSH_ZERO_ON | _MM_EXCEPT_UNDERFLOW);
    struct fp_state a = fp_state();
    return (a.sw & FE_INEXACT) && (a.mxcsr & _MM_EXCEPT_UNDERFLOW) &&
        (a.cw & (FE_INVALID | FE_DIVBYZERO | FE_OVERFLOW)) == 0;
}

static int expect(const char *op, int got, int wanted, struct fp_state before) {
    struct fp_state after = fp_state();
    if (got == wanted && same(before, after)) return 1;
    fprintf(stderr, "%s: result %d (want %d); x87 cw/sw %04x/%04x -> %04x/%04x; "
                    "MXCSR %08x -> %08x\n", op, got, wanted, before.cw, before.sw,
            after.cw, after.sw, before.mxcsr, after.mxcsr);
    return 0;
}

#define SVG "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>" \
            "<path fill='#22B8CF' d='M12 1L23 12L12 23L1 12Z'/></svg>"
#define XML_SVG "&lt;svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'&gt;" \
                "&lt;path d='M2 2L22 2L22 22Z'/&gt;&lt;/svg&gt;"
#define TREE_BEGIN "{\"kind\":\"form\",\"name\":\"Form\",\"w\":120,\"h\":80,\"children\":[" \
                   "{\"kind\":\"ribbon\",\"name\":\"R\",\"w\":100,\"h\":40}," \
                   "{\"kind\":\"button\",\"name\":\"Click\",\"w\":20,\"h\":20}," \
                   "{\"kind\":\"svg\",\"name\":\"S\",\"w\":48,\"h\":48,\"event_graphics\":{\"svg\":\""
#define TREE_END "\"}}]}"
#define RIBBON "<customUI><ribbon><tabs><tab id='h'><group id='g'><button id='b' imageSvg=\"" XML_SVG \
               "\"/></group></tab></tabs></ribbon></customUI>"
#define PATCH "{\"controls\":[{\"id\":\"b\",\"icon\":{\"kind\":\"svg\",\"svg\":\"" SVG "\"}}]}"

struct observer { struct fp_state want; int called, valid; };
static void on_event(void *context, const char *name, const char *kind, const char *payload) {
    struct observer *o = context;
    o->valid = same(o->want, fp_state()) && !strcmp(name, "Click") && !strcmp(kind, "press");
    o->called++;
    (void)payload;
}

int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "expected path to librune_bridge.so\n"); return 2; }
    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) { fprintf(stderr, "%s\n", dlerror()); return 2; }
    create_fn create = (create_fn)dlsym(lib, "rune_host_create");
    destroy_fn destroy = (destroy_fn)dlsym(lib, "rune_host_destroy");
    tree_fn tree = (tree_fn)dlsym(lib, "rune_bridge_load_tree");
    ribbon_fn load = (ribbon_fn)dlsym(lib, "rune_bridge_ribbon_load_v1");
    ribbon_fn patch = (ribbon_fn)dlsym(lib, "rune_bridge_ribbon_patch_v1");
    press_fn press = (press_fn)dlsym(lib, "rune_bridge_press");
    if (!create || !destroy || !tree || !load || !patch || !press) return 2;
    fenv_t original;
    if (fegetenv(&original) || !custom_fp()) { fprintf(stderr, "cannot set test FP environment\n"); return 2; }
    struct observer obs = {0};
    /* The FIFO worker inherits this thread's traps at creation. */
    void *h = create(on_event, &obs);
    if (!h || !custom_fp()) return 2;
    struct fp_state before = fp_state();
    int ok = expect("ordinary SVG", tree(h, TREE_BEGIN SVG TREE_END), 0, before) &&
             expect("Ribbon XML SVG", load(h, "R", RIBBON), 0, before) &&
             expect("FIFO patch with a different SVG", patch(h, "R", PATCH), 0, before) &&
             expect("malformed SVG rollback", tree(h, TREE_BEGIN "not XML" TREE_END), -3, before);
    obs.want = before;
    ok = ok && expect("Delphi-style callback", press(h, "Click"), 0, before) && obs.called == 1 && obs.valid;
    int consumed = destroy(h) == 0;
    if (fesetenv(&original)) return 2;
    if (!consumed) return 1;
    dlclose(lib);
    if (!ok) return 1;
    puts("PASS SVG FP boundary: raw tree, Ribbon import, inherited-traps FIFO patch, rejected SVG, callback; x87 and MXCSR retained.");
    return 0;
}
