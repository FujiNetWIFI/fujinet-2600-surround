#!/usr/bin/env python3
"""sr_relay_server.py -- the relay for networked Atari 2600 Surround.

Port 9608. THE RELAY IS THE METRONOME, as Basketball's is: every tick (four
frames) it sends BOTH consoles the same two-byte record, and both run that tick
on exactly those inputs. Determinism is that both read the same stream.

  * A console sends its own input only when it CHANGES, and every eighth tick
    regardless, with a hash of its match so far.
  * A record is built from each player's next queued change -- one a tick, in
    order, so a quick tap still gets its tick -- or, with none waiting, from
    that player's latest input, held. A late uplink never stalls the other
    console: its stick just keeps doing what it was doing.
  * What a console waits on is only its OWN downlink. The relay keeps D records
    in flight as a jitter buffer: one more the moment a console reports a
    stall, one fewer after a quiet run, whose length doubles whenever lowering
    D cost a stall. It never goes below two: with one in
    flight a console has a single tick to fetch the next, and every link tried,
    a LAN's too, soon missed one (tools/sr_sim.py --dmin 1). A round trip never stalls anybody; it is input delay.

    frame := len(1) type(1) payload(len-1)     (console -> relay, always)

    C->S  $01 HELLO   ver(1)=1, tv(1) 0=NTSC, name(0-8)
    S->C  $05 START   role(1) 0=left, the host; opp(8)       -- 11 bytes, framed
    C->S  $08 PICK    game(1) 0-11, go(1)                    (the host)
    C->S  $06 INPUT   stamp(1) wire(1) hash(1) status(1)
    C->S  $07 SNAP    left score(1) right score(1)           (the host, a repair)

After START the relay sends only two-byte records, unframed:
    [f0 f1 nreset 1 0000][SWCHA]    a tick: fires and RESET 1 = up; both sticks
    [code<<5][arg]                  bit 4 clear, a CONTROL:
        1 LEFT   the opponent has gone
        2 SYNC   a repair: freeze here. arg 1: you are the host, send SNAP
        3 SC0    the left score      4 SC1    the right score
        5 GO     play the round again from its start, on those scores
        6 PICK   before the match: the game the host is on; bit 7, begin

The host is whoever waited. It picks the game on its screen; the guest sees the
choice. A PICK with go = 1 is echoed to both consoles, and the stream starts
--start-delay later with a record that presses RESET.

A wire byte: bit 7 fire (1 = up), bit 6 1, bits 5-2 the stick (right left down
up, 1 = not pushed), bit 1 the EPOCH, bit 0 RESET (0 = pressed; a console only
sends it once somebody has ten). One RESET record a press.

The epoch flips at every GO. A repair sets both consoles' ticks back to 0, and
an INPUT sent before it carries a hash of the match that was given up: the
epoch is how those are told from the new ones.

INPUT's status byte: bits 0-2 records the console knows are waiting for it, bit
5 it stalled since its last INPUT.

A console that has said nothing for six seconds is gone, whatever its socket
says, and the other is told.

Usage: sr_relay_server.py [--port 9608] [--dmin 2] [--dmax 8] [--d0 2]
       [--lobby-url ...]
"""

import argparse
import collections
import json
import random
import selectors
import signal
import socket
import string
import sys
import threading
import time
import urllib.request

T_HELLO, T_START, T_INPUT, T_SNAP, T_PICK = 0x01, 0x05, 0x06, 0x07, 0x08
WC_LEFT, WC_SYNC, WC_SC0, WC_SC1, WC_GO, WC_PICK = 1, 2, 3, 4, 5, 6
GAMES = (0, 2, 4, 5, 6, 7, 8, 9, 10, 11)    # 2 and 4 are played against the computer
PROTO = 1
TV_NTSC = 0
IDLE = 0xFF
RST = 0x01
EPOCH = 0x02

