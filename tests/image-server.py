"""Run image regressions against a local, deterministic HTTP fixture."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import sys
import threading
import time


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/image")
            self.end_headers()
            return
        if self.path == "/image":
            time.sleep(0.7)
            body = Path("resources/StepDown.png").read_bytes()
            self.send_response(200)
        elif self.path == "/invalid":
            body = b"This is not an image"
            self.send_response(200)
        else:
            body = b"Not found"
            self.send_response(404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    result = subprocess.run([
        "xvfb-run", "-a", sys.argv[1],
        f"http://127.0.0.1:{server.server_port}",
    ], timeout=40)
finally:
    server.shutdown()
    server.server_close()
sys.exit(result.returncode)
