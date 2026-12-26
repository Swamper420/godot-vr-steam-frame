#!/usr/bin/env python3
"""Headless multi-process tests for net/net.gd. Usage: net/test/run.py [--project DIR] [name ...]"""
import json, os, random, select, socket, statistics, subprocess, sys, threading, time

args = sys.argv[1:]
PROJ = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
if "--project" in args:
    i = args.index("--project"); PROJ = os.path.abspath(args[i + 1]); del args[i:i + 2]
PORT = 24700 + random.randrange(0, 200) * 4


class Peer:
    def __init__(self, name, port=None, fps=90, sets="", **kw):
        self.name, self.ev, self.err = name, [], []
        a = ["godot", "--headless", "--xr-mode", "off", "--audio-driver", "Dummy", "--max-fps", str(fps), "--path", PROJ, "res://net/test/peer.tscn", "--",
             "--fresh-settings", f"--set=net/name:\"{name}\";net/port:{port or PORT}" + (";" + sets if sets else "")]
        a += [f"--{k.replace('_', '-')}={v}" for k, v in kw.items()]
        env = dict(os.environ, DISPLAY="", WAYLAND_DISPLAY="")
        self.p = subprocess.Popen(a, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
        self.th = threading.Thread(target=self._read, daemon=True); self.th.start()

    def _read(self):
        for l in self.p.stdout:
            if l.startswith("NT "):
                d = json.loads(l[3:]); d["_w"] = time.time(); self.ev.append(d)
            elif "SCRIPT ERROR" in l or l.startswith("ERROR") or "Parse Error" in l or "   at:" in l and "gd:" in l:
                if "OpenXR" not in l: self.err.append(l.strip())

    def get(self, ev): return [e for e in self.ev if e["ev"] == ev]
    def last(self, ev="st"): return (self.get(ev) or [None])[-1]
    def names(self): return sorted(r[3] for r in self.last()["roster"])
    def wait(self, ev, t=10, n=1):
        end = time.time() + t
        while time.time() < end:
            if len(self.get(ev)) >= n: return self.get(ev)[n - 1]
            if self.p.poll() is not None: break
            time.sleep(0.02)
        raise AssertionError(f"{self.name}: no '{ev}' within {t}s; events {[e['ev'] for e in self.ev if e['ev'] != 'st']} {self.err[:4]}")
    def done(self, t=25):
        self.p.wait(t); self.th.join(2)


class Proxy:
    """UDP proxy adding delay, jitter and loss each way."""
    def __init__(self, port, to, delay, jitter, loss):
        self.s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); self.s.bind(("127.0.0.1", port))
        self.u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); self.u.connect(("127.0.0.1", to))
        self.c = None; self.q = []; self.par = (delay, jitter, loss); self.run = True
        threading.Thread(target=self.loop, daemon=True).start()
    def loop(self):
        d, j, l = self.par
        while self.run:
            now = time.time()
            nxt = min((x[0] for x in self.q), default=now + .02)
            r, _, _ = select.select([self.s, self.u], [], [], max(0, min(nxt - now, .02)))
            for k in r:
                try:
                    if k is self.s: b, self.c = k.recvfrom(4096); up = True
                    else: b = k.recv(4096); up = False
                except OSError: continue
                if random.random() >= l: self.q.append((time.time() + d + random.random() * j, up, b))
            now = time.time()
            for x in sorted([x for x in self.q if x[0] <= now], key=lambda x: x[0]):
                try: self.u.send(x[2]) if x[1] else self.s.sendto(x[2], self.c)
                except OSError: pass
            self.q = [x for x in self.q if x[0] > now]


def clean(*ps):
    for p in ps: assert not p.err, (p.name, p.err[:6])

def clock_err(h, c, after=0.0):
    """ms, signed; interpolates nothing: time()-wall is constant for a perfect clock."""
    ref = statistics.median(e["clock"] for e in h.get("st")[2:])
    t0 = c.get("connected")[0]["at"]
    return [(e["at"] - t0, (e["clock"] - ref) * 1000) for e in c.get("st") if e["online"] and e["at"] - t0 >= after]


def t_offline():
    a = Peer("Solo", life=2.6, do="0.5:slots 3;1.0:bot;1.4:slots 1;1.8:unbot 4")
    a.done(); clean(a)
    assert a.get("boot")[0]["roster"] == 1 and a.get("boot")[0]["host"] and a.get("boot")[0]["pids"] == [1]
    assert a.get("bot")[0]["pid"] == 4
    assert a.names() == ["Solo"]
    assert sorted(e["pid"] for e in a.get("left")) == [2, 3, 4]