# The NTSC 2600's frame: 262 lines of 228 colour clocks at 3.579545 MHz, and a
# tick is four frames. The relay's clock has to run at the CONSOLES' rate; the
# pacing below absorbs the crystals' few tens of ppm.
TICK = 4 * 262 * 228 / 3579545.0        # 66.754 ms

MAX_TX_BACKLOG = 64 * 1024
MAX_CLIENTS = 64
MAX_CONNECTIONS_PER_IP = 8
HELLO_TIMEOUT = 60.0
SNAP_TIMEOUT = 5.0
SILENCE = 6.0                       # a console says something twice a second
GRACE = 2.0                 # seconds after a start or a repair
STATS_INTERVAL = 60.0
NAME_OK = set(string.ascii_uppercase + string.digits)


def frame(ftype, payload=b""):
    body = bytes([ftype]) + payload
    return bytes([len(body)]) + body


def record(code, arg=0):
    return bytes([code << 5, arg])


def log(fmt, *a):
    print(("%s " % time.strftime("%H:%M:%S")) + (fmt % a if a else fmt), flush=True)


def clean_name(raw):
    """Upper case, A-Z0-9 only, 2-8 characters, or PLAYER. A FujiNet's
    username is whatever its owner typed; the relay is lenient, because a
    console turned away at the door for a lower-case letter is a console that
    plays alone and never knows why."""
    s = "".join(ch for ch in raw.decode("ascii", "replace").upper() if ch in NAME_OK)[:8]
    return s if len(s) >= 2 else "PLAYER"


class Client:
    def __init__(self, sock, addr):
        self.sock = sock
        self.addr = addr
        self.rx = bytearray()
        self.tx = bytearray()
        self.name = None
        self.match = None
        self.side = None
        self.born = time.monotonic()

    def send(self, data):
        self.tx += data


class Side:
    """One player's half of a match."""

    def __init__(self, client):
        self.c = client
        self.queue = collections.deque()    # changes not yet in a record
        self.held = IDLE                    # the latest input in a record
        self.last_sent = IDLE               # the latest input received
        self.crc = {}                       # absolute stamp -> checksum
        self.heard = 0.0                    # when it last said anything
        self.lap = 0
        self.last_stamp = None
        self.stalls = 0
        self.backlog = None

    def stamp_abs(self, s6):
        """Stamps are six bits and wrap every 64 ticks (4.3 s). Pair them by
        lap, reconstructed from the stream: a stamp that jumps back by more
        than half the range is a wrap."""
        if self.last_stamp is not None:
            d = (s6 - self.last_stamp) & 0x3F
            if d < 32 and s6 < self.last_stamp:
                self.lap += 1
        self.last_stamp = s6
        return self.lap * 64 + s6


