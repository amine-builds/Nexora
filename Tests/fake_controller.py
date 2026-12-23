#!/usr/bin/env python3
"""A stand-in for the light controller, for the simulator tests. Answers like the ESP32 (one request per connection)
and remembers every command. The tests steer it through /test/..."""
import json, pathlib, re, socket, socketserver, subprocess, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SCENES = ["Warm White", "Cool White", "Neutral Mix", "White Steady", "Sunrise", "Sunset", "Ocean", "Forest", "Deep Red",
          "Lavender", "Rose", "Amber Glow", "Ice Blue", "Movie Night", "Reading", "Breathe", "Candle", "TV", "Police",
          "Faulty Bulb", "Lightning"]
lock = threading.Lock()
world = {}

def reset():
    world.update(commands=[], reads=0, fail=False, mute=False, slow=0.0, old=False, down=0.0,
                 timer={"clock": True, "tz": "", "sleep": None, "wake": {"on": False, "time": "07:00", "days": 31, "fade": 30, "next": -1}},
                 light={"on": True, "label": "Warm White", "sceneIndex": 0, "balance": 30, "brightness": 50,
                        "r": 0, "g": 0, "b": 0, "type": 0, "leds": True},
                 ir={"mode": "idle", "paused": False, "active": False, "index": 0, "total": 0, "rateMs": 300,
                     "elapsedMs": 0, "tried": None, "recv": ["0x00FF629D", "0x00FFA25D"],
                     "sent": [{"code": "0x00FF02FD", "age": 12, "label": "Fan power"}]})
reset()

def change_light(q):
    light = world["light"]
    if "on" in q: light["on"] = q["on"] != "0"
    if not light["on"] and "scene" not in q: return
    if "scene" in q: light.update(on=True, sceneIndex=int(q["scene"]), label=SCENES[int(q["scene"])], r=0, g=0, b=0)
    if "color" in q:
        rgb = bytes.fromhex(q["color"]); light.update(r=rgb[0], g=rgb[1], b=rgb[2], type=0, label="Custom Color", sceneIndex=-1)
    for key in ("brightness", "balance"):
        if key in q: light.update({key: max(0, min(100, int(q[key])))}, label="Custom", sceneIndex=-1)
    if "leds" in q: light["leds"] = q["leds"] != "0"

def change_ir(q):
    ir = world["ir"]
    if "ms" in q: ir["rateMs"] = max(80, min(2000, int(q["ms"])))
    if q.get("do") == "seek": ir.update(index=int(q.get("a", 0)) << 8, total=65536)

def change_timer(q):
    timer = world["timer"]; wake = timer["wake"]
    if "tz" in q: timer["tz"] = q["tz"]
    if "sleep" in q:
        if q["sleep"] != "0" and not world["light"]["on"]: return "Turn the light on first."
        timer["sleep"] = {"left": int(q["sleep"]) * 60, "fade": int(q.get("fade", 0))} if q["sleep"] != "0" else None
    if "wake" in q:
        wake.update(on=q["wake"] == "1", time=q.get("time", wake["time"]), days=int(q.get("days", wake["days"])), fade=int(q.get("fade", wake["fade"])))
        wake["next"] = 30000 if wake["on"] else -1

REMOTES = [{"name": "Fan", "keys": [{"name": "Power", "orig": "0x00FF02FD", "gen": "0x00FF629D"},
                                    {"name": "Speed", "orig": "0x00FF22DD", "gen": ""}, {"name": "No code", "orig": "", "gen": "0x00FF10EF"},
                                    {"name": "", "orig": "0x00FFC23D", "gen": ""}, {"name": "", "orig": "", "gen": ""}]},
           {"name": "Remote 2", "keys": []}, {"name": "Remote 3", "keys": []}]

LOG = "".join(f"[TEST] Line {n} of the fake light controller, long enough to need more than one row\n" for n in range(1, 31))

