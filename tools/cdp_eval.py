#!/usr/bin/env python3
"""Minimal Chrome DevTools Protocol client, standard library only.

  cdp_eval.py PORT new  URL   JS  [WAIT]   open URL in a new tab, wait WAIT s, evaluate JS
  cdp_eval.py PORT on   MATCH JS           evaluate JS in the first page whose URL contains MATCH
  cdp_eval.py PORT shot MATCH OUT.png      screenshot of that page

Chrome must run with --remote-debugging-port=PORT (and a non-default --user-data-dir).
"""
import base64, json, os, socket, struct, sys, time, urllib.request


class CDP:
    def __init__(self, port, ws_path):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=30)
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(
            f"GET {ws_path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nUpgrade: websocket\r\n"
            f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.s.recv(4096)
        self.buf = buf.split(b"\r\n\r\n", 1)[1]
        self.next_id = 1

    def _need(self, n):
        while len(self.buf) < n:
            chunk = self.s.recv(65536)
            if not chunk:
                raise EOFError("connection closed")
            self.buf += chunk

    def _send(self, obj):
        p = json.dumps(obj).encode()
        mask = os.urandom(4)
        if len(p) < 126:
            hdr = bytes([0x81, 0x80 | len(p)])
        elif len(p) < 65536:
            hdr = bytes([0x81, 0x80 | 126]) + struct.pack(">H", len(p))
        else:
            hdr = bytes([0x81, 0x80 | 127]) + struct.pack(">Q", len(p))
        self.s.sendall(hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(p)))

    def _recv(self):
        msg = b""
        while True:
            self._need(2)
            b1, b2 = self.buf[0], self.buf[1]
            n, off = b2 & 0x7F, 2
            if n == 126:
                self._need(4); n = struct.unpack(">H", self.buf[2:4])[0]; off = 4
            elif n == 127:
                self._need(10); n = struct.unpack(">Q", self.buf[2:10])[0]; off = 10
            self._need(off + n)
            msg += self.buf[off:off + n]
            self.buf = self.buf[off + n:]
            if b1 & 0x80:
                return json.loads(msg)

    def call(self, method, params):
        i = self.next_id; self.next_id += 1
        self._send({"id": i, "method": method, "params": params})
        while True:
            r = self._recv()
            if r.get("id") == i:
                if "error" in r:
                    raise RuntimeError(r["error"])
                return r["result"]


def targets(port):
    return json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list", timeout=10))


def main():
    port, mode, arg = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    if mode == "new":
        req = urllib.request.Request(f"http://127.0.0.1:{port}/json/new?{arg}", method="PUT")
        t = json.load(urllib.request.urlopen(req, timeout=10))
        time.sleep(float(sys.argv[5]) if len(sys.argv) > 5 else 3)
    else:
        t = next(x for x in targets(port) if x["type"] == "page" and arg in x["url"])
    c = CDP(port, t["webSocketDebuggerUrl"].split(f":{port}", 1)[1])
    if mode == "shot":
        data = c.call("Page.captureScreenshot", {"format": "png"})["data"]
        open(sys.argv[4], "wb").write(base64.b64decode(data))
        print("saved", sys.argv[4])
    else:
        r = c.call("Runtime.evaluate", {"expression": sys.argv[4], "returnByValue": True, "awaitPromise": True})
        print(r["result"].get("value"))


if __name__ == "__main__":
    main()