class Match:
    def __init__(self, server, host, guest, now):
        self.srv = server
        a = server.args
        self.sides = [Side(host), Side(guest)]
        host.match = guest.match = self
        host.side, guest.side = 0, 1
        self.d = a.d0                       # records kept in flight
        self.m = 0                          # the next record's index
        self.next_emit = now
        self.quiet_since = now              # the last stall, or the last move of D
        self.window = a.lower_after         # quiet needed before D comes down
        self.lowered_at = None
        self.repair = None                  # None, or (stage, deadline)
        # A console's first record takes a STATUS and a READ to fetch, so every
        # match opens with a stall of a few frames. It says nothing about the
        # link and must not raise D: GRACE after the start.
        self.stats = collections.Counter()
        self.dlog = []
        self.epoch = 0
        self.game = 0
        self.picking = True
        self.started = False
        self.next_emit = now + a.pick_timeout
        self.grace_until = self.next_emit + GRACE
        for me, them in ((host, guest), (guest, host)):
            me.send(frame(T_START, bytes([me.side]) + them.name.encode().ljust(8, b"\0")))
        log("match: %s (left) vs %s (right)", host.name, guest.name)

    # ------------------------------------------------------------- the pick
    def on_pick(self, side, p, now):
        if not self.picking or side != 0 or len(p) != 2 or p[0] not in GAMES:
            return
        self.game = p[0]
        if p[1]:
            self.go(now)
        else:
            self.next_emit = now + self.srv.args.pick_timeout
            self.sides[1].c.send(record(WC_PICK, self.game))

    def go(self, now):
        self.picking = False
        self.control(WC_PICK, self.game | 0x80)
        self.next_emit = now + self.srv.args.start_delay
        self.grace_until = self.next_emit + GRACE
        log("%s vs %s: game %d, D %d", self.sides[0].c.name, self.sides[1].c.name,
            self.game + 1, self.d)

    def begin(self, now):
        self.started = True
        for s in self.sides:
            s.heard = now
        self.emit(force_reset=True)
        for _ in range(self.d - 1):
            self.emit()
        self.next_emit = now + TICK
        self.grace_until = now + GRACE

    # ------------------------------------------------------------ emitting
    def emit(self, force_reset=False):
        rst = force_reset
        for s in self.sides:
            if s.queue:
                w = s.queue.popleft()
                rst = rst or bool(s.held & RST and not w & RST)     # once a press
                s.held = w
        w0, w1 = self.sides[0].held, self.sides[1].held
        rec = bytes([w0 & 0x80 | (w1 & 0x80) >> 1 | (0 if rst else 0x20) | 0x10,
                     (w0 & 0x3C) << 2 | (w1 & 0x3C) >> 2])
        for s in self.sides:
            s.c.send(rec)
        self.m += 1
        self.stats["records"] += 1

    def control(self, code, arg0=0, arg1=None):
        self.sides[0].c.send(record(code, arg0))
        self.sides[1].c.send(record(code, arg0 if arg1 is None else arg1))

    def tick(self, now):
        if self.repair is not None:
            stage, deadline = self.repair
            if now > deadline:
                log("repair: no scores from %s in %.0f s, ending the match",
                    self.sides[0].c.name, SNAP_TIMEOUT)
                self.srv.end_match(self, "repair timed out")
            return
        if not self.started:
            if now >= self.next_emit:
                (self.go if self.picking else self.begin)(now)
            return
        for s in self.sides:
            if now - s.heard > SILENCE:     # switched off, or its link is dead
                log("%s: nothing for %.0f s", s.c.name, SILENCE)
                self.srv.drop(s.c)
                return
        while now >= self.next_emit:
            self.emit()
            self.next_emit += TICK
        self.pace(now)

    def pace(self, now):
        """One fewer record in flight after a long enough quiet: skip an
        emission. Never below dmin."""
        a = self.srv.args
        if self.d > a.dmin and now - self.quiet_since >= self.window:
            self.d -= 1
            self.next_emit += TICK          # the skipped record
            self.quiet_since = now
            self.lowered_at = now
            self.stats["lowered"] += 1
            self.note_d(now, "quiet %.0f s" % self.window)

    def on_stall(self, side, now):
        """A console stalled: it had no record when it needed one. Put one
        more in flight, now -- a held record, the latest of both inputs."""
        a = self.srv.args
        if now < self.grace_until:
            return
        self.sides[side].stalls += 1
        self.stats["stalls"] += 1
        if self.lowered_at is not None and now - self.lowered_at < self.window:
            # The last lowering cost a stall: wait twice as long next time.
            self.window = min(self.window * 2, a.lower_max)
        self.lowered_at = None
        self.quiet_since = now
        if self.d < a.dmax and self.repair is None:
            self.d += 1
            self.emit()
            self.stats["raised"] += 1
            self.note_d(now, "stall on %s" % self.sides[side].c.name)

    def note_d(self, now, why):
        self.dlog.append((now, self.d))
        log("D %d (%d ms): %s", self.d, round(self.d * TICK * 1000), why)

    # ------------------------------------------------------------- inputs
    def on_input(self, side, p, now):
        if len(p) < 4:
            return
        stamp, wire, crc, status = p[0] & 0x3F, p[1], p[2], p[3]
        s = self.sides[side]
        s.heard = now
        s.backlog = status & 0x07
        epoch = wire >> 1 & 1
        wire |= 0x40 | EPOCH
        if wire != s.last_sent:
            s.queue.append(wire)
            s.last_sent = wire
            while len(s.queue) > 8:         # a console far behind: keep the newest
                s.queue.popleft()
        if status & 0x20:
            self.on_stall(side, now)
        if epoch != self.epoch:
            return                          # from before the last GO
        absn = s.stamp_abs(stamp)
        if self.repair is None:
            self.check_crc(side, absn, crc, now)

    def check_crc(self, side, absn, crc, now):
        me, other = self.sides[side], self.sides[1 - side]
        if absn in other.crc:
            theirs = other.crc.pop(absn)
            if theirs == crc:
                self.stats["crc_ok"] += 1
                self.srv.stats["crc_ok"] += 1
            else:
                self.stats["crc_bad"] += 1
                self.srv.stats["crc_bad"] += 1
                log("CRC MISMATCH tick %d: %s=$%02X %s=$%02X", absn, me.c.name, crc,
                    other.c.name, theirs)
                self.start_repair(now)
            return
        me.crc[absn] = crc
        while len(me.crc) > 16:
            me.crc.pop(next(iter(me.crc)))

    # ------------------------------------------------------------- repair
    def start_repair(self, now):
        if self.repair is not None or self.srv.args.no_repair:
            return
        self.repair = ("snap", now + SNAP_TIMEOUT)
        self.stats["repairs"] += 1
        self.control(WC_SYNC, 1, 0)
        log("repair: SYNC; waiting for %s's scores", self.sides[0].c.name)

    def on_snap(self, side, p, now):
        if self.repair is None or side != 0 or len(p) != 2:
            log("%s: SNAP out of place (%d bytes), ignored", self.sides[side].c.name, len(p))
            return
        self.control(WC_SC0, p[0])
        self.control(WC_SC1, p[1])
        self.control(WC_GO)
        self.repair = None
        self.epoch ^= 1
        for s in self.sides:
            s.heard = now
            s.crc.clear()
            s.lap, s.last_stamp = 0, None
        # Both froze at the same record and the buffer drained while they did:
        # fill it again before either needs it.
        for _ in range(self.d):
            self.emit()
        self.next_emit = now + TICK
        self.quiet_since = now
        self.grace_until = now + GRACE
        log("repair: the round again, at %02X-%02X", p[0], p[1])


