/* srmodes.h -- srprobe's modes. */
static int mode_stock(int draws)
{
    uint8_t ram[128], *in = NULL; int nin = 0, game = envi("GAME", 1), noise = envi("NOISE", 4), rounds = 0, lastfb = 0, fast = 0, over = 0;
    FILE *ro = getenv("RAMOUT") ? fopen(getenv("RAMOUT"), "wb") : NULL, *io = getenv("INOUT") ? fopen(getenv("INOUT"), "wb") : NULL;
    if (getenv("ININ")) { FILE *f = fopen(getenv("ININ"), "rb"); in = (uint8_t *)malloc(1 << 22); nin = (int)fread(in, 2, 1 << 21, f); fclose(f); }
    int snaps[32], ns = parse_list(getenv("SNAP"), snaps, 32, 10), sn = 0;
    int bank = getenv("BANK") ? atoi(getenv("BANK")) : -1;
    for (int i = 0; i < 40; i++) if (!next_draw(ram, bank)) return 1;
    for (int i = 0; i < eng_nodd; i++) printf("COLD %d lines at frame %d\n", eng_odd[i][1], eng_odd[i][0]);
    for (int g = 1; g < game; g++) {
        switches(1, 0); for (int i = 0; i < 4; i++) next_draw(ram, bank);
        switches(0, 0); for (int i = 0; i < 4; i++) next_draw(ram, bank);
    }
    printf("game %d: F9 %02X F1 %02X\n", game, R(0xF9), R(0xF1));
    /* what the computer's first moves come from: the frames since power-on, and
     * RAM as power-on left it: the board, and the cells it weighs directions in */
    if (getenv("SAMEFD")) {
        for (int a = 0x80; a < 0xE4; a++) eng_poke(a, 0);
        for (int a = 0xE9; a < 0xEC; a++) eng_poke(a, 0);
        eng_poke(0xF2, 0x80); eng_poke(0xF3, 0x40); eng_poke(0xFD, envi("SAMEFD", 0));
    }
    memset(eng_hist, 0, sizeof eng_hist); eng_nodd = 0; eng_frames = 0;
    for (int n = 0; n < draws; n++) {
        int st, fr;
        emit(ro, n, ram);
        if (sn < ns && n == snaps[sn]) { save_ppm(n); sn++; }
        if (in) { if (n >= nin) break; st = in[2 * n]; fr = in[2 * n + 1]; }
        else {
            static int a = 0x1F, b = 0x1F;
            if (!(n & 3)) { a = bot(ram, 0, noise, rnd); b = bot(ram, 1, noise, rnd); }
            st = (a & 15) << 4 | (b & 15); fr = (a & 16) << 3 | (b & 16) << 2 | (n != 0);
            if (R(0xF8) == 0x0F && ++over > 120) { over = 0; fr &= ~1; }
        }
        if (io) { uint8_t w[2] = { (uint8_t)st, (uint8_t)fr }; fwrite(w, 1, 2, io); }
        eng_joy(0, (st >> 4) | (fr >> 7 & 1) << 4); eng_joy(1, (st & 15) | (fr >> 6 & 1) << 4);
        switches(0, !(fr & 1));
        if (!next_draw(ram, bank)) { printf("TIMEOUT at draw %d\n", n); return 1; }
        if ((R(0xFB) & 0xC0) && !lastfb) rounds++;
        lastfb = R(0xFB) & 0xC0;
        if ((R(0xEC) & 15) == 3) fast++;
    }
    printf("STOCK game %d: %d crashes, score %02X-%02X, F8 %02X, %d draws at top speed\n", game, rounds, R(0xF6), R(0xF7), R(0xF8), fast);
    return 0;
}
/* bank 2's cells (src/srdefs.inc) */
enum { FLG = 0xE9, NB = 0xEA, STK = 0xEB, HASH = 0xF4, TCNT = 0xF5, NREC = 0xF9, NSTK = 0xFA, PEND = 0xFD,
       F_NRST = 1, F_STALL = 0x10, NB_NV = 8 };
