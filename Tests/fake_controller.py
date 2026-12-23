#!/usr/bin/env python3
"""A stand-in for the light controller, for the simulator tests. Answers like the ESP32 (one request per connection)
and remembers every command. The tests steer it through /test/..."""
import json, socket, socketserver, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SCENES = ["Warm White", "Cool White", "Neutral Mix", "White Steady", "Sunrise", "Sunset", "Ocean", "Forest", "Deep Red",
          "Lavender", "Rose", "Amber Glow", "Ice Blue", "Movie Night", "Reading", "Breathe", "Candle", "TV", "Police",
          "Faulty Bulb", "Lightning"]
lock = threading.Lock()
world = {}

def reset():
    world.update(commands=[], reads=0, fail=False, mute=False,
                 light={"on": True, "label": "Warm White", "sceneIndex": 0, "balance": 30, "brightness": 50,
                        "r": 0, "g": 0, "b": 0, "type": 0, "leds": True},
                 ir={"mode": "idle", "paused": False, "active": False, "index": 0, "total": 0, "rateMs": 300,
                     "elapsedMs": 0, "tried": None, "recv": [], "sent": []})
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

    def do_GET(self):
        url = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(url.query).items()}
        with lock:
            if url.path == "/test/reset": reset(); return self.answer(200, "ok", "text/plain")
            if url.path == "/test/commands": return self.answer(200, "\n".join(world["commands"]), "text/plain")
            if url.path == "/test/reads": return self.answer(200, str(world["reads"]), "text/plain")
            if url.path == "/test/light": change_light(q); return self.answer(200, world["light"])     # like the knob or the remote
            if url.path == "/test/mode":                                                                # fail: error 500, mute: no answer
                world.update(fail=q.get("fail") == "1", mute=q.get("mute") == "1"); return self.answer(200, "ok", "text/plain")
            command = bool(url.query) and url.path in ("/api/state", "/api/ir/cmd", "/api/ir/send")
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
            elif url.path == "/api/info":
                body = {"version": "fake-controller", "uptime": 1, "indoor": 21.4, "outdoor": 17.2, "bmeTemp": 21.9,
                        "humidity": 48.0, "pressure": 1013.2, "eco2": 640, "tvoc": 35, "scenes": SCENES}
            elif url.path == "/api/remotes": body = {"remotes": [{"name": f"Remote {n}", "keys": []} for n in (1, 2, 3)]}
            elif url.path == "/log": return self.answer(200, "", "text/plain", [("X-Log-Total", "0")])
            else: return self.answer(404, "not found", "text/plain")
            if command and world["mute"]:                       # the command arrived, but the answer gets lost
                self.close_connection = True
                self.connection.shutdown(socket.SHUT_RDWR); return
        self.answer(200, body)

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