class Server:
    def __init__(self, args):
        self.args = args
        self.sel = selectors.DefaultSelector()
        self.clients = {}
        self.waiting = []
        self.matches = []
        self.stats = collections.Counter()
        self.lobby = None
        self.lsock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.lsock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.lsock.bind((args.host, args.port))
        self.lsock.listen(8)
        self.lsock.setblocking(False)
        self.sel.register(self.lsock, selectors.EVENT_READ, None)
        log("listening on %s:%d, D %d (%d-%d), lower after %.0f s",
            args.host, args.port, args.d0, args.dmin, args.dmax, args.lower_after)

    def accept(self):
        try:
            sock, addr = self.lsock.accept()
        except OSError:
            return
        if len(self.clients) >= MAX_CLIENTS or \
                sum(1 for c in self.clients.values() if c.addr[0] == addr[0]) >= MAX_CONNECTIONS_PER_IP:
            sock.close()
            return
        sock.setblocking(False)
        # Nagle off: a record held back 40 ms waiting for company is exactly
        # the stall the jitter buffer is there to prevent.
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        c = Client(sock, addr)
        self.clients[sock] = c
        self.sel.register(sock, selectors.EVENT_READ, c)
        log("%s:%d connected", addr[0], addr[1])

    def service(self, c, now):
        while len(c.rx) >= 1:
            n = c.rx[0]
            if n < 1 or n > 200:
                log("%s: bad frame length %d, dropping", c.name or c.addr[0], n)
                self.drop(c)
                return
            if len(c.rx) < n + 1:
                return
            body = bytes(c.rx[1:n + 1])
            del c.rx[:n + 1]
            self.handle(c, body[0], body[1:], now)
            if c.sock not in self.clients:
                return

    def handle(self, c, ftype, p, now):
        if ftype == T_HELLO:
            if c.name is not None:
                return
            if len(p) < 2 or p[0] != PROTO or p[1] != TV_NTSC:
                log("%s: HELLO %s refused (version %d, NTSC only)", c.addr[0], p.hex(), PROTO)
                self.drop(c)
                return
            c.name = clean_name(p[2:])
            log("%s is %s", c.addr[0], c.name)
            self.waiting.append(c)
            self.try_pair(now)
            self.lobby_update()
        elif ftype == T_INPUT and c.match is not None:
            c.match.on_input(c.side, p, now)
        elif ftype == T_PICK and c.match is not None:
            c.match.on_pick(c.side, p, now)
        elif ftype == T_SNAP and c.match is not None:
            c.match.on_snap(c.side, p, now)

    def try_pair(self, now):
        # Oldest first; the console that waited is player 0, the left side.
        while len(self.waiting) >= 2:
            host, guest = self.waiting.pop(0), self.waiting.pop(0)
            self.matches.append(Match(self, host, guest, now))
            self.stats["matches"] += 1

    def end_match(self, m, why):
        if m not in self.matches:
            return
        self.matches.remove(m)
        log("match over (%s): %s; %d records, stalls %s, D now %d, %s", why,
            " vs ".join(s.c.name for s in m.sides), m.stats["records"],
            "/".join(str(s.stalls) for s in m.sides), m.d,
            "{" + ", ".join("'%s': %d" % (k, m.stats[k]) for k in
                            ("stalls", "raised", "lowered", "crc_ok", "crc_bad", "repairs")
                            if m.stats[k]) + "}")
        for s in m.sides:
            s.c.match = None

    def drop(self, c):
        if c.sock not in self.clients:
            return
        if c in self.waiting:
            self.waiting.remove(c)
        m = c.match
        if m is not None:
            other = m.sides[1 - c.side].c
            other.send(record(WC_LEFT))
            self.end_match(m, "%s left" % (c.name or "?"))
        try:
            self.sel.unregister(c.sock)
        except (KeyError, ValueError):
            pass
        c.sock.close()
        del self.clients[c.sock]
        log("%s disconnected", c.name or c.addr[0])
        self.lobby_update()

    def lobby_update(self):
        if self.lobby:
            self.lobby.update(sum(1 for c in self.clients.values() if c.name))

    def run(self):
        if self.args.lobby_url:
            self.lobby = LobbyPublisher(self.args)
            self.lobby.start()
        last_sweep = last_stats = time.monotonic()
        try:
            while True:
                now = time.monotonic()
                due = min([m.next_emit for m in self.matches if m.repair is None],
                          default=now + 1.0)
                timeout = max(0.0, min(due - now, 1.0))
                for key, mask in self.sel.select(timeout=timeout):
                    if key.data is None:
                        self.accept()
                        continue
                    c = key.data
                    if mask & selectors.EVENT_READ:
                        try:
                            data = c.sock.recv(4096)
                        except OSError:
                            data = b""
                        if not data:
                            self.drop(c)
                            continue
                        c.rx += data
                        self.service(c, time.monotonic())
                now = time.monotonic()
                for m in list(self.matches):
                    m.tick(now)
                for c in list(self.clients.values()):
                    self.flush(c)
                if now - last_sweep > 5.0:
                    for c in list(self.clients.values()):
                        if c.name is None and now - c.born > HELLO_TIMEOUT:
                            self.drop(c)
                    last_sweep = now
                if now - last_stats > STATS_INTERVAL:
                    log("stats %s", dict(self.stats))
                    last_stats = now
        except KeyboardInterrupt:
            log("shutting down")
        finally:
            if self.lobby:
                self.lobby.shutdown()

    def flush(self, c):
        if c.tx:
            try:
                sent = c.sock.send(c.tx)
                del c.tx[:sent]
            except BlockingIOError:
                pass
            except OSError:
                self.drop(c)
                return
            if len(c.tx) > MAX_TX_BACKLOG:
                log("%s: %d bytes backed up, dropping", c.name or "?", len(c.tx))
                self.drop(c)
                return
        want = selectors.EVENT_READ | (selectors.EVENT_WRITE if c.tx else 0)
        try:
            self.sel.modify(c.sock, want, c)
        except (KeyError, ValueError):
            pass