static int mode_solo(int draws)
{
    static const int f1[12] = { 0xA0,0xB0,0xE0,0xF0,0xA1,0xE1,0xE5,0xA8,0xE8,0xA9,0xE9,0xED };
    uint8_t ram[128]; int game = envi("GAME", 1), noise = envi("NOISE", 4), stallp = envi("STALLP", 0), n = -1, recs = 0, stalls = 0, over = 0, crashes = 0, lastfb = 0, fast = 0, resets = 0, row = 0, longest = 0;
    FILE *ro = getenv("RAMOUT") ? fopen(getenv("RAMOUT"), "wb") : NULL, *io = getenv("INOUT") ? fopen(getenv("INOUT"), "wb") : NULL;
    int snaps[32], ns = parse_list(getenv("SNAP"), snaps, 32, 10), sn = 0;
    if (!next_draw(ram, 1)) return 1;
    eng_poke(0xF9, game - 1); eng_poke(0xF1, f1[game - 1]);
    memset(eng_hist, 0, sizeof eng_hist); eng_nodd = 0;
    while (n < draws) {
        eng_ram(ram);
        if (!(R(FLG) & F_STALL)) {
            n++;
            emit(ro, n, ram);
            if (sn < ns && n == snaps[sn]) { save_ppm(n); sn++; }
            /* what the logic before this draw ran on */
            uint8_t w[2] = { R(STK), (uint8_t)((R(FLG) & 0x80) | (R(NB) & 0x80) >> 1 | (R(FLG) & 1)) };
            if (io) fwrite(w, 1, 2, io);
            if ((R(0xFB) & 0xC0) && !lastfb) crashes++;
            lastfb = R(0xFB) & 0xC0;
            if ((R(0xEC) & 15) == 3) fast++;
            row = 0;
        } else { stalls++; if (++row > longest) longest = row; if (row == 255) printf("255 stalls in a row after draw %d: the ROM gives the match up\n", n); }
        /* never so long that the ROM gives the match up, at 255 */
        if (!(R(NB) & NB_NV) && ((int)(srnd() % 1000) >= stallp || row > 200)) {
            int a = bot(ram, 0, noise, rnd), b = bot(ram, 1, noise, rnd), rst = recs == 0;
            if (R(0xF8) == 0x0F && ++over > 30) { over = 0; rst = 1; resets++; }
            eng_poke(NREC, (R(NREC) & 15) | (a & 16) << 3 | (b & 16) << 2 | (rst ? 0 : 0x20) | 0x10);
            eng_poke(NSTK, (a & 15) << 4 | (b & 15));
            eng_poke(NB, R(NB) | NB_NV);
            recs++;
        }
        if (!next_draw(ram, 1)) { printf("TIMEOUT at draw %d\n", n); return 1; }
    }
    printf("SOLO game %d: %d records, %d draws, %d stalls, %d crashes, %d rematches, %d draws at top speed, longest stall %d\n", game, recs, n, stalls, crashes, resets, fast, longest);
    return 0;
}
/* ---- play: one console of a live match, its FujiNet in-process and in real
 * time, every frame seen. Env, beside main's:
 *   ROLE=0|1        which player the bot is      GAME=1,3,5-12  the host's pick
 *   PICKPC, KPC     bank 0's pick loop and frame clock; LAGPC, see CARTLAG
 *   CORRUPT=n:a:v   set a cell before draw n (a desync on purpose)
 *   QUITAT=n        vanish at draw n             KEYS=f:what,..  at screen
 *   REMATCH=1       RESET 100 draws after a game is won     frame f: fire reset
 *   HOLD=n          the bot holds a stick at least that many draws (5)
 *   TOPSPEED=1      every round at the top speed almost from its start (both
 *                   consoles must be given it: the same change on the same draw)
 *   TOTEN=n         at draw n make the left score 9, so a game ends soon */