def picture(name):
    """What the simulator shows right now, for looking at it later."""
    folder = pathlib.Path("shots"); folder.mkdir(exist_ok=True)
    file = folder / (re.sub(r"[^\w ,-]", "", name) + ".jpg")
    subprocess.run(["xcrun", "simctl", "io", "booted", "screenshot", "--type=jpeg", str(file)], check=True, capture_output=True, timeout=50)

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def answer(self, status, body, kind="application/json", extra=()):
        data = body.encode() if isinstance(body, str) else json.dumps(body).encode()
        self.send_response(status)
        for name, value in (("Content-Type", kind), ("Content-Length", str(len(data))), ("Connection", "close"), *extra):
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def do_POST(self):                                          # the ESP32 takes the values from the address either way
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        self.do_GET()

    def do_GET(self):
        url = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path == "/test/shot":                            # outside the lock, so the app still gets its answers
            try: picture(q.get("name", "picture")); return self.answer(200, "ok", "text/plain")
            except Exception as problem: print("no picture:", problem, flush=True); return self.answer(500, "no picture", "text/plain")
        with lock:
            if url.path == "/test/reset": reset(); return self.answer(200, "ok", "text/plain")
            if url.path == "/test/commands": return self.answer(200, "\n".join(world["commands"]), "text/plain")
            if url.path == "/test/reads": return self.answer(200, str(world["reads"]), "text/plain")
            if url.path == "/test/light": change_light(q); return self.answer(200, world["light"])     # like the knob or the remote
            if url.path == "/test/down": world["down"] = time.time() + float(q["seconds"]); return self.answer(200, "ok", "text/plain")
            if url.path == "/test/old": world["old"] = True; return self.answer(200, "ok", "text/plain")   # a sketch without /api/timer
            if time.time() < world["down"]:                                                             # power cut
                self.close_connection = True; self.connection.shutdown(socket.SHUT_RDWR); return
            if url.path == "/api/timer" and world["old"]: return self.answer(404, "not found", "text/plain")
            if url.path == "/test/mode":                      # fail: error 500, mute: no answer, slow: seconds until the answer
                world.update(fail=q.get("fail") == "1", mute=q.get("mute") == "1", slow=float(q.get("slow", 0)))
                return self.answer(200, "ok", "text/plain")
            command = bool(url.query) and url.path in ("/api/state", "/api/ir/cmd", "/api/ir/send", "/api/timer")
            if command:
                world["commands"].append(f"{url.path[5:]} {url.query}")
                if world["fail"]: return self.answer(500, "error", "text/plain")
            elif url.path == "/api/state": world["reads"] += 1
            if url.path == "/api/state":
                if command: change_light(q)
                body = dict(world["light"])
            elif url.path in ("/api/ir/state", "/api/ir/cmd", "/api/ir/send"):
                if url.path == "/api/ir/cmd": change_ir(q)
                body = dict(world["ir"])
            elif url.path == "/api/timer":
                wrong = change_timer(q)
                if wrong: return self.answer(400, {"error": wrong})
                body = json.loads(json.dumps(world["timer"]))
            elif url.path == "/api/info":
                body = {"version": "fake-controller", "uptime": 1, "indoor": 21.4, "outdoor": 17.2, "bmeTemp": 21.9,
                        "humidity": 48.0, "pressure": 1013.2, "eco2": 640, "tvoc": 35, "scenes": SCENES}
            elif url.path == "/api/remotes": body = {"remotes": REMOTES}
            elif url.path == "/log":
                return self.answer(200, LOG[int(q.get("since", 0)):], "text/plain", [("X-Log-Total", str(len(LOG)))])
            else: return self.answer(404, "not found", "text/plain")
            pause, lost = (world["slow"], world["mute"]) if command else (0, False)
        time.sleep(pause)
        if lost:                                                # the command arrived, but the answer gets lost
            self.close_connection = True; self.connection.shutdown(socket.SHUT_RDWR); return
        try: self.answer(200, body)
        except OSError: self.close_connection = True            # the app didn't wait for it

    def log_message(self, *args): pass

class Server(ThreadingHTTPServer):
    daemon_threads = True

    def server_bind(self):
        socketserver.TCPServer.server_bind(self)      # HTTPServer would look up its own name first, which takes long on a Mac
        self.server_name, self.server_port = self.server_address[:2]

class ServerV6(Server):
    address_family = socket.AF_INET6

if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    # "localhost" can be IPv4 or IPv6, so listen on both.
    try:
        threading.Thread(target=ServerV6(("::1", port), Handler).serve_forever, daemon=True).start()
    except OSError:
        pass
    print("fake light controller on port", port, flush=True)
    Server(("127.0.0.1", port), Handler).serve_forever()
