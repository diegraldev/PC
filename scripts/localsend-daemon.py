#!/usr/bin/env python3
"""Lightweight LocalSend v2 daemon + CLI sender for CachyOS/Quickshell.
- UDP multicast discovery on 224.0.0.167:53317
- HTTPS (self-signed) LocalSend v2 server on :53317
- Auto-receives files into ~/Downloads/LocalSend with interactive notification
- CLI: localsend-daemon.py send <ip> <port> <protocol> [filepath]
"""
import hashlib, http.server, json, mimetypes, os, socket, ssl, struct, subprocess, sys, threading, time, urllib.parse, urllib.request, uuid

MCAST_GRP = "224.0.0.167"
PORT = 53317
SAVE_DIR = os.path.expanduser("~/Downloads/LocalSend")
STATE_DIR = os.path.expanduser("~/.local/share/localsend-daemon")
PEERS_FILE = "/tmp/localsend-peers.json"
ALIAS = f"CachyOS ({os.environ.get('USER', 'diegral')})"
FINGERPRINT = hashlib.sha256(f"{socket.gethostname()}-cachyos-ls".encode()).hexdigest()[:32]

os.makedirs(SAVE_DIR, exist_ok=True)
os.makedirs(STATE_DIR, exist_ok=True)

peers = {}
peers_lock = threading.Lock()
sessions = {}


def ensure_cert():
    cert = os.path.join(STATE_DIR, "cert.pem")
    key = os.path.join(STATE_DIR, "key.pem")
    if not (os.path.exists(cert) and os.path.exists(key)):
        subprocess.run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048",
            "-keyout", key, "-out", cert, "-days", "3650", "-nodes",
            "-subj", "/CN=LocalSend"
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return cert, key


def local_ips():
    ips = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ips.add(s.getsockname()[0])
        s.close()
    except Exception:
        pass
    return ips


def save_peers():
    now = time.time()
    with peers_lock:
        active = [
            v for v in peers.values()
            if now - v.get("_ts", 0) < 35
        ]
        out = [{k: v for k, v in p.items() if k != "_ts"} for p in active]
    try:
        tmp = PEERS_FILE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(out, f)
        os.replace(tmp, PEERS_FILE)
    except Exception:
        pass


def announce_payload(announce=True):
    return json.dumps({
        "alias": ALIAS,
        "version": "2.1",
        "deviceModel": "MSI Pulse GL66",
        "deviceType": "laptop",
        "fingerprint": FINGERPRINT,
        "port": PORT,
        "protocol": "https",
        "download": False,
        "announce": announce,
    }).encode("utf-8")