static int mode_play(int frames)
{
    uint8_t ram[128]; int role = envi("ROLE", 0), want = envi("GAME", 1) - 1, noise = envi("NOISE", 4);
    int quitat = envi("QUITAT", -1), rematch = envi("REMATCH", 0), toten = envi("TOTEN", -1), topspeed = envi("TOPSPEED", 0);
    FILE *ro = getenv("RAMOUT") ? fopen(getenv("RAMOUT"), "wb") : NULL;
    /* CARTLAG=us: a real cartridge answers milliseconds after the commit, the
     * emulated one at once: until then bank 2's compare sees the other parity. */
    int bps[5] = { 0x1005, (int)strtol(getenv("KPC"), NULL, 16), (int)strtol(getenv("PICKPC"), NULL, 16), -1, -1 }, nb = 3;
    unsigned long long lag = envi("CARTLAG", 0) * 1.193182, launched = 0;
    if (lag) { sscanf(getenv("LAGPC"), "%x,%x", &bps[3], &bps[4]); nb = 5; }
    int cf = -1, ca = 0, cv = 0; if (getenv("CORRUPT")) sscanf(getenv("CORRUPT"), "%d:%x:%x", &cf, &ca, &cv);
    int snaps[32], ns = parse_list(getenv("SNAP"), snaps, 32, 10), sn = 0; char *keys = getenv("KEYS");
    int f = 0, n = -1, lastb = -1, picking = 0, pf = 0, local = 0, after = 0, stalls = 0, events = 0, cur = 0, most = 0, start = 0, crashes = 0, lastfb = 0, fast = 0, over = 0, wins = 0, lepoch = -1, repairs = 0, oddn = 0;
    struct { int v, f, n; } q[64]; int qh = 0, qn = 0, pin = 0x1F, lastown = -1;
    int lat[2][256] = { { 0 } }, nl[2] = { 0, 0 };
    while (f < frames) {
        int pc = eng_run(bps, nb), bank = eng_bank();
        if (pc < 0) { printf("TIMEOUT at frame %d\n", f); break; }
        if (lag && bank == 2 && pc == bps[4]) { launched = now_.cycles; continue; }
        if (lag && bank == 2 && pc == bps[3]) {
            if (now_.cycles - launched < lag) E->debugger().cpuDebug().setA(eng_peek(NB) & 4 ? 0 : 1);
            continue;
        }
        if (pc == bps[2]) { if (bank == 0) picking = 1; continue; }
        if (!(pc == bps[0] && (bank == 1 || bank == 3)) && !(pc == bps[1] && bank == 0)) continue;
        f++;
        eng_ram(ram);
        for (; oddn < eng_nodd; oddn++) printf("ODD %d lines, by frame %d (draw %d), bank %d after bank %d\n", eng_odd[oddn][1], f, n, bank, lastb);
        if (bank != lastb) printf("bank %d at frame %d (SERR %d)\n", bank, f, R(0xCE));
        if (sn < ns && f >= snaps[sn]) { save_ppm(snaps[sn]); sn++; }
        lastb = bank;
        while (keys && *keys) {
            char *p; int kf = (int)strtol(keys, &p, 10);
            if (f < kf) break;
            if (f < kf + 12) { if (p[1] == 'f') eng_joy(0, 0x0F); else switches(0, 1); break; }
            eng_joy(0, 0x1F); switches(0, 0);
            keys = strchr(p, ','); if (keys) keys++;
        }
        if (bank == 3) { if (!local++) printf("LOCAL PLAY at frame %d: F8 %02X F9 %02X F1 %02X\n", f, R(0xF8), R(0xF9), R(0xF1)); if (local > 200) break; continue; }
        if (bank == 0) {
            if (n >= 0 && !getenv("KEYS") && ++after > 240) break;
            if (picking && !role && n < 0) {       /* choose, then start */
                int ph = pf++ % 24;
                if (pf > envi("PICKWAIT", 0)) {
                    if (R(0xD1) != want) switches(ph < 8, 0);
                    else { switches(0, 0); eng_joy(0, ph >= 12 && ph < 20 ? 0x0F : 0x1F); }
                }
            }
            continue;
        }
        if (n < 0) { eng_joy(0, 0x1F); switches(0, 0); }
        if (R(FLG) & F_STALL) {
            if (n < 1) start++; else { stalls++; if (!cur++) events++; if (cur > most) most = cur; }
            continue;
        }
        if (cur > 12) printf("%d stall frames before draw %d\n", cur, n + 1);
        cur = 0;
        n++;
        if (n == cf) { eng_poke(ca, cv); R(ca) = (uint8_t)cv; printf("CORRUPT $%02X at draw %d\n", ca, n); }
        if (n == toten) { eng_poke(0xF6, 9); R(0xF6) = 9; }
        if (topspeed && n > 60 && R(0xF8) == 0xFF && (R(0xEC) & 15) > 3) { int v = (R(0xEC) & 0xF0) | 3; eng_poke(0xEC, v); R(0xEC) = v; }
        if (n == quitat) { printf("QUIT at draw %d\n", n); return 0; }
        emit(ro, n, ram);
        if (lepoch >= 0 && (R(0xF1) & 2) != lepoch) { repairs++; printf("REPAIRED by draw %d\n", n); }
        lepoch = R(0xF1) & 2;
        if ((R(0xFB) & 0xC0) && !lastfb) crashes++;
        lastfb = R(0xFB) & 0xC0;
        int top = (R(0xEC) & 15) == 3; fast += top;
        /* the input delay: from the pins to the cell the game steers by */
        int own = role ? R(STK) & 15 : R(STK) >> 4;
        if (own != lastown) {
            for (int k = 0; k < qn; k++) if (q[(qh + k) & 63].v == own) {
                int d = f - q[(qh + k) & 63].f; if (d < 256) { lat[top][d]++; nl[top]++; }
                qh = (qh + k + 1) & 63; qn -= k + 1; break;
            }
            lastown = own;
        }
        /* a stick held for less than a tick may never be seen, and would spoil the
         * pairing above: no hand is that quick either */
        static int in = 0x1F, held = 0;
        if (++held >= envi("HOLD", 5)) { int v = bot(ram, role, noise, rnd); if (v != in) held = 0; in = v; }
        if (in != pin) { eng_joy(0, in); if ((in & 15) != (pin & 15) && qn < 64) { int k = (qh + qn++) & 63; q[k].v = in & 15; q[k].f = f; } pin = in; }
        if (R(0xF8) == 0x0F) {
            if (!over++) { wins++; printf("GAME OVER %02X-%02X at draw %d\n", R(0xF6), R(0xF7), n); }
            if (rematch && over == 100) { switches(0, 1); printf("RESET pressed at draw %d\n", n); }
        } else if (over) { printf("REMATCH: playing again at draw %d\n", n); over = 0; switches(0, 0); }
    }
    printf("DELAY");
    for (int t = 0; t < 2; t++) { int c = 0, med = 0, p95 = 0; for (int d = 0; d < 256; d++) { c += lat[t][d]; if (!med && c * 2 >= nl[t]) med = d; if (!p95 && c * 20 >= nl[t] * 19) p95 = d; }
        printf(" | %s: %d changes, median %d frames (%d ms), 95%% %d", t ? "top speed" : "below it", nl[t], med, med * 1000 / 60, p95); }
    printf("\nSUMMARY role %d: %d draws, stalls %d in %d pauses (most %d), start %d | %d crashes, %d won, score %02X-%02X, %d draws at top speed | %d repairs\n",
           role, n + 1, stalls, events, most, start, crashes, wins, R(0xF6), R(0xF7), fast, repairs);
    if (ro) fclose(ro);
    return 0;
}
