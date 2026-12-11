"""Tiny HTTP server for the image-building labs.

Responds with a greeting that includes the APP_COLOR environment variable,
so you can see configuration flowing from Kubernetes into the container.
"""
import os
import socket
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            body = b"ok\n"
        else:
            color = os.environ.get("APP_COLOR", "none")
            version = os.environ.get("APP_VERSION", "dev")
            body = (
                f"hello from {socket.gethostname()} "
                f"color={color} version={version} uid={os.getuid()}\n"
            ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):  # log to stdout so `kubectl logs` shows it
        print(f"{self.address_string()} {fmt % args}", flush=True)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    print(f"listening on :{port}", flush=True)
    HTTPServer(("0.0.0.0", port), Handler).serve_forever()
