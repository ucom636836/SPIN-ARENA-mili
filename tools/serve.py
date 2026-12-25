"""Serve build/ on this computer: http://localhost:8060/
Arguments after "--" may be given in the address: /?quick&no_fx&brawl"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit
import sys

BUILD = Path(__file__).resolve().parents[1] / "build"

class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        if url.path in ("/", "/index.html") and url.query:
            page = (BUILD / "index.html").read_text(encoding="utf8")
            mark = "const engine = new Engine(GODOT_CONFIG);"
            assert mark in page
            page = page.replace(mark, 'GODOT_CONFIG.args = ["--", ...location.search.slice(1).split("&").map(decodeURIComponent)];\n' + mark)
            data = page.encode("utf8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        else:
            super().do_GET()

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, *args):
        pass

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8060
print("http://localhost:%d/" % port, flush=True)
ThreadingHTTPServer(("127.0.0.1", port), partial(Handler, directory=str(BUILD))).serve_forever()
