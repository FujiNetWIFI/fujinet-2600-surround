/* srprobe -- Surround on the Go 2600 desktop's Stella core, an instruction at a
 * time (srengine.h), so every frame is seen and a run is a function of the ROM
 * and its inputs alone.
 *
 * usage: srprobe OUTDIR ROM DRAWS [LIBFUJINET RUNTIME]
 *
 * The clock is one DRAW: the kernel's first line, $x005, reached once a frame.
 *
 * MODE=stock  the 1977 cartridge. GAME=1..14 is picked with SELECT, then RESET.
 *     A bot plays both sides, or ININ replays a log. With STARTRAM the run
 *     starts from another run's first RAM. INOUT logs the inputs, two bytes a
 *     draw: sticks (as SWCHA), then fires in bits 7, 6 and RESET in bit 0.
 * MODE=solo   the harness build (./build.sh solo): the network replaced by this
 *     program, which writes each next record into bank 2's cells. STALLP=
 *     permille withholds them. INOUT logs what each logic frame ran on, so the
 *     same log can be played into stock.
 * MODE=play   one console of a live match, its FujiNet in-process.
 *
 * RAMOUT: per draw, int n, 128 bytes of RAM, uint32 hash of the picture.
 * Env: SEED NOISE SNAP=n,.. PROBES=hex,.. (with PBANK) timing at more PCs
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <stdint.h>
#include <unistd.h>

#include "srengine.h"

static FILE *lg;
#define printf(...) (fprintf(lg ? lg : stdout, __VA_ARGS__), fflush(lg ? lg : stdout))
static uint32_t rng = 1, srng = 777;
static uint32_t rnd(void) { rng = rng * 1103515245u + 12345u; return rng >> 8; }
static uint32_t srnd(void) { srng = srng * 1103515245u + 12345u; return srng >> 8; }
#include "srbot.h"

#define R(a) ram[(a) - 0x80]
static const char *outd;
static uint32_t fb[A2600SESSION_FB_WIDTH * A2600SESSION_FB_MAX_HEIGHT];
static int envi(const char *n, int d) { const char *e = getenv(n); return e && *e ? atoi(e) : d; }
static int parse_list(const char *e, int *out, int max, int base)
{
    int n = 0; char *q;
    while (e && *e && n < max) { out[n++] = (int)strtol(e, &q, base); if (*q != ',') break; e = q + 1; }
    return n;
}
static void save_ppm(int frame)
{
    char path[1024]; int h = eng_picture(fb);
    snprintf(path, sizeof path, "%s/f%05d.ppm", outd, frame);
    FILE *f = fopen(path, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", A2600SESSION_FB_WIDTH, h);
    for (int i = 0; i < A2600SESSION_FB_WIDTH * h; i++) {
        uint8_t px[3] = { (uint8_t)(fb[i] >> 16), (uint8_t)(fb[i] >> 8), (uint8_t)fb[i] };
        fwrite(px, 1, 3, f);
    }
    fclose(f);
}
static uint32_t pichash(void)
{
    TIA &tia = E->console().tia();
    const uInt8 *s = tia.frameBuffer(); size_t n = tia.width() * tia.height();
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < n; i++) h = (h ^ s[i]) * 16777619u;
    return h;
}
static void emit(FILE *o, int n, const uint8_t *ram)
{
    uint32_t h = pichash();
    if (o) { fwrite(&n, 4, 1, o); fwrite(ram, 1, 128, o); fwrite(&h, 4, 1, o); }
}

static int probes[8], nprobe, pbank = -1;
static struct { long long lo, hi; int tmin, over, seen, lmin, lmax; } ps[8];
static unsigned long long drawat;

/* run to the next draw of a game bank, timing the probes on the way */
static int next_draw(uint8_t *ram, int bank)
{
    int bps[9] = { 0x1005 };
    for (int k = 0; k < nprobe; k++) { bps[k + 1] = probes[k]; ps[k].seen = 0; }
    for (;;) {
        int pc = eng_run(bps, nprobe + 1);
        if (pc < 0) return 0;
        if ((pc & 0x1FFF) == 0x1005) {
            if (bank >= 0 && eng_bank() != bank) continue;
            eng_ram(ram); drawat = now_.cycles; return 1;
        }
        if (pbank >= 0 && eng_bank() != pbank) continue;
        for (int k = 0; k < nprobe; k++) if (pc == probes[k] && !ps[k].seen++) {
            long long c = (long long)(now_.cycles - drawat);
            int over = E->debugger().riotDebug().timint() & 0x80, t = E->debugger().riotDebug().intim();
            if (c < ps[k].lo) ps[k].lo = c;
            if (c > ps[k].hi) ps[k].hi = c;
            if (now_.line < ps[k].lmin) ps[k].lmin = now_.line;
            if (now_.line > ps[k].lmax) ps[k].lmax = now_.line;
            if (over) ps[k].over++; else if (t < ps[k].tmin) ps[k].tmin = t;
        }
    }
}