def notify_received(filename, sender):
    def _run():
        try:
            res = subprocess.run(
                [
                    "notify-send", "-a", "LocalSend", "-i", "folder-download",
                    "-A", "open=Open Folder",
                    "LocalSend · File Received",
                    f"{filename} (from {sender})"
                ],
                capture_output=True, text=True, timeout=15
            )
            if res.stdout.strip() == "open":
                subprocess.Popen(["luciole", SAVE_DIR], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
    threading.Thread(target=_run, daemon=True).start()


class LocalSendHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send_json(self, code, obj):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/api/localsend/v2/info"):
            self._send_json(200, {
                "alias": ALIAS,
                "version": "2.1",
                "deviceModel": "MSI Pulse GL66",
                "deviceType": "laptop",
                "fingerprint": FINGERPRINT,
                "download": False,
            })
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        clen = int(self.headers.get("Content-Length", "0") or "0")

        if parsed.path == "/api/localsend/v2/register":
            raw = self.rfile.read(clen) if clen > 0 else b"{}"
            try:
                info = json.loads(raw.decode("utf-8"))
                fp = info.get("fingerprint", "")
                if fp and fp != FINGERPRINT:
                    with peers_lock:
                        peers[fp] = {
                            "alias": info.get("alias", self.client_address[0]),
                            "ip": self.client_address[0],
                            "port": int(info.get("port", PORT)),
                            "protocol": info.get("protocol", "https"),
                            "deviceModel": info.get("deviceModel", ""),
                            "deviceType": info.get("deviceType", "desktop"),
                            "fingerprint": fp,
                            "_ts": time.time(),
                        }
                    save_peers()
            except Exception:
                pass
            self._send_json(200, {
                "alias": ALIAS,
                "version": "2.1",
                "deviceModel": "MSI Pulse GL66",
                "deviceType": "laptop",
                "fingerprint": FINGERPRINT,
                "download": False,
            })
            return

        if parsed.path == "/api/localsend/v2/prepare-upload":
            raw = self.rfile.read(clen) if clen > 0 else b"{}"
            try:
                data = json.loads(raw.decode("utf-8"))
                sid = str(uuid.uuid4())
                sender = data.get("info", {}).get("alias", self.client_address[0])
                files_in = data.get("files", {})
                tokens = {}
                meta = {}
                for fid, finfo in files_in.items():
                    tok = uuid.uuid4().hex
                    tokens[fid] = tok
                    meta[fid] = {
                        "token": tok,
                        "fileName": os.path.basename(finfo.get("fileName", f"file_{fid}")),
                        "sender": sender,
                    }
                sessions[sid] = meta
                self._send_json(200, {"sessionId": sid, "files": tokens})
            except Exception:
                self.send_response(400)
                self.end_headers()
            return

        if parsed.path == "/api/localsend/v2/upload":
            qs = urllib.parse.parse_qs(parsed.query)
            sid = qs.get("sessionId", [""])[0]
            fid = qs.get("fileId", [""])[0]
            tok = qs.get("token", [""])[0]
            meta = sessions.get(sid, {}).get(fid)
            if not meta or meta["token"] != tok:
                self.send_response(403)
                self.end_headers()
                return
            fname = meta["fileName"]
            dest = os.path.join(SAVE_DIR, fname)
            base, ext = os.path.splitext(dest)
            n = 1
            while os.path.exists(dest):
                dest = f"{base}_{n}{ext}"
                n += 1
            remaining = clen
            with open(dest, "wb") as out:
                while remaining > 0:
                    chunk = self.rfile.read(min(65536, remaining))
                    if not chunk:
                        break
                    out.write(chunk)
                    remaining -= len(chunk)
            self.send_response(200)
            self.end_headers()
            notify_received(os.path.basename(dest), meta["sender"])
            return

        if parsed.path == "/api/localsend/v2/cancel":
            qs = urllib.parse.parse_qs(parsed.query)
            sid = qs.get("sessionId", [""])[0]
            sessions.pop(sid, None)
            self.send_response(200)
            self.end_headers()
            return

        self.send_response(404)
        self.end_headers()


def multicast_loop():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    except Exception:
        pass
    sock.bind(("", PORT))
    mreq = struct.pack("4sl", socket.inet_aton(MCAST_GRP), socket.INADDR_ANY)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
    sock.settimeout(2.0)

    def broadcaster():
        tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        tx.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
        while True:
            try:
                tx.sendto(announce_payload(True), (MCAST_GRP, PORT))
                save_peers()
            except Exception:
                pass
            time.sleep(4.0)

    threading.Thread(target=broadcaster, daemon=True).start()
    my_ips = local_ips()

    while True:
        try:
            data, addr = sock.recvfrom(4096)
            info = json.loads(data.decode("utf-8"))
            fp = info.get("fingerprint", "")
            if not fp or fp == FINGERPRINT:
                continue
            ip = addr[0]
            if ip in my_ips and int(info.get("port", PORT)) == PORT:
                continue
            with peers_lock:
                peers[fp] = {
                    "alias": info.get("alias", ip),
                    "ip": ip,
                    "port": int(info.get("port", PORT)),
                    "protocol": info.get("protocol", "https"),
                    "deviceModel": info.get("deviceModel", ""),
                    "deviceType": info.get("deviceType", "desktop"),
                    "fingerprint": fp,
                    "_ts": time.time(),
                }
            save_peers()
            if info.get("announce", False):
                try:
                    sock.sendto(announce_payload(False), (ip, PORT))
                except Exception:
                    pass
        except socket.timeout:
            save_peers()
        except Exception:
            pass


def send_file_cli(ip, port, proto, filepath=None):
    if not filepath:
        res = subprocess.run(
            ["zenity", "--file-selection", "--title=Send file via LocalSend"],
            capture_output=True, text=True
        )
        filepath = res.stdout.strip()
        if not filepath or not os.path.isfile(filepath):
            return
    fname = os.path.basename(filepath)
    fsize = os.path.getsize(filepath)
    mime = mimetypes.guess_type(filepath)[0] or "application/octet-stream"
    fid = "file1"

    ctx = ssl._create_unverified_context()
    base_url = f"{proto}://{ip}:{port}"
    prep_body = json.dumps({
        "info": {
            "alias": ALIAS,
            "version": "2.1",
            "deviceModel": "MSI Pulse GL66",
            "deviceType": "laptop",
            "fingerprint": FINGERPRINT,
            "port": PORT,
            "protocol": "https",
            "download": False,
        },
        "files": {
            fid: {
                "id": fid,
                "fileName": fname,
                "size": fsize,
                "fileType": mime,
            }
        }
    }).encode("utf-8")

    try:
        req = urllib.request.Request(
            f"{base_url}/api/localsend/v2/prepare-upload",
            data=prep_body,
            headers={"Content-Type": "application/json"},
            method="POST"
        )
        with urllib.request.urlopen(req, context=ctx, timeout=45) as resp:
            prep_res = json.loads(resp.read().decode("utf-8"))
        sid = prep_res["sessionId"]
        tok = prep_res["files"][fid]

        with open(filepath, "rb") as f:
            file_bytes = f.read()
        up_url = f"{base_url}/api/localsend/v2/upload?sessionId={urllib.parse.quote(sid)}&fileId={fid}&token={urllib.parse.quote(tok)}"
        up_req = urllib.request.Request(
            up_url,
            data=file_bytes,
            headers={"Content-Type": "application/octet-stream", "Content-Length": str(len(file_bytes))},
            method="POST"
        )
        with urllib.request.urlopen(up_req, context=ctx, timeout=120) as resp:
            resp.read()
        subprocess.Popen(["notify-send", "-a", "LocalSend", "-i", "document-send", "LocalSend · Sent", f"Sent {fname} to {ip}"])
    except Exception as e:
        subprocess.Popen(["notify-send", "-a", "LocalSend", "-i", "dialog-error", "LocalSend · Failed", f"Could not send {fname}: {e}"])


def main():
    if len(sys.argv) >= 2 and sys.argv[1] == "send":
        ip = sys.argv[2]
        port = int(sys.argv[3]) if len(sys.argv) > 3 else PORT
        proto = sys.argv[4] if len(sys.argv) > 4 else "https"
        fpath = sys.argv[5] if len(sys.argv) > 5 else None
        send_file_cli(ip, port, proto, fpath)
        return

    save_peers()
    threading.Thread(target=multicast_loop, daemon=True).start()
    cert, key = ensure_cert()
    httpd = http.server.ThreadingHTTPServer(("0.0.0.0", PORT), LocalSendHandler)
    if os.path.exists(cert) and os.path.exists(key):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(certfile=cert, keyfile=key)
        httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