def t_join_roster():
    h = Peer("Terry", role="host", life=9, do="2.5:bot;3.0:slots 2"); h.wait("host"); time.sleep(.3)
    c = Peer("Terry", role="client", life=6, do="1.0:ready;1.2:team 2;1.4:steal;1.6:name Nova;1.8:slots 2;3.2:garbage"); c.wait("connected")
    d = Peer("[b]Zed\u202e[/b]", role="client", life=6); d.wait("connected")
    time.sleep(3.8); roster = {r[0]: r for r in c.last()["roster"]}; hr = {r[0]: r for r in h.last()["roster"]}
    d.done(); c.done(); h.done(); clean(h, c, d)
    print("   roster:", sorted(roster.values()))
    assert [r[:7] for r in sorted(roster.values())] == [r[:7] for r in sorted(hr.values())]
    assert len(roster) == 6
    cp = c.get("connected")[0]["pids"][0]
    assert roster[cp][3] == "Nova" and roster[cp][4] == 2 and roster[cp][6] is True
    assert roster[1][4] == 0, "client changed someone else's team"
    assert any(r[3] == "bZed/b" for r in roster.values()), "sanitising"
    assert c.get("end") and h.names() == ["Frosty", "Terry", "Terry 2"]

def t_pose_clock():
    h = Peer("H", role="host", life=16); h.wait("host"); time.sleep(.3)
    c = Peer("C", role="client", life=14, fps=60); d = Peer("D", role="client", life=14, fps=72)
    c.wait("connected"); d.wait("connected")
    c.done(); d.done(); h.done(); clean(h, c, d)
    for p in (c, d):
        e = clock_err(h, p, 1.0); early = clock_err(h, p)[:3]
        j = [abs(e[i][1] - e[i - 1][1]) for i in range(1, len(e))]
        print(f"   {p.name}: clock error first {early[0][1]:+.2f} ms, after 1 s max {max(abs(x[1]) for x in e):.2f} ms, mean {statistics.mean(x[1] for x in e):+.2f}, step max {max(j):.3f} ms, backwards {p.last()['back']}")
        assert max(abs(x[1]) for x in e) < 5 and max(j) < 2
        s = p.last()["stats"]; print("   ", {k: round(s[k], 2) if isinstance(s[k], float) else s[k] for k in ("ping", "jitter", "loss", "in_kbps", "out_kbps", "in_pps", "out_pps", "pose_in", "pose_bytes_in")})
        rx = p.last()["rx"]; print("    rx", rx)
        assert len(rx) == 2 and all(r[2] == 0 and r[4] == 0 for r in rx.values())
    s = [e for e in h.get("st") if len(e["roster"]) == 3][-2]["stats"]
    print("   host:", {k: s[k] for k in ("in_kbps", "out_kbps", "in_pps", "out_pps")})

def t_bad_wifi():
    h = Peer("H", role="host", life=17); h.wait("host"); time.sleep(.3)
    px = Proxy(PORT + 2, PORT, .008, .012, .03)
    c = Peer("C", role="client", life=14, addr="127.0.0.1:%d" % (PORT + 2), fps=60, net_inband_clock=1); c.wait("connected")
    c.done(); h.done(); px.run = False; clean(h, c)
    e = clock_err(h, c, 2.0); j = [abs(e[i][1] - e[i - 1][1]) for i in range(1, len(e))]
    s = c.last()["stats"]
    print(f"   8-20 ms each way, 3% loss, in-band clock only: error max {max(abs(x[1]) for x in e):.2f} ms, step max {max(j):.2f}, loss seen {s['loss']:.3f}, ping {s['ping']:.1f}, rx {c.last()['rx']}")
    assert max(abs(x[1]) for x in e) < 12 and max(j) < 5 and c.last()["back"] <= 1

def t_host_quit():
    h = Peer("H", role="host", life=3); h.wait("host"); time.sleep(.2)
    c = Peer("C", role="client", life=7, do="4.5:host"); c.wait("connected")
    r = c.wait("disconnected"); print("   ", r); c.done(); h.done(); clean(h, c)
    assert "closed" in r["reason"] and r["pids"] == [1] and r["host"] and c.get("host")[0]["err"] == 0

def t_host_leave_rehost():
    h = Peer("H", role="host", life=6, do="2.0:leave;3.5:host"); h.wait("host"); time.sleep(.2)
    c = Peer("C", role="client", life=6, do="4.2:join 127.0.0.1"); c.wait("connected")
    r = c.wait("disconnected"); c.wait("connected", n=2); c.done(); h.done(); clean(h, c)
    assert "closed" in r["reason"] and h.last()["roster"][0][0] == 1

