/* srbot.h -- plays Surround from the 128 bytes of RAM: it looks at the board
 * and steers for room, so rounds last long enough to reach the top speed, and
 * with some noise, so games differ. Output is the wire's sense: bits 3-0 right
 * left down up and bit 4 fire, active low. */
static uint8_t *bt_col, *bt_mask;           /* the ROM's $F6E9 and $F711 */
static int bt_wrap(int v, int n) { return (v + n) % n; }
static int bt_busy(const uint8_t *ram, int x, int y)
{
    return ram[bt_col[x] - 0x80 + y] & bt_mask[x] ? 1 : 0;
}
static int bt_room(const uint8_t *ram, int x, int y, int limit)
{
    static const int dx[4] = { 0, 0, -1, 1 }, dy[4] = { -1, 1, 0, 0 };
    uint8_t seen[40][20] = { { 0 } };
    int q[800], h = 0, t = 0;
    x = bt_wrap(x, 40); y = bt_wrap(y, 20);
    if (bt_busy(ram, x, y)) return 0;
    q[t++] = x * 20 + y; seen[x][y] = 1;
    while (h < t && t < limit) {
        int cx = q[h] / 20, cy = q[h] % 20; h++;
        for (int k = 0; k < 4; k++) {
            int nx = bt_wrap(cx + dx[k], 40), ny = bt_wrap(cy + dy[k], 20);
            if (!seen[nx][ny] && !bt_busy(ram, nx, ny)) { seen[nx][ny] = 1; q[t++] = nx * 20 + ny; if (t >= 799) break; }
        }
    }
    return t;
}
/* noise: permille of a silly move */
static int bot(const uint8_t *ram, int p, int noise, uint32_t (*rnd)(void))
{
    static const int dx[4] = { 0, 0, -1, 1 }, dy[4] = { -1, 1, 0, 0 };
    int x = ram[0x6F + p], y = ram[0x6D + p], dir = ram[0x72 + p] >> 4, best = -1, bv = -1;
    if ((int)(rnd() % 1000) < noise) return (int)(rnd() & 0x1F);
    if (x > 39 || y > 19) return 0x1F;
    for (int k = 0; k < 4; k++) {
        /* dir and the wire share an order: up 1 down 2 left 4 right 8 */
        int nx = bt_wrap(x + dx[k], 40), ny = bt_wrap(y + dy[k], 20);
        int v = bt_room(ram, nx, ny, 260) * 8 + ((dir >> k & 1) ? 6 : 0) + (int)(rnd() % 4);
        if (bt_busy(ram, nx, ny)) v = 0;
        if (v > bv) { bv = v; best = k; }
    }
    return 0x1F & ~(1 << best);
}
