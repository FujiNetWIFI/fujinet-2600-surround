/* srengine.h -- the Go 2600 desktop's Stella core, driven one instruction at a
 * time on its own thread (inside one withStella job), for srprobe.
 *
 * A debugger stop costs about 28 ms (Stella saves its state and repaints), so
 * a probe built on breakpoints runs at a tenth of real time. This compares the
 * PC after every instruction instead, with nothing stopped: the same core, the
 * same frames, hundreds of times faster, and just as deterministic. */
#include "Cart.hxx"
#include "Console.hxx"
#include "Control.hxx"
#include "ControlLowLevel.hxx"
#include "CpuDebug.hxx"
#include "Debugger.hxx"
#include "DispatchResult.hxx"
#include "FrameBuffer.hxx"
#include "M6502.hxx"
#include "M6532.hxx"
#include "OSystem.hxx"
#include "RiotDebug.hxx"
#include "System.hxx"
#include "TIA.hxx"
#include "TIADebug.hxx"
#include "TIASurface.hxx"
#include "StellaHost.hxx"
extern "C" {
#include "a2600session.h"
}
#undef printf

StellaHost *a2600session_host(a2600session *s);

static OSystem *E;
static struct { int pc; unsigned long long cycles; int frame, line, cyc, last; } now_;

static uint8_t eng_peek(int a) { return E->debugger().peek((uInt16)a); }
static void eng_poke(int a, int v) { E->console().system().poke((uInt16)a, (uInt8)v); }
static void eng_ram(uint8_t *out) { for (int i = 0; i < 128; i++) out[i] = eng_peek(0x80 + i); }
static int eng_bank(void) { return eng_peek(0x1F0E); }

/* pace > 0: at least that many microseconds a frame (a live FujiNet is real time) */
static int eng_pace = 0;
/* every frame the TIA finishes, wherever the program is */
static int eng_hist[600], eng_odd[64][2], eng_nodd, eng_frames;
static int eng_run(const int *bp, int nbp)
{
    TIA &tia = E->console().tia();
    CpuDebug &cpu = E->debugger().cpuDebug();
    static struct timespec next;
    for (long guard = 0; guard < 60000000; guard++) {
        DispatchResult r;
        tia.update(r, 1);
        if (r.getStatus() == DispatchResult::Status::fatal) { fprintf(stderr, "fatal: %s\n", r.getMessage().c_str()); return -1; }
        if (tia.newFramePending()) {
            tia.renderToFrameBuffer();
            int ll = E->debugger().tiaDebug().scanlinesLastFrame();
            eng_frames++;
            if (ll >= 0 && ll < 600) eng_hist[ll]++;
            if (ll != 262 && eng_nodd < 64) { eng_odd[eng_nodd][0] = eng_frames; eng_odd[eng_nodd++][1] = ll; }
            if (E->console().cartridge().takePendingSwap()) E->console().cartridgeSwapped();
            if (eng_pace) {
                struct timespec t;
                clock_gettime(CLOCK_MONOTONIC, &t);
                long long d = (next.tv_sec - t.tv_sec) * 1000000000LL + next.tv_nsec - t.tv_nsec;
                /* a late frame is made up for, as a console's own clock would: dropping
                 * the time instead ran both consoles slow on a busy host, and the relay's
                 * records piled up in front of them */
                if (d > 0 && d < 100000000LL) clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
                else if (d > 0 || d < -500000000LL) next = t;
                next.tv_nsec += eng_pace * 1000L;
                if (next.tv_nsec >= 1000000000L) { next.tv_nsec -= 1000000000L; next.tv_sec++; }
            }
        }
        int pc = cpu.pc();
        for (int k = 0; k < nbp; k++)
            if ((pc & 0x1FFF) == (bp[k] & 0x1FFF)) {
                TIADebug &t = E->debugger().tiaDebug();
                now_.pc = bp[k];
                now_.cycles = E->console().system().cycles();
                now_.frame = t.frameCount(); now_.line = t.scanlines();
                now_.cyc = t.cyclesThisLine(); now_.last = t.scanlinesLastFrame();
                return bp[k];
            }
    }
    return -1;
}

/* in: bits 3-0 right left down up, bit 4 fire, all active low */
static void eng_joy(int port, int in)
{
    ControllerLowLevel j(port ? E->console().rightController() : E->console().leftController());
    j.setPin(Controller::DigitalPin::One, in & 1);
    j.setPin(Controller::DigitalPin::Two, in >> 1 & 1);
    j.setPin(Controller::DigitalPin::Three, in >> 2 & 1);
    j.setPin(Controller::DigitalPin::Four, in >> 3 & 1);
    j.setPin(Controller::DigitalPin::Six, in >> 4 & 1);
}

static int eng_picture(uint32_t *dst)
{
    TIA &tia = E->console().tia();
    TIASurface &surf = E->frameBuffer().tiaSurface();
    int w = (int)tia.width(), h = (int)tia.height();
    const uInt8 *src = tia.frameBuffer();
    if (h > A2600SESSION_FB_MAX_HEIGHT) h = A2600SESSION_FB_MAX_HEIGHT;
    for (int i = 0; i < w * h; i++) dst[i] = surf.mapIndexedPixel(src[i]);
    return h;
}
