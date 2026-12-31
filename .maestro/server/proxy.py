"""Stands between the app and a server, and goes silent or slows down at a
chosen request."""
import http.server
import threading
import time
import urllib.error
import urllib.request

HOP_BY_HOP = {"connection", "keep-alive", "transfer-encoding", "content-length", "host"}


class Proxy:
    def __init__(self, target, port):
        self.target, self.url = target, f"http://127.0.0.1:{port}"
        self.cut_at, self.is_down, self.slow_at = None, False, None
        proxy = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def forward(self):
                proxy.forward(self)

            do_GET = do_HEAD = do_POST = do_PUT = do_DELETE = do_PATCH = forward

            def log_message(self, *_):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
        self.server.daemon_threads = True

    def __enter__(self):
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        return self

    def __exit__(self, *_):
        self.server.shutdown()
        self.server.server_close()

    def cut(self, method, path):
        """The server is gone from the first such request on."""
        self.cut_at = (method, path)

    def slow(self, method, path, seconds):
        """Every such request takes this much longer."""
        self.slow_at = (method, path, seconds)

    def stop(self):
        self.is_down = True

    def restore(self):
        self.cut_at, self.is_down = None, False

    def forward(self, request):
        body = request.rfile.read(int(request.headers.get("Content-Length") or 0))
        if self.cut_at and request.command == self.cut_at[0] and request.path.startswith(self.cut_at[1]):
            self.is_down = True
        if self.is_down:
            request.close_connection = True
            return
        if self.slow_at and request.command == self.slow_at[0] and request.path.startswith(self.slow_at[1]):
            time.sleep(self.slow_at[2])
        headers = {key: value for key, value in request.headers.items() if key.lower() not in HOP_BY_HOP}
        call = urllib.request.Request(self.target + request.path, body or None, headers, method=request.command)
        try:
            answer = urllib.request.urlopen(call, timeout=60)
        except urllib.error.HTTPError as error:
            answer = error
        data = answer.read()
        request.send_response(answer.status)
        for key, value in answer.headers.items():
            if key.lower() not in HOP_BY_HOP:
                request.send_header(key, value)
        request.send_header("Content-Length", str(len(data)))
        request.end_headers()
        if request.command != "HEAD":
            request.wfile.write(data)
