#!/usr/bin/env python3
"""Runs the macOS app's model and views against a local Landing and engine.

Everything uses temporary files and loopback ports; the installed app, the
Keychain and its preferences are not touched. Usage: run.py [OUTPUT_DIR]
"""
import http.server, json, os, pathlib, secrets, socket, subprocess, sys, tempfile, threading

ROOT = pathlib.Path(__file__).resolve().parents[2]
GO = os.environ.get("GO", "go")

# Eight loopback addresses are not available on macOS, so every Carrier goes
# through its own small forwarder port, as it would through a relay.
FORWARD = """
import asyncio, sys
target, ports = int(sys.argv[1]), [int(p) for p in sys.argv[2:]]
async def pump(r, w):
    try:
        while data := await r.read(65536):
            w.write(data); await w.drain()
    except OSError: pass
    w.close()
async def serve(r, w):
    try: a, b = await asyncio.open_connection('127.0.0.1', target)
    except OSError: return w.close()
    await asyncio.gather(pump(r, b), pump(a, w))
async def main():
    await asyncio.gather(*[(await asyncio.start_server(serve, '127.0.0.1', p)).serve_forever() for p in ports])
asyncio.run(main())
"""


def free_ports(n):
    held = [socket.socket() for _ in range(n)]
    for s in held:
        s.bind(("127.0.0.1", 0))
    ports = [s.getsockname()[1] for s in held]
    for s in held:
        s.close()
    return ports


class Web(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"ok")

    def log_message(self, *_):
        pass


work = pathlib.Path(tempfile.mkdtemp(prefix="mpx-macos-test-"))
output = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else work / "out").resolve()
sparkle = pathlib.Path(subprocess.check_output([str(ROOT / "scripts/sparkle.sh")], text=True).strip())
builds = [subprocess.Popen([GO, "build", "-o", str(work / name), "./cmd/" + name], cwd=ROOT / "engine") for name in ("mpx-client", "mpx-landing")]
builds.append(subprocess.Popen(["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-D", "UI_TEST", "-module-cache-path", str(work / "modules"),
                                "-F", str(sparkle), "-framework", "Sparkle", "-Xlinker", "-rpath", "-Xlinker", str(sparkle),
                                *[str(ROOT / "macos" / (n + ".swift")) for n in ("Lifecycle", "Profile", "UpdateController", "App")],
                                str(ROOT / "tests/macos/TunnelStoreStub.swift"), str(ROOT / "tests/macos/Harness.swift"), "-o", str(work / "mpx-harness")]))
if any([b.wait() for b in builds]):
    sys.exit("build failed")
web = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Web)
threading.Thread(target=web.serve_forever, daemon=True).start()
landing, *ports = free_ports(11)
key = secrets.token_hex(32)
config = work / "landing.json"
config.write_text(json.dumps({"schema_version": 2, "listen": f"127.0.0.1:{landing}", "transport_key": key, "max_sessions": 8, "scheduler_mode": "auto"}))
config.chmod(0o600)
children = []
try:
    children.append(subprocess.Popen([str(work / "mpx-landing"), "server", "--config", str(config), "--status-file", str(work / "status.json")]))
    children.append(subprocess.Popen([sys.executable, "-c", FORWARD, str(landing), *map(str, ports[:8])]))
    harness = work / "input.json"
    harness.write_text(json.dumps({"key": key, "relays": ports[:8], "web": web.server_port, "ports": ports[8:]}))
    result = subprocess.run([str(work / "mpx-harness"), str(output), str(harness)], timeout=180, env={**os.environ, "MPX_ENGINE": str(work / "mpx-client")})
    print("output:", output)
    sys.exit(result.returncode)
finally:
    for child in children:
        child.terminate()
