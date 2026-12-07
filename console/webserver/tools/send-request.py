#!/usr/bin/env python3
"""Send a raw request file to a freshly started webserver and print the
response bytes to stdout. Usage: send-request.py PORT REQUEST_FILE"""
import socket
import subprocess
import sys
import time

port = int(sys.argv[1])
req_path = sys.argv[2]

with open(req_path, 'rb') as f:
    request_bytes = f.read()

proc = subprocess.Popen(
    ['./webserver', str(port), 'www'],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
time.sleep(0.3)
try:
    s = socket.create_connection(('127.0.0.1', port), timeout=3)
    s.sendall(request_bytes)
    data = b''
    while True:
        chunk = s.recv(4096)
        if not chunk:
            break
        data += chunk
    s.close()
    sys.stdout.buffer.write(data)
finally:
    proc.terminate()
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        proc.kill()
