#!/usr/bin/env python3
"""Local dev server (and optional exporter) for the Trion Tactics Web build.

Serves `build/web/` over HTTP with proper WASM/JS MIME types and `Cache-Control:
no-store`, and optionally proxies API requests (`/health`, `/account`, `/match`,
`/queue`, `/leaderboard`, `/admin`) to a local headless MatchServer so the Web
client stays same-origin (zero CORS issues).

Examples:
    python3 tools/serve_web.py
    python3 tools/serve_web.py --export --port 8000
    python3 tools/serve_web.py --proxy http://127.0.0.1:8080
"""

import argparse
import http.server
import os
import socketserver
import subprocess
import sys
import urllib.error
import urllib.request

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
WEB_DIR = os.path.join(REPO_ROOT, "build", "web")
API_PREFIXES = ("/health", "/account", "/match", "/queue", "/leaderboard", "/admin")


def run_export(godot_bin: str) -> None:
    os.makedirs(WEB_DIR, exist_ok=True)
    gdignore = os.path.join(REPO_ROOT, "build", ".gdignore")
    if not os.path.exists(gdignore):
        open(gdignore, "a", encoding="utf-8").close()
    cmd = [
        godot_bin,
        "--headless",
        "--path",
        REPO_ROOT,
        "--export-release",
        "Web",
        os.path.join(WEB_DIR, "index.html"),
    ]
    print("Exporting Web build:", " ".join(cmd))
    subprocess.run(cmd, check=True)


def make_handler(directory: str, proxy_url: str | None):
    class WebHandler(http.server.SimpleHTTPRequestHandler):
        extensions_map = {
            **http.server.SimpleHTTPRequestHandler.extensions_map,
            ".wasm": "application/wasm",
            ".js": "application/javascript",
            ".pck": "application/octet-stream",
            ".svg": "image/svg+xml",
        }

        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=directory, **kwargs)

        def end_headers(self):
            self.send_header("Cache-Control", "no-store")
            super().end_headers()

        def _should_proxy(self) -> bool:
            if not proxy_url:
                return False
            path = self.path.split("?", 1)[0]
            return any(path == p or path.startswith(p + "/") for p in API_PREFIXES)

        def _forward(self) -> None:
            length = int(self.headers.get("Content-Length", "0") or "0")
            body = self.rfile.read(length) if length > 0 else None
            target = proxy_url.rstrip("/") + self.path
            headers = {}
            for key in ("Content-Type", "Authorization", "Accept"):
                if key in self.headers:
                    headers[key] = self.headers[key]
            req = urllib.request.Request(target, data=body, headers=headers, method=self.command)
            try:
                with urllib.request.urlopen(req, timeout=30) as resp:
                    payload = resp.read()
                    self.send_response(resp.status)
                    self.send_header("Content-Type", resp.headers.get("Content-Type", "application/json"))
                    self.send_header("Content-Length", str(len(payload)))
                    self.end_headers()
                    self.wfile.write(payload)
            except urllib.error.HTTPError as err:
                payload = err.read()
                self.send_response(err.code)
                self.send_header("Content-Type", err.headers.get("Content-Type", "application/json"))
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)
            except Exception as exc:
                payload = f'{{"error": "proxy error: {exc}"}}'.encode("utf-8")
                self.send_response(502)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        def do_GET(self):
            if self._should_proxy():
                self._forward()
                return
            super().do_GET()

        def do_POST(self):
            if self._should_proxy():
                self._forward()
                return
            self.send_error(405, "Method Not Allowed")

    return WebHandler


def main() -> int:
    parser = argparse.ArgumentParser(description="Serve (and optionally export) the Trion Tactics Web build.")
    parser.add_argument("--port", type=int, default=8000, help="Port to bind on 127.0.0.1 (default: 8000)")
    parser.add_argument("--export", action="store_true", help="Run Godot Web release export before serving")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"), help="Godot binary path")
    parser.add_argument("--proxy", default=None, help="Optional backend URL to proxy API routes to (e.g. http://127.0.0.1:8080)")
    args = parser.parse_args()

    if args.export:
        run_export(args.godot)

    index_path = os.path.join(WEB_DIR, "index.html")
    if not os.path.isfile(index_path):
        print(f"Missing {index_path}. Re-run with --export first.", file=sys.stderr)
        return 1

    socketserver.TCPServer.allow_reuse_address = True
    handler = make_handler(WEB_DIR, args.proxy)
    with socketserver.TCPServer(("127.0.0.1", args.port), handler) as httpd:
        print(f"Serving Trion Tactics Web at http://127.0.0.1:{args.port}/")
        if args.proxy:
            print(f"Proxying API routes to {args.proxy}")
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nStopped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
