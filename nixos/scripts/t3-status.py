"""Tells the quickshell bar (modules/T3Agents.qml) whether a T3 Code agent is running on this machine.

GET / on the tailnet address returns {"running": N}, N being the runs T3 has in status "running".
It reads T3's own state database read-only, so it needs no login to the T3 server.
"""
import json
import sqlite3
import subprocess
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

DB = Path.home() / ".t3/userdata/statev2.sqlite"
PORT = 3774


def running():
    try:
        db = sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=1)
        try:
            return db.execute("select count(*) from orchestration_v2_projection_runs where status = 'running'").fetchone()[0]
        finally:
            db.close()
    except sqlite3.Error:
        return 0


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = json.dumps({"running": running()}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


ip = subprocess.run(["tailscale", "ip", "-4"], capture_output=True, text=True, check=True).stdout.split()[0]
HTTPServer((ip, PORT), Handler).serve_forever()