class LobbyPublisher(threading.Thread):
    """The room on the FujiNet Lobby: a POST on every change, a keepalive every
    five minutes (the Lobby has no expiry), and "offline" on the way out. The
    platform is "atari2600", which the Lobby matches exactly."""

    KEEPALIVE = 300.0

    def __init__(self, args):
        super().__init__(daemon=True)
        self.url = args.lobby_url
        self.cv = threading.Condition()
        self.stop = threading.Event()
        self.dirty = True
        self.payload = {
            "game": args.game_name, "appkey": args.lobby_appkey,
            "server": args.server_name, "region": args.region,
            "serverurl": args.lobby_serverurl, "status": "online",
            "maxplayers": 2, "curplayers": 0,
            "clients": [{"platform": "atari2600", "url": args.lobby_client_url}],
        }

    def update(self, curplayers):
        with self.cv:
            self.payload["curplayers"] = curplayers
            self.dirty = True
            self.cv.notify()

    def run(self):
        while not self.stop.is_set():
            with self.cv:
                if not self.dirty:
                    self.cv.wait(self.KEEPALIVE)
                self.dirty = False
                body = json.dumps(self.payload).encode()
            self.post(body)
            self.stop.wait(1.0)

    def post(self, body):
        req = urllib.request.Request(self.url, data=body,
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                r.read()
        except OSError as e:
            log("lobby: POST failed (%s)", e)

    def shutdown(self):
        with self.cv:
            self.payload["status"] = "offline"
            body = json.dumps(self.payload).encode()
        self.stop.set()
        with self.cv:
            self.cv.notify()
        self.join(timeout=12)
        self.post(body)
        log("lobby: published offline")


def parse_args(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=9608)
    ap.add_argument("--d0", type=int, default=2, help="records in flight at the start")
    ap.add_argument("--dmin", type=int, default=2)
    ap.add_argument("--dmax", type=int, default=8)
    ap.add_argument("--lower-after", type=float, default=30.0,
                    help="seconds with no stall before D comes down by one")
    ap.add_argument("--lower-max", type=float, default=240.0)
    ap.add_argument("--start-delay", type=float, default=0.5,
                    help="seconds from the pick to the first record")
    ap.add_argument("--pick-timeout", type=float, default=60.0,
                    help="seconds a host may sit on the pick screen untouched")
    ap.add_argument("--no-repair", action="store_true",
                    help="report CRC mismatches but do not repair (testing)")
    ap.add_argument("--lobby-url", default="")
    ap.add_argument("--lobby-appkey", type=int, default=31)
    ap.add_argument("--lobby-serverurl", default="TCP://fujinet.online:9608/")
    ap.add_argument("--lobby-client-url",
                    default="tnfs://apps.irata.online/ATARI-2600/FUJINET/Surround.bin")
    ap.add_argument("--game-name", default="Surround")
    ap.add_argument("--server-name", default="Surround Netplay")
    ap.add_argument("--region", default="us")
    a = ap.parse_args(argv)
    if not 1 <= a.dmin <= a.d0 <= a.dmax <= 15:
        sys.exit("sr_relay: need 1 <= dmin <= d0 <= dmax <= 15")
    return a


def main():
    def on_term(signum, frame_):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, on_term)
    Server(parse_args()).run()


if __name__ == "__main__":
    main()
