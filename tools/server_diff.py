#!/usr/bin/env python3
"""server_diff.py -- the Python relay and the C relay, held to the same wire.

One scripted session is played against each, and what the two consoles
RECEIVE is compared: START, then the merged records. The relay is a
metronome, so WHICH tick an input lands in depends on scheduling; the
comparison is therefore of the sequence of distinct records (runs collapsed),
and every control record in order --
everything the protocol promises, and nothing the clock decides.

The session: HELLO from both; the host looks at two games and begins one;
scripted input changes from both, a fire tap and a RESET press included; a
stall report from the guest (D up); a deliberate checksum mismatch at stamp 16
(SYNC, the host's scores, GO); an input from before the GO, whose hash must be
ignored; more input; then the host hangs up (LEFT for the guest).

usage: server_diff.py [--port 9690]   (run it inside `unshare -rn`: make
       server-diff does)
"""
import os
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__)) + "/.."
START = 11                          # bytes of START, framed
PORT = int(sys.argv[sys.argv.index("--port") + 1]) if "--port" in sys.argv else 9690


def frame(t, payload):
    return bytes([len(payload) + 1, t]) + bytes(payload)


def wire(stick=0x3C, fire=True, epoch=0, reset=False):
    return (0x80 if fire else 0) | 0x40 | stick | epoch << 1 | (0 if reset else 1)


class Console:
    def __init__(self, name):
        self.s = socket.create_connection(("127.0.0.1", PORT))
        self.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.s.sendall(frame(0x01, [1, 0] + list(name.encode())))
        self.buf = bytearray()

    def pump(self):
        self.s.setblocking(False)
        try:
            while True:
                d = self.s.recv(4096)
                if not d:
                    break
                self.buf += d
        except BlockingIOError:
            pass
        self.s.setblocking(True)

    def send_input(self, stamp, w, crc=0, status=0):
        self.s.sendall(frame(0x06, [stamp & 0x3F, w, crc, status]))


def session(cmd):
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for _ in range(100):
        try:
            socket.create_connection(("127.0.0.1", PORT)).close()
            break
        except OSError:
            time.sleep(0.05)
    host = Console("HOSTY")
    time.sleep(0.2)
    guest = Console("guest_2")      # lower case and junk: the relay cleans it
    T = 0.0667
    time.sleep(0.3)                              # both HELLOs read, and paired
    guest.s.sendall(frame(0x08, [5, 1]))         # not the guest's to pick
    host.s.sendall(frame(0x08, [1, 0]))          # nor is this a game for two
    host.s.sendall(frame(0x08, [2, 0]))
    time.sleep(0.1)
    host.s.sendall(frame(0x08, [6, 0]))
    time.sleep(0.1)
    host.s.sendall(frame(0x08, [6, 1]))
    script = [                       # (time, who, stamp, wire, crc, status)
        (0.8, host, 0, wire(), 0, 0),
        (0.9, guest, 0, wire(), 0, 0),
        (2.6, host, 2, wire(0x1C), 0x11, 0),      # right
        (2.7, guest, 3, wire(0x34), 0x22, 0),     # (stamps 2 and 3: no pair)
        (3.0, host, 8, wire(0x1C), 0x40, 0),      # the heartbeat at 8: agree
        (3.0, guest, 8, wire(0x34), 0x40, 0),
        (3.2, host, 9, wire(0x1C, False), 0x41, 0),   # a fire tap...
        (3.3, host, 10, wire(0x1C), 0x42, 0),         # ...released
        (3.4, guest, 11, wire(0x34, reset=True), 0x44, 0),  # RESET, held a while
        (3.6, guest, 13, wire(0x34), 0x45, 0),
        (3.8, guest, 14, wire(0x34), 0x43, 0x20),     # a stall: D up
        (4.2, host, 16, wire(), 0x55, 0),             # stamp 16: they
        (4.2, guest, 16, wire(), 0x56, 0),            #   disagree -> repair
    ]
    t0 = time.monotonic()
    snap_sent = False
    for when, who, stamp, w, crc, status in script:
        while time.monotonic() - t0 < when:
            time.sleep(0.005)
        who.send_input(stamp, w, crc, status)
    # the repair: the host answers SYNC with its scores
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline and not snap_sent:
        host.pump()
        if b"\x40\x01" in [bytes(host.buf[k:k + 2]) for k in range(START, len(host.buf) - 1, 2)]:
            guest.s.sendall(frame(0x07, [9, 9]))     # not the guest's to send
            time.sleep(0.05)
            host.s.sendall(frame(0x07, [3, 5]))
            snap_sent = True
        time.sleep(0.02)
    time.sleep(0.5)
    guest.send_input(8, wire(), 0x99, 0)            # late, from before the GO
    host.send_input(8, wire(0x2C, epoch=1), 0x21, 0)
    guest.send_input(8, wire(epoch=1), 0x21, 0)     # they agree
    time.sleep(1.0)
    host.pump()
    host.s.close()                               # the host leaves
    time.sleep(0.5)
    guest.pump()
    p.terminate()
    out = p.communicate(timeout=10)[0]
    return host.buf, guest.buf, out, snap_sent


def shape(buf):
    """START, then the records with runs collapsed."""
    out, last = [], None
    for k in range(START, len(buf) - 1, 2):
        r = bytes(buf[k:k + 2])
        if not r[0] & 0x10:
            out.append("CTL %d:%02X" % (r[0] >> 5, r[1]))
            last = None
        elif r != last:
            out.append(r.hex())
            last = r
    return bytes(buf[:START]).hex(), out


def main():
    py = [sys.executable, "-u", HERE + "/server/sr_relay_server.py", "--port", str(PORT),
          "--start-delay", "0.5", "--lower-after", "600"]
    c = [HERE + "/server/c/sr-relay", "--port", str(PORT), "--start-delay", "0.5",
         "--lower-after", "600"]
    res = {}
    for name, cmd in (("python", py), ("c", c)):
        h, g, log, snapped = session(cmd)
        res[name] = (shape(h), shape(g), snapped,
                     [l.split(" ", 1)[1] for l in log.splitlines()
                      if "MISMATCH" in l or "repair" in l or "match over" in l or " D " in l])
        time.sleep(0.3)
    bad = 0
    for k, what in ((0, "host"), (1, "guest")):
        a, b = res["python"][k], res["c"][k]
        if a != b:
            bad += 1
            print("DIFFERENT for the %s:\n  python %s\n  c      %s" % (what, a, b))
    if res["python"][3] != res["c"][3]:
        bad += 1
        print("DIFFERENT logs:\n  python %s\n  c      %s" % (res["python"][3], res["c"][3]))
    if not res["python"][2] or not res["c"][2]:
        bad += 1
        print("no SYNC reached the host")
    h = res["python"][0][1]
    if "CTL 6:02" not in res["python"][1][1]:
        bad += 1
        print("the guest never saw the host's first choice")
    print("host saw %d distinct records, guest %d; controls %s" % (
        len(h), len(res["python"][1][1]),
        [x for x in res["python"][1][1] if x.startswith("CTL")]))
    print("server_diff: %s" % ("PASS" if not bad else "FAIL"))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
