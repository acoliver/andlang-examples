#!/usr/bin/env python3
"""Send a raw request file to a freshly started webserver and print the
response bytes to stdout. Usage: send-request.py REQUEST_FILE

The server is spawned with port 0 (OS-assigned) and reports its actual
port on stdout as "PORT <n>"; this client reads that line and connects.
This removes all port-management races from the harness."""
import socket
import subprocess
import sys
import time

req_path = sys.argv[1]

with open(req_path, 'rb') as f:
    request_bytes = f.read()

proc = subprocess.Popen(
    ['./webserver', '0', 'www'],
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
)

data = b''
try:
    # Read the "PORT <n>" line (block until the server prints it).
    port_line = proc.stdout.readline()
    if not port_line:
        print("server produced no port line", file=sys.stderr)
        sys.exit(1)
    port = int(port_line.split()[1])

    s = None
    deadline = time.time() + 3.0
    while time.time() < deadline:
        try:
            s = socket.create_connection(('127.0.0.1', port), timeout=1)
            break
        except (ConnectionRefusedError, OSError):
            if proc.poll() is not None:
                print(f"server exited early (rc={proc.returncode})", file=sys.stderr)
                sys.exit(1)
            time.sleep(0.05)
    if s is None:
        print("connect timed out after 3s", file=sys.stderr)
        sys.exit(1)
    s.sendall(request_bytes)
    # Signal end-of-request: shutdown our write side so a keep-alive
    # server sees EOF on its next read and closes cleanly. Without this,
    # a keep-alive response would hang the client waiting for EOF that
    # never comes (the server is waiting for a second request).
    s.shutdown(socket.SHUT_WR)
    while True:
        chunk = s.recv(4096)
        if not chunk:
            break
        data += chunk
    s.close()
    sys.stdout.buffer.write(data)
    if not data:
        print("empty response", file=sys.stderr)
        sys.exit(1)
finally:
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.kill()
