"""Only serve two synthetic pages over loopback, with a delayed second page."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sys
import time


class Pages(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/":
            body = Path(sys.argv[1]).read_bytes()
        elif self.path == "/story-two":
            time.sleep(0.35)
            body = b"<title>Story two</title><main>Second destination</main>"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


with HTTPServer(("127.0.0.1", 0), Pages) as http:
    Path(sys.argv[2]).write_text(f"http://127.0.0.1:{http.server_port}/")
    http.serve_forever()