def t_host_killed():
    h = Peer("H", role="host", life=30); h.wait("host"); time.sleep(.2)
    c = Peer("C", role="client", life=20); c.wait("connected"); time.sleep(.5)
    t = time.time(); h.p.kill(); r = c.wait("disconnected", 18); print("    detected after %.1f s: %s" % (time.time() - t, r["reason"]))
    c.p.terminate(); clean(c)

def t_full():
    h = Peer("H", role="host", life=7, sets="net/max_players:2"); h.wait("host"); time.sleep(.2)
    a = Peer("A", role="client", life=4.5, do="3.0:slots 2"); a.wait("connected")
    b = Peer("B", role="client", life=2.5); r = b.wait("disconnected"); print("   ", r["reason"])
    b.done(); a.done(); h.done(); clean(h, a, b)
    assert "full" in r["reason"] and r["pids"] == [1] and any("no room" in t["text"] for t in a.get("toast"))

def t_version():
    h = Peer("H", role="host", life=5); h.wait("host"); time.sleep(.2)
    b = Peer("B", role="client", life=2.5, net_protocol=99); r = b.wait("disconnected"); print("   ", r["reason"])
    b.done(); h.done(); clean(h, b); assert "version" in r["reason"] and len(h.last()["roster"]) == 1

def t_late_join():
    h = Peer("H", role="host", life=8, sets="net/late_join:false", do="0.1:state 4;2.8:set net/late_join true"); h.wait("host"); time.sleep(.3)
    b = Peer("B", role="client", life=5, do="2.8:join 127.0.0.1"); r = b.wait("disconnected"); print("   ", r["reason"])
    b.wait("connected"); b.done(); h.done(); clean(h, b); assert "late" in r["reason"]

def t_no_host():
    b = Peer("B", role="client", life=9); r = b.wait("disconnected", 9); print("    %.1f s: %s" % (r["at"], r["reason"])); b.p.terminate()
    c = Peer("C", role="client", addr="no-such-host.invalid", life=12); r = c.wait("disconnected", 12); print("    %.1f s: %s" % (r["at"], r["reason"])); c.p.terminate(); clean(b, c)

def t_port_taken():
    h = Peer("H", role="host", life=4); h.wait("host")
    b = Peer("B", role="host", life=1); b.done(); h.done(); assert b.get("host")[0]["err"] != 0 and "in use" in b.get("toast")[0]["text"]

def t_kick_flood():
    h = Peer("H", role="host", life=7, do="3.0:kick 2"); h.wait("host"); time.sleep(.2)
    a = Peer("A", role="client", life=4.5); a.wait("connected"); b = Peer("B", role="client", life=7, do="1.0:flood"); b.wait("connected")
    r = a.wait("disconnected"); f = b.wait("disconnected"); print("   ", r["reason"], "|", f["reason"]); a.done(); b.done(); h.done(); clean(h)
    assert "removed" in r["reason"] and "Too many" in f["reason"]

def t_discovery():
    h = Peer("Ada", role="host", life=9, do="4.5:set net/discoverable false"); h2 = Peer("Bob", port=PORT + 3, role="host", life=9)
    h.wait("host"); h2.wait("host")
    s = Peer("S", role="search", life=9)
    end = time.time() + 4
    while time.time() < end and len((s.last("games") or {"list": []})["list"]) < 2: time.sleep(.05)
    g = s.last("games")["list"]
    for x in g: print("   ", {k: x[k] for k in ("address", "port", "name", "host", "mode_name", "players", "max_players", "version", "ping", "joinable")})
    assert sorted(x["host"] for x in g) == ["Ada", "Bob"] and s.get("games")[0]["at"] < 2
    # hostile traffic at the responder and the searcher must be ignored
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    for i in range(300): u.sendto(os.urandom(random.randrange(0, 900)), ("127.0.0.1", 24560 + i % 4))
    u.sendto((b'{"q":' + b"[" * 500).ljust(512, b"\0"), ("127.0.0.1", 24560))
    s.done(); h.done(); h2.done(); clean(h, h2, s)
    assert [x["host"] for x in s.last("games")["list"]] == ["Bob"], "turning discovery off must remove the game"


ALL = {k[2:]: v for k, v in list(globals().items()) if k.startswith("t_")}
bad = 0
for n in args or ALL:
    PORT += 4; t = time.time()
    print("==", n, flush=True)
    try: ALL[n](); print("   PASS %.1f s" % (time.time() - t), flush=True)
    except Exception as e: bad += 1; print("   FAIL", type(e).__name__, e, flush=True)
print("NET TESTS:", "ALL PASS" if not bad else f"{bad} FAILED"); sys.exit(bad > 0)