static void switches(int sel, int rst) { E->debugger().riotDebug().select(!sel); E->debugger().riotDebug().reset(!rst); }

#include "srmodes.h"

int main(int argc, char **argv)
{
    char cfg[1024], data[1024];
    a2600session_paths p; a2600session_start_opts o; a2600session *s;
    if (argc < 4) { fprintf(stderr, "usage: srprobe OUTDIR ROM DRAWS [LIBFUJINET RUNTIME]\n"); return 2; }
    outd = argv[1];
    if (argc > 5) { char lp[1024]; snprintf(lp, sizeof lp, "%s/probe.log", outd); lg = fopen(lp, "w"); }
    rng = (uint32_t)envi("SEED", 1); srng = rng * 77 + 5;
    nprobe = parse_list(getenv("PROBES"), probes, 8, 16); pbank = envi("PBANK", -1);
    for (int k = 0; k < 8; k++) ps[k].lo = 1LL << 40, ps[k].hi = -1, ps[k].tmin = 999, ps[k].lmin = 999, ps[k].lmax = -1;
    { FILE *f = fopen(getenv("DUMP") ? getenv("DUMP") : "rom/surround.a26", "rb"); static uint8_t rom[2048];
      if (!f || fread(rom, 1, 2048, f) != 2048) { fprintf(stderr, "no dump\n"); return 1; }
      fclose(f); bt_col = rom + 0x6E9; bt_mask = rom + 0x711; }
    snprintf(cfg, sizeof cfg, "%s/cfg", outd); snprintf(data, sizeof data, "%s/data", outd);
    memset(&p, 0, sizeof p); p.config_dir = cfg; p.data_dir = data;
    if (argc > 5) { p.fujinet_lib = argv[4]; p.fujinet_runtime_src = argv[5]; }
    s = a2600session_new(&p);
    a2600session_default_opts(s, &o);
    o.cart_path = argv[2]; o.tv_format = A2600_TV_NTSC; o.enable_audio = 0; o.enable_gamepad = 0;
    o.enable_fujinet = argc > 5; o.external_fujinet = 0;
    if (a2600session_start(s, &o) != 0) { printf("start: %s\n", a2600session_last_error(s)); return 1; }
    if (argc > 5) eng_pace = 16688;
    int rc = 0;
    a2600session_host(s)->withStella([&](OSystem &os) {
        E = &os;
        E->debugger().riotDebug().diffP0(false); E->debugger().riotDebug().diffP1(false);
        const char *m = getenv("MODE") ? getenv("MODE") : "stock";
        if (strcmp(m, "play")) E->console().system().reset();
        rc = !strcmp(m, "play") ? mode_play(atoi(argv[3])) : !strcmp(m, "solo") ? mode_solo(atoi(argv[3])) : mode_stock(atoi(argv[3]));
        for (int k = 0; k < nprobe; k++) printf("PROBE %04X: %lld..%lld cycles after the draw, lines %d..%d, least INTIM %d, %d past the timer\n",
            probes[k], ps[k].lo, ps[k].hi, ps[k].lmin, ps[k].lmax, ps[k].tmin, ps[k].over);
        printf("FRAMES:"); for (int i = 0; i < 600; i++) if (eng_hist[i]) printf(" %d:x%d", i, eng_hist[i]); printf("\n");
        for (int i = 0; i < eng_nodd && i < 20; i++) printf("ODD %d lines at frame %d\n", eng_odd[i][1], eng_odd[i][0]);
        fflush(NULL); return 0;
    });
    fflush(NULL); _exit(rc);
}
