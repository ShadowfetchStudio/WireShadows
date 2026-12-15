"""Measure two trusted IntegrationHarness executables against identical loopback bodies."""
import argparse
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
from statistics import median
import subprocess
from tempfile import TemporaryDirectory
import threading
import time

BODY = b"x" * (2 * 1024 * 1024)
RESPONSES = {"/small": BODY[:65536], "/raw": BODY, "/gzip": gzip.compress(BODY)}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        payload = RESPONSES[self.path]
        self.send_response(200)
        if self.path == "/gzip":
            self.send_header("Content-Encoding", "gzip")
        self.end_headers()
        self.wfile.write(payload)


def sample(binary, url, size, env):
    start = time.monotonic()
    command = ["/usr/bin/time", "-l", binary, "http-get", url, "12"]
    result = subprocess.run(command, capture_output=True, text=True, timeout=20, check=True, env=env)
    elapsed = (time.monotonic() - start) * 1000
    if json.loads(result.stdout) != {"bytes": size}:
        raise ValueError("Unexpected decoded byte count")
    rss = int(re.search(r"(\d+)\s+maximum resident", result.stderr)[1]) / 2**20
    user = float(re.search(r"([\d.]+) user", result.stderr)[1])
    return elapsed, rss, user


def compare(binaries):
    with TemporaryDirectory() as folder, ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        env = dict(os.environ, HOME=folder, CFFIXED_USER_HOME=folder, WIRESHADOWS_HOME=folder + "/native",
                   AGENT_NEWSBOT_HOME=folder + "/reference")
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            print("body variant samples median_ms peak_MiB user_seconds")
            for path in RESPONSES:
                url = f"http://127.0.0.1:{server.server_port}{path}"
                samples = [[], []]
                for pair in range(11):
                    for index in ((0, 1) if pair % 2 == 0 else (1, 0)):
                        row = sample(binaries[index], url, 65536 if path == "/small" else len(BODY), env)
                        if pair:
                            samples[index].append(row)
                for variant, rows in zip(("before", "after"), samples):
                    print(path, variant, len(rows), *(round(median(c), 3) for c in zip(*rows)))
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    options = parser.parse_args()
    compare((options.baseline.resolve(), options.candidate.resolve()))
