#!/usr/bin/env python3
"""Accept every redirected TCP connection from the lab network and log where it was really going and what it said.
Nothing is ever forwarded anywhere.
  catcher.py <log.jsonl> <port> [cert.pem key.pem]
- Plain HTTP: logs the request line, headers and the start of the body, and answers "204 No Content", which is
  also what Android's connectivity check wants, so the device believes it is online.
- TLS: logs the server name (SNI). With a certificate given, it then tries to finish the handshake with that
  self-signed certificate. A client that accepts it ("tls_accepted": true) does not check certificates at all;
  its request is then logged like plain HTTP.
- Anything else: logs the first bytes."""
import socket, struct, threading, time, json, sys, ssl
LOG, PORT = sys.argv[1], int(sys.argv[2])
CTX = None
if len(sys.argv) > 4:
    CTX = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); CTX.load_cert_chain(sys.argv[3], sys.argv[4])
    CTX.minimum_version = ssl.TLSVersion.TLSv1   # be as accepting as possible, to see what the client will take
    try: CTX.set_ciphers('ALL:@SECLEVEL=0')
    except ssl.SSLError: pass
SO_ORIGINAL_DST = 80
SLOTS = threading.BoundedSemaphore(32)   # at most 32 open connections, so a flood can't starve the Pi
LOCK = threading.Lock()

def sni(b):
    try:
        if b[0] != 0x16: return None
        p = 5 + 4 + 2 + 32; p += 1 + b[p]; p += 2 + struct.unpack('>H', b[p:p+2])[0]; p += 1 + b[p]
        end = p + 2 + struct.unpack('>H', b[p:p+2])[0]; p += 2
        while p + 4 <= end:
            t, l = struct.unpack('>HH', b[p:p+4]); p += 4
            if t == 0: return b[p+5:p+5+struct.unpack('>H', b[p+3:p+5])[0]].decode(errors='replace')
            p += l
    except Exception: return None

def read_http(s, first=b''):
    """Read one HTTP request (headers plus up to 4 KB of body)."""
    data = first
    while b'\r\n\r\n' not in data and len(data) < 16384:
        try: chunk = s.recv(4096)
        except Exception: break
        if not chunk: break
        data += chunk
    head, _, body = data.partition(b'\r\n\r\n')
    lines = head.split(b'\r\n')
    hdrs = {}
    for l in lines[1:]:
        k, _, v = l.partition(b':'); hdrs[k.strip().lower().decode(errors='replace')] = v.strip().decode(errors='replace')[:300]
    want = min(int(hdrs.get('content-length', '0') or 0), 4096)
    while len(body) < want:
        try: chunk = s.recv(4096)
        except Exception: break
        if not chunk: break
        body += chunk
    return {'http': lines[0][:300].decode(errors='replace'), 'host': hdrs.get('host'), 'headers': hdrs,
            'body': body[:4096].decode(errors='replace') if body else None}

def handle(c, peer):
    try:
        raw = c.getsockopt(socket.SOL_IP, SO_ORIGINAL_DST, 16); port, ip = struct.unpack('>H', raw[2:4])[0], socket.inet_ntoa(raw[4:8])
        c.settimeout(6); data = b''
        try: data = c.recv(4096, socket.MSG_PEEK)
        except Exception: pass
        rec = {'t': time.strftime('%H:%M:%S'), 'from': peer[0], 'dst': f'{ip}:{port}', 'tls_name': sni(data)}
        if data[:1] == b'\x16':
            if CTX:
                try:
                    t = CTX.wrap_socket(c, server_side=True); rec['tls_accepted'] = True; rec['tls_version'] = t.version()
                    rec.update(read_http(t))
                    if rec.get('http'): t.sendall(b'HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
                except Exception as e:
                    rec['tls_accepted'] = False; rec['tls_error'] = str(e)[:120]
        elif data[:4] in (b'GET ', b'POST', b'HEAD', b'PUT ', b'OPTI', b'DELE', b'PATC', b'CONN'):
            rec.update(read_http(c, c.recv(4096)))
            c.sendall(b'HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n')
        else:
            rec['first_bytes'] = data[:48].hex()
        with LOCK, open(LOG, 'a') as f: f.write(json.dumps(rec) + '\n')
    except Exception: pass
    finally:
        try: c.close()
        except Exception: pass
        SLOTS.release()

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('192.168.77.1', PORT)); s.listen(64)
while True:
    SLOTS.acquire()
    try: c, peer = s.accept()
    except Exception: SLOTS.release(); continue
    threading.Thread(target=handle, args=(c, peer), daemon=True).start()
