"""Qwen relay. Run behind a TLS reverse proxy. Never put the provider key in clients."""
import collections
import json
import os
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = os.environ["DASHSCOPE_API_KEY"]
UPSTREAM = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
MODEL = "qwen4-max"
MAX_BYTES = 4 * 1024 * 1024
PER_MINUTE = int(os.environ.get("RELAY_REQUESTS_PER_MINUTE", "20"))
DAILY = int(os.environ.get("RELAY_REQUESTS_PER_DAY", "1000"))
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


upstream = urllib.request.build_opener(NoRedirect)
slots = threading.BoundedSemaphore(8)
lock = threading.Lock()
clients = {}
day = 0
daily_count = 0


def admit(ip):
    global day, daily_count
    now = time.time()
    with lock:
        current_day = int(now // 86400)
        if current_day != day:
            day, daily_count = current_day, 0
        # Remove inactive clients so the rate-limit table does not grow forever.
        for address in list(clients):
            if not clients[address] or clients[address][-1] < now - 60:
                del clients[address]
        entries = clients.setdefault(ip, collections.deque())
        while entries and entries[0] <= now - 60:
            entries.popleft()
        if len(entries) >= PER_MINUTE or daily_count >= DAILY:
            return False
        entries.append(now)
        daily_count += 1
        return True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass  # Do not log prompts, headers or credentials.

    def fail(self, status, message):
        data = json.dumps({"error": message}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        if self.path != "/v1/chat/completions":
            return self.fail(404, "not found")
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= MAX_BYTES:
                return self.fail(413, "invalid request size")
            body = json.loads(self.rfile.read(size))
            if not isinstance(body, dict) or body.get("model") != MODEL or not isinstance(body.get("messages"), list):
                return self.fail(400, "invalid request")
            # Only pass the fields used by the clients and cap output.
            payload = {k: body[k] for k in ("messages", "tools", "stream", "stream_options") if k in body}
            payload.update(model=MODEL, max_tokens=650, enable_thinking=False)
        except (ValueError, TypeError, json.JSONDecodeError):
            return self.fail(400, "invalid JSON")
        # The proxy must enforce per-client limits itself when behind a reverse proxy.
        # The socket address here is intentionally not taken from untrusted headers.
        if not admit(self.client_address[0]):
            return self.fail(429, "rate limit reached")
        if not slots.acquire(blocking=False):
            return self.fail(503, "busy")
        try:
            request = urllib.request.Request(UPSTREAM, data=json.dumps(payload).encode(),
                headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"}, method="POST")
            with upstream.open(request, timeout=60) as response:
                self.send_response(200)
                self.send_header("Content-Type", response.headers.get("Content-Type", "application/json"))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                while chunk := response.read1(16384):
                    self.wfile.write(chunk)
                    self.wfile.flush()
        except urllib.error.HTTPError as error:
            self.fail(502, "upstream HTTP " + str(error.code))
        except (OSError, urllib.error.URLError):
            # The client may have disconnected after headers were sent.
            self.close_connection = True
        finally:
            slots.release()


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("PORT", "8080"))), Handler).serve_forever()
