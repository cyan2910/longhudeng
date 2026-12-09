#!/usr/bin/env python3
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
import posixpath
import sys
from urllib.parse import unquote
import webbrowser

ROOT = os.path.abspath(
    sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
)
BASE_PORT = int(sys.argv[2] if len(sys.argv) > 2 else os.environ.get("PORT", "5174"))
MAX_PORT = BASE_PORT + 50
HOST = "127.0.0.1"
CHUNK_SIZE = 64 * 1024

MIME_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".mjs": "text/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".mp4": "video/mp4",
    ".m4a": "audio/mp4",
    ".glb": "model/gltf-binary",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
    ".svg": "image/svg+xml; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".txt": "text/plain; charset=utf-8",
    ".ico": "image/x-icon",
    ".woff": "font/woff",
    ".woff2": "font/woff2",
}


def get_mime_type(file_path: str) -> str:
    _, ext = os.path.splitext(file_path)
    return MIME_TYPES.get(ext.lower(), "application/octet-stream")


def resolve_path(raw_target: str):
    path_only = raw_target.split("?", 1)[0].split("#", 1)[0]
    try:
        decoded = unquote(path_only, encoding="utf-8", errors="strict")
    except UnicodeDecodeError:
        return None
    normalized = decoded.replace("\\", "/")
    # Check raw segments before normalizing to catch traversal cleanly
    parts = [p for p in normalized.split("/") if p]
    if any(p == ".." for p in parts):
        return "FORBIDDEN"
    clean_rel = posixpath.normpath("/" + normalized).lstrip("/")
    if not clean_rel or clean_rel == ".":
        clean_rel = "index.html"
    candidate = os.path.abspath(os.path.join(ROOT, *clean_rel.split("/")))
    root_prefix = ROOT if ROOT.endswith(os.sep) else ROOT + os.sep
    if candidate != ROOT and not candidate.startswith(root_prefix):
        return "FORBIDDEN"
    return candidate


def parse_range(header_val: str, size: int):
    if not header_val or not header_val.startswith("bytes="):
        return None
    spec = header_val[6:].split(",", 1)[0].strip()
    if "-" not in spec:
        return "INVALID"
    start_s, end_s = [s.strip() for s in spec.split("-", 1)]
    if not start_s and not end_s:
        return "INVALID"
    try:
        if not start_s:
            suffix = int(end_s)
            if suffix <= 0:
                return "INVALID"
            start = max(0, size - suffix)
            end = size - 1
        else:
            start = int(start_s)
            end = (size - 1) if not end_s else int(end_s)
            if start < 0 or end < start:
                return "INVALID"
    except ValueError:
        return "INVALID"
    if start >= size:
        return "UNSATISFIABLE"
    return (start, min(end, size - 1))


class RangeRequestHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        pass

    def do_HEAD(self):
        self._serve(send_body=False)

    def do_GET(self):
        self._serve(send_body=True)

    def _send_error_text(self, code: int, msg: str):
        body = msg.encode("utf-8")
        try:
            self.send_response(code)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
            pass

    def _serve(self, send_body: bool):
        resolved = resolve_path(self.path)
        if resolved is None:
            self._send_error_text(400, "Bad Request")
            return
        if resolved == "FORBIDDEN":
            self._send_error_text(403, "Forbidden")
            return

        if os.path.isdir(resolved):
            resolved = os.path.join(resolved, "index.html")
        if not os.path.isfile(resolved):
            self._send_error_text(404, "Not Found")
            return

        try:
            total_size = os.path.getsize(resolved)
        except OSError:
            self._send_error_text(404, "Not Found")
            return

        content_type = get_mime_type(resolved)
        range_header = self.headers.get("Range")
        parsed_range = parse_range(range_header, total_size)

        if parsed_range in ("INVALID", "UNSATISFIABLE"):
            try:
                self.send_response(416)
                self.send_header("Content-Type", content_type)
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Range", f"bytes */{total_size}")
                self.send_header("Content-Length", "0")
                self.send_header("Connection", "close")
                self.end_headers()
            except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
                pass
            return

        try:
            if parsed_range is not None:
                start, end = parsed_range
                length = end - start + 1
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{end}/{total_size}")
                self.send_header("Content-Length", str(length))
            else:
                start = 0
                length = total_size
                self.send_response(200)
                self.send_header("Content-Length", str(total_size))

            self.send_header("Content-Type", content_type)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("Connection", "close")
            self.end_headers()

            if not send_body:
                return

            remaining = length
            with open(resolved, "rb") as f:
                f.seek(start)
                while remaining > 0:
                    chunk = f.read(min(CHUNK_SIZE, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
            pass


def main():
    httpd = None
    bound_port = None
    for port in range(BASE_PORT, MAX_PORT + 1):
        try:
            httpd = ThreadingHTTPServer((HOST, port), RangeRequestHandler)
            httpd.daemon_threads = True
            bound_port = port
            break
        except OSError:
            continue

    if httpd is None or bound_port is None:
        sys.stderr.write(f"无法找到可用端口 ({BASE_PORT}-{MAX_PORT})\n")
        sys.exit(1)

    url = f"http://{HOST}:{bound_port}/"
    print(f"龙虎灯本地服务已启动 (Python): {url}", flush=True)
    print(f"站点目录: {ROOT}", flush=True)
    print("按 Ctrl+C 或关闭本窗口即可停止服务。", flush=True)

    if os.environ.get("NO_OPEN") != "1":
        try:
            webbrowser.open(url)
        except Exception:
            pass

    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()


if __name__ == "__main__":
    main()
