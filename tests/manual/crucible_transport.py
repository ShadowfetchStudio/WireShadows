"""Hostile loopback HTTP server and driver for the libcurl feed transport.

Usage: python3 tests/manual/crucible_transport.py <transport-fuzz binary> [fuzz-iterations]

Serves only 127.0.0.1. Each path is one hostile behavior. The driver runs the
transport (built by tests/manual/crucible.sh, optionally with sanitizers) against
every path, checks the outcome, then runs a randomized mutation fuzz.
No external network access.
"""
import gzip
import json
import random
import socket
import subprocess
import sys
import threading
import time
import zlib

FEED = (b'<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>T</title>'
        b'<item><title>Loopback fixture headline</title><link>https://n.example.org/1</link></item></channel></rss>')
MIB4 = 4 * 1024 * 1024
WS_FEED_FAILED, WS_FEED_ADDRESS, WS_FEED_SIZE, WS_FEED_TIMED_OUT, WS_FEED_CANCELLED = -1, -2, -3, -4, -5


def head(status="200 OK", headers=(), length=None):
    lines = [f"HTTP/1.1 {status}"] + list(headers)
    if length is not None:
        lines.append(f"Content-Length: {length}")
    return ("\r\n".join(lines) + "\r\n\r\n").encode()


def bomb(kind, size):
    raw = b"\0" * (1024 * 1024)
    if kind == "gzip":
        c = zlib.compressobj(9, zlib.DEFLATED, 31)
    else:
        c = zlib.compressobj(9, zlib.DEFLATED, 15)
    out = [c.compress(raw) for _ in range(size // len(raw))]
    out.append(c.flush())
    return b"".join(out)


GZIP_BOMB = bomb("gzip", 1024 * 1024 * 1024)       # 1 GiB of zeros, about 1 MiB compressed
DEFLATE_BOMB = bomb("deflate", 512 * 1024 * 1024)


def handle(conn, path, rng_seed):
    send = conn.sendall
    if path == "/ok":
        send(head(headers=["Content-Type: application/rss+xml", 'ETag: "v1"', "Last-Modified: Mon, 14 Dec 2026 10:00:00 GMT"], length=len(FEED)) + FEED)
    elif path == "/exact-4mib":
        send(head(length=MIB4)); send(b"a" * MIB4)
    elif path == "/over-4mib":
        send(head(length=MIB4 + 1)); send(b"a" * (MIB4 + 1))
    elif path == "/over-4mib-chunked":
        send(head(headers=["Transfer-Encoding: chunked"]))
        for _ in range(65):
            send(b"10000\r\n" + b"b" * 0x10000 + b"\r\n")
        send(b"0\r\n\r\n")
    elif path == "/claims-10gb":
        send(head(length=10 * 1024 ** 3)); send(b"x" * 1000); time.sleep(3)
    elif path == "/gzip-bomb":
        send(head(headers=["Content-Encoding: gzip"], length=len(GZIP_BOMB)) + GZIP_BOMB)
    elif path == "/deflate-bomb":
        send(head(headers=["Content-Encoding: deflate"], length=len(DEFLATE_BOMB)) + DEFLATE_BOMB)
    elif path == "/gzip-ok":
        body = gzip.compress(FEED)
        send(head(headers=["Content-Encoding: gzip"], length=len(body)) + body)
    elif path == "/gzip-corrupt":
        body = bytearray(gzip.compress(FEED * 50)); body[30:60] = b"\xff" * 30
        send(head(headers=["Content-Encoding: gzip"], length=len(body)) + bytes(body))
    elif path == "/gzip-truncated":
        body = gzip.compress(FEED * 50)[:-20]
        send(head(headers=["Content-Encoding: gzip"], length=len(body)) + body)
    elif path == "/header-flood":
        send(b"HTTP/1.1 200 OK\r\n")
        for n in range(2000):
            send(f"X-Flood-{n}: {'v' * 40}\r\n".encode())
        send(b"Content-Length: 0\r\n\r\n")
    elif path == "/header-long-line":
        send(b"HTTP/1.1 200 OK\r\nX-Long: " + b"L" * 300_000 + b"\r\nContent-Length: 0\r\n\r\n")
    elif path == "/etag-hostile":
        etag = '"' + "e" * 2000 + '"'
        send(head(headers=[f"ETag: {etag}", "Last-Modified: bad\x01value", "Retry-After: \t\t"], length=len(FEED)) + FEED)
    elif path == "/nul-header":
        send(b"HTTP/1.1 200 OK\r\nETag: \"a\0b\"\r\nContent-Length: 2\r\n\r\nok")
    elif path == "/die-mid-body":
        send(head(length=100_000) + b"y" * 5000)
    elif path == "/die-mid-chunk":
        send(head(headers=["Transfer-Encoding: chunked"]) + b"1000\r\n" + b"z" * 100)
    elif path == "/bad-chunk":
        send(head(headers=["Transfer-Encoding: chunked"]) + b"zz\r\nhello\r\n0\r\n\r\n")
    elif path == "/huge-chunk-size":
        send(head(headers=["Transfer-Encoding: chunked"]) + b"FFFFFFFFFFFFFFFFFFFF\r\nhi\r\n")
    elif path == "/slowloris-body":
        send(head(length=1_000_000))
        for _ in range(60):
            send(b"s"); time.sleep(0.5)
    elif path == "/stall-headers":
        time.sleep(30)
    elif path == "/drip-headers":
        for _ in range(60):
            send(b"X"); time.sleep(0.5)
    elif path == "/redirect-loop":
        send(head("302 Found", ["Location: /redirect-loop"], length=0))
    elif path.startswith("/chain-"):
        n = int(path.split("-")[1])
        target = "/ok" if n == 0 else f"/chain-{n - 1}"
        send(head("301 Moved", [f"Location: {target}", 'ETag: "stale-from-redirect"'], length=0))
    elif path == "/redirect-file":
        send(head("302 Found", ["Location: file:///etc/hosts"], length=0))
    elif path == "/redirect-private":
        send(head("302 Found", ["Location: http://10.255.255.1/feed"], length=0))
    elif path == "/429":
        send(head("429 Too Many Requests", ["Retry-After: 120"], length=0))
    elif path == "/503":
        send(head("503 Service Unavailable", ["Retry-After: Wed, 21 Oct 2026 07:28:00 GMT"], length=0))
    elif path == "/500-body":
        send(head("500 Internal Server Error", length=MIB4 + 10)); send(b"e" * (MIB4 + 10))
    elif path == "/304":
        send(head("304 Not Modified", ['ETag: "v1"']))
    elif path == "/http09":
        send(FEED)
    elif path == "/status-999":
        send(b"HTTP/1.1 999 Strange\r\nContent-Length: 2\r\n\r\nok")
    elif path == "/continue-then-ok":
        send(b'HTTP/1.1 100 Continue\r\nETag: "from-100"\r\n\r\n' + head(length=len(FEED)) + FEED)
    elif path == "/tiny-chunks":
        send(head(headers=["Transfer-Encoding: chunked"]))
        send(b"".join(b"1\r\nq\r\n" for _ in range(100_000)) + b"0\r\n\r\n")
    elif path == "/reset":
        conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, b"\x01\x00\x00\x00\x00\x00\x00\x00")
    elif path.startswith("/fuzz/"):
        fuzz(conn, int(path.split("/")[2]))
    else:
        send(head("404 Not Found", length=0))


def fuzz(conn, seed):
    rng = random.Random(seed)
    body = FEED * rng.randint(1, 200)
    encoding = rng.choice(["", "gzip", "deflate", "chunked", "gzip+chunked"])
    headers = ["Content-Type: text/xml", f'ETag: "{rng.randint(0, 10**9)}"']
    if "gzip" in encoding:
        body = gzip.compress(body); headers.append("Content-Encoding: gzip")
    elif encoding == "deflate":
        body = zlib.compress(body); headers.append("Content-Encoding: deflate")
    if "chunked" in encoding:
        headers.append("Transfer-Encoding: chunked")
        pieces, i = [], 0
        while i < len(body):
            n = rng.randint(1, 5000)
            pieces.append(f"{n:x}\r\n".encode() + body[i:i + n] + b"\r\n"); i += n
        wire = b"".join(pieces) + b"0\r\n\r\n"
    else:
        headers.append(f"Content-Length: {len(body)}")
        wire = body
    status = rng.choice([b"HTTP/1.1 200 OK", b"HTTP/1.0 200 OK", b"HTTP/1.1 304 Not Modified", b"HTTP/1.1 503 Busy",
                         b"HTTP/1.1 429 Slow", b"HTTP/1.1 301 Moved"])
    raw = bytearray(status + b"\r\n" + "\r\n".join(headers).encode() + b"\r\n\r\n" + wire)
    for _ in range(rng.choice([0, 0, 1, 3, 10, 50])):
        pos = rng.randrange(len(raw))
        op = rng.randint(0, 3)
        if op == 0:
            raw[pos] = rng.randrange(256)
        elif op == 1:
            raw[pos:pos] = bytes(rng.randrange(256) for _ in range(rng.randint(1, 64)))
        elif op == 2:
            del raw[pos:pos + rng.randint(1, 64)]
        else:
            raw[pos:pos] = rng.choice([b"\r\n", b"\r\n\r\n", b"\0", b"Content-Length: 99999999\r\n", b"ETag: \"x\r\n"])
    if rng.random() < 0.2:
        raw = raw[:rng.randrange(len(raw))]
    conn.sendall(bytes(raw))


def serve(listener):
    while True:
        try:
            conn, _ = listener.accept()
        except OSError:
            return
        threading.Thread(target=client, args=(conn,), daemon=True).start()


def client(conn):
    try:
        conn.settimeout(40)
        data = b""
        while b"\r\n\r\n" not in data and len(data) < 65536:
            chunk = conn.recv(4096)
            if not chunk:
                return
            data += chunk
        line = data.split(b"\r\n", 1)[0].decode("latin-1")
        path = line.split(" ")[1] if " " in line else "/"
        handle(conn, path, 0)
    except (OSError, ValueError):
        pass
    finally:
        try:
            conn.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        conn.close()


def run(binary, path, *extra, env=None):
    import os
    started = time.monotonic()
    proc = subprocess.run([binary, *extra, base + path], capture_output=True, text=True, timeout=120,
                          env=dict(os.environ, **(env or {})))
    wall = time.monotonic() - started
    if proc.returncode != 0 or proc.stderr.strip():
        return {"crash": proc.returncode, "stderr": proc.stderr[-2000:], "wall": wall}
    rows = [json.loads(line) for line in proc.stdout.splitlines()]
    rows[-1]["wall"] = round(wall, 2)
    return rows[-1] if len(rows) == 1 else rows


EXPECT = {
    "/ok": lambda r: r["code"] == 200 and r["etag"] == '"v1"' and r["length"] == len(FEED),
    "/exact-4mib": lambda r: r["code"] == 200 and r["length"] == MIB4,
    "/over-4mib": lambda r: r["code"] == WS_FEED_SIZE,
    "/over-4mib-chunked": lambda r: r["code"] == WS_FEED_SIZE and r["length"] <= MIB4,
    "/claims-10gb": lambda r: r["code"] == WS_FEED_SIZE and r["ms"] < 2000,
    "/gzip-bomb": lambda r: r["code"] == WS_FEED_SIZE and r["length"] == MIB4,
    "/deflate-bomb": lambda r: r["code"] == WS_FEED_SIZE and r["length"] == MIB4,
    "/gzip-ok": lambda r: r["code"] == 200 and r["length"] == len(FEED),
    "/gzip-corrupt": lambda r: r["code"] == WS_FEED_FAILED,
    # libcurl accepts a gzip stream that ends early when Content-Length matches.
    # The partial XML then fails RSSParser's depth check, so it never ingests.
    "/gzip-truncated": lambda r: r["code"] in (200, WS_FEED_FAILED) and r["length"] < len(FEED) * 50,
    "/header-flood": lambda r: r["code"] == WS_FEED_SIZE and r["headers"] <= 64 * 1024,
    "/header-long-line": lambda r: r["code"] in (WS_FEED_SIZE, WS_FEED_FAILED),
    "/etag-hostile": lambda r: r["code"] == 200 and r["etag"] == "" and r["modified"] == "" and r["retry_after"] == "",
    "/nul-header": lambda r: r["code"] in (200, WS_FEED_FAILED) and "\\u0000" not in r["etag"],
    "/die-mid-body": lambda r: r["code"] == WS_FEED_FAILED,
    "/die-mid-chunk": lambda r: r["code"] == WS_FEED_FAILED,
    "/bad-chunk": lambda r: r["code"] == WS_FEED_FAILED,
    "/huge-chunk-size": lambda r: r["code"] in (WS_FEED_FAILED, WS_FEED_SIZE),
    "/slowloris-body": lambda r: r["code"] == WS_FEED_TIMED_OUT,
    "/stall-headers": lambda r: r["code"] == WS_FEED_TIMED_OUT,
    "/drip-headers": lambda r: r["code"] in (WS_FEED_TIMED_OUT, WS_FEED_FAILED),
    "/redirect-loop": lambda r: r["code"] == 302,
    "/chain-2": lambda r: r["code"] == 301,
    "/429": lambda r: r["code"] == 429 and r["retry_after"] == "120",
    "/503": lambda r: r["code"] == 503 and r["retry_after"].startswith("Wed"),
    "/500-body": lambda r: r["code"] in (500, WS_FEED_SIZE),
    "/304": lambda r: r["code"] == 304 and r["etag"] == '"v1"',
    "/http09": lambda r: r["code"] == WS_FEED_FAILED,
    "/status-999": lambda r: r["code"] in (999, WS_FEED_FAILED),
    "/continue-then-ok": lambda r: r["code"] == 200 and r["etag"] == "",
    "/tiny-chunks": lambda r: r["code"] == 200 and r["length"] == 100_000,
    "/reset": lambda r: r["code"] == WS_FEED_FAILED,
}
REDIRECTED = {  # with the redirect leg enabled (built-in feeds after their first hop)
    "/redirect-loop": lambda r: r["code"] == WS_FEED_FAILED,
    "/chain-3": lambda r: r["code"] == 200 and r["etag"] == '"v1"',
    "/chain-6": lambda r: r["code"] == WS_FEED_FAILED,
    "/redirect-file": lambda r: r["code"] in (WS_FEED_FAILED, 302),
    "/redirect-private": lambda r: r["code"] in (WS_FEED_ADDRESS, WS_FEED_FAILED, 302),
}


if __name__ == "__main__":
    binary = sys.argv[1]
    iterations = int(sys.argv[2]) if len(sys.argv) > 2 else 300
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(("127.0.0.1", 0))
    listener.listen(64)
    base = f"http://127.0.0.1:{listener.getsockname()[1]}"
    threading.Thread(target=serve, args=(listener,), daemon=True).start()
    env = {"WS_TEST_TIMEOUT_MS": "4000"}
    failures = 0
    for path, check in EXPECT.items():
        result = run(binary, path, env=env)
        ok = isinstance(result, dict) and "crash" not in result and check(result)
        failures += not ok
        print(json.dumps({"path": path, "ok": ok, **({k: result[k] for k in ("code", "length", "ms", "etag", "retry_after", "wall") if k in result} if isinstance(result, dict) else {}), **({"crash": result} if "crash" in result else {})}))
    for path, check in REDIRECTED.items():
        result = run(binary, path, "--redirect-ms", "4000", env=env)
        ok = isinstance(result, dict) and "crash" not in result and check(result)
        failures += not ok
        print(json.dumps({"path": path, "redirect_leg": True, "ok": ok, **{k: result.get(k) for k in ("code", "length", "ms", "etag")}, **({"crash": result} if "crash" in result else {})}))
    # Cancellation mid-transfer must return promptly.
    result = run(binary, "/slowloris-body", "--cancel-ms", "700", env={"WS_TEST_TIMEOUT_MS": "20000"})
    ok = isinstance(result, dict) and result.get("code") == WS_FEED_CANCELLED and result["ms"] < 2500
    failures += not ok
    print(json.dumps({"path": "/slowloris-body", "cancel_ms": 700, "ok": ok, "code": result.get("code"), "ms": result.get("ms")}))
    # Many transfers in one process, for leak and sanitizer coverage.
    rows = run(binary, "/gzip-bomb", "--repeat", "25", env=env)
    ok = isinstance(rows, list) and all(r["code"] == WS_FEED_SIZE for r in rows)
    failures += not ok
    print(json.dumps({"path": "/gzip-bomb", "repeat": 25, "ok": ok}))
    # Randomized mutation fuzz.
    crashes, codes = 0, {}
    started = time.monotonic()
    for seed in range(iterations):
        result = run(binary, f"/fuzz/{seed}", env={"WS_TEST_TIMEOUT_MS": "3000"})
        if "crash" in result:
            crashes += 1
            print(json.dumps({"fuzz_seed": seed, "crash": result}))
            continue
        codes[result["code"]] = codes.get(result["code"], 0) + 1
        assert result["length"] <= MIB4
    failures += crashes
    print(json.dumps({"fuzz_iterations": iterations, "crashes": crashes, "codes": codes,
                      "seconds": round(time.monotonic() - started, 1)}))
    print(json.dumps({"failures": failures}))
    sys.exit(1 if failures else 0)
