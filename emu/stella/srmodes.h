/* srmodes.h -- srprobe's modes. */
static int mode_stock(int draws)
{
    uint8_t ram[128], *in = NULL; int nin = 0, game = envi("GAME", 1), noise = envi("NOISE", 4), rounds = 0, lastfb = 0, fast = 0, over = 0;
    FILE *ro = getenv("RAMOUT") ? fopen(getenv("RAMOUT"), "wb") : NULL, *io = getenv("INOUT") ? fopen(getenv("INOUT"), "wb") : NULL;
    if (getenv("ININ")) { FILE *f = fopen(getenv("ININ"), "rb"); in = (uint8_t *)malloc(1 << 22); nin = (int)fread(in, 2, 1 << 21, f); fclose(f); }
    int snaps[32], ns = parse_list(getenv("SNAP"), snaps, 32, 10), sn = 0;
    int bank = getenv("BANK") ? atoi(getenv("BANK")) : -1;
    for (int i = 0; i < 40; i++) if (!next_draw(ram, bank)) return 1;
    for (int g = 1; g < game; g++) {
        switches(1, 0); for (int i = 0; i < 4; i++) next_draw(ram, bank);
        switches(0, 0); for (int i = 0; i < 4; i++) next_draw(ram, bank);
    }
    printf("game %d: F9 %02X F1 %02X\n", game, R(0xF9), R(0xF1));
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
    uint8_t ram[128]; int game = envi("GAME", 1), noise = envi("NOISE", 4), stallp = envi("STALLP", 0), n = -1, recs = 0, stalls = 0, over = 0, crashes = 0, lastfb = 0, fast = 0, resets = 0;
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
        } else stalls++;
        if (!(R(NB) & NB_NV) && (int)(srnd() % 1000) >= stallp) {
            int a = bot(ram, 0, noise, rnd), b = bot(ram, 1, noise, rnd), rst = recs == 0;
            if (R(0xF8) == 0x0F && ++over > 30) { over = 0; rst = 1; resets++; }
            eng_poke(NREC, (R(NREC) & 15) | (a & 16) << 3 | (b & 16) << 2 | (rst ? 0 : 0x20) | 0x10);
            eng_poke(NSTK, (a & 15) << 4 | (b & 15));
            eng_poke(NB, R(NB) | NB_NV);
            recs++;
        }
        if (!next_draw(ram, 1)) { printf("TIMEOUT at draw %d\n", n); return 1; }
    }
    printf("SOLO game %d: %d records, %d draws, %d stalls, %d crashes, %d rematches, %d draws at top speed\n", game, recs, n, stalls, crashes, resets, fast);
    return 0;
}
static int mode_play(int) { return 1; }
