"""Serve the built assets on loopback. No uploads or request logging."""
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import signal
import subprocess
import sys

root = Path(__file__).resolve().parent
pidfile = root.parent / 'builds' / '.lab-server.pid'
address = '127.0.0.1:48762'
types = {'index.html':'text/html', 'panel.html':'text/html',
         'device.wasm':'application/wasm', 'device.js':'text/javascript',
         'marker.js':'text/javascript','notes.wav':'audio/wav','host.js':'text/javascript',
         'file-picker.mjs':'text/javascript'}

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        name = 'index.html' if self.path == '/' else self.path[1:]
        if self.headers.get('Host') != address or name not in types:
            self.send_error(404)
            return
        data = (root.parent / 'builds' / 'device-lab' / name).read_bytes()
        self.send_response(200)
        self.send_header('Content-Type', types[name])
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Frame-Options', 'SAMEORIGIN')
        self.send_header('Cross-Origin-Resource-Policy', 'same-origin')
        self.end_headers()
        if self.command == 'GET':
            self.wfile.write(data)
    do_HEAD = do_GET

if sys.argv[1:] == ['stop']:
    pid = int(pidfile.read_text())
    command = subprocess.check_output(['ps','-p',str(pid),'-o','command='],text=True).strip()
    if not command.endswith(' '+str(root / 'serve.py')+' run'):
        sys.exit('Server identity mismatch. No action taken.')
    os.kill(pid,signal.SIGTERM)
elif sys.argv[1:] == ['run']:
    with ThreadingHTTPServer(('127.0.0.1',48762),Handler) as server:
        pidfile.write_text(str(os.getpid()))
        print('http://'+address+'/',flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
else:
    sys.exit('Use the run or stop command in README.md')
