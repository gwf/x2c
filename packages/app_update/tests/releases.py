"""Drive the imported client against a temporary, isolated HTTPS publisher."""
import hashlib
import http.server
import json
import os
from pathlib import Path
import platform
import ssl
import subprocess
import sys
import tempfile
import threading


def main(binary):
    output = subprocess.check_output([binary, "https://example.org/", "restart"], text=True)
    assert output.strip() == "resumed", output
    print("restart after client cleanup passed")
    mac = sys.platform == 'darwin'
    arch = platform.machine()
    if not mac:
        arch = {'x86_64': 'amd64', 'aarch64': 'arm64'}.get(arch, arch)
    name = f"probe-{'macos' if mac else 'linux'}-{arch}.{'zip' if mac else 'deb'}"
    candidate = b'test bytes'
    digest = hashlib.sha256(candidate).hexdigest()
    hits = []

    class Releases(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            hits.append(self.path)
            code = 200
            if self.path == '/elsewhere':
                body = b'unexpected redirected request'
            elif self.path.startswith('/downloads/'):
                if scenario == 'download-redirect':
                    code = 302
                body = b'corrupted in transit'
            else:
                release = dict(id='org.example.probe', homepage=homepage, version='1.11', build='1',
                               commit='2' * 40, sha256={name: digest},
                               downloads=[origin + '/downloads/probe/' + name])
                if scenario == 'refresh':
                    release.update(version='1.10.0', build='4')
                elif scenario in ('higher-build', 'shorter'):
                    release.update(version='1.10', build='15')
                elif scenario == 'current':
                    release.update(version='1.10.0', build='04', commit='1' * 40)
                elif scenario == 'older':
                    release.update(version='1.9', build='300')
                elif scenario == 'older-build':
                    release.update(version='1.10', build='3')
                elif scenario == 'bad-version':
                    release.update(version='12junk')
                elif scenario == 'wrong-id':
                    release.update(id='org.example.other')
                elif scenario == 'wrong-home':
                    release.update(homepage='https://other.example/apps/probe/')
                elif scenario == 'wrong-origin':
                    release.update(downloads=['https://other.example/downloads/probe/' + name])
                elif scenario == 'bad-digest':
                    release.update(sha256={name: 'invalid'})
                elif scenario == 'missing-digest':
                    del release['sha256']
                elif scenario == 'redirect':
                    code = 302
                body = b'{' if scenario == 'invalid-json' else json.dumps(release).encode()
            self.send_response(code)
            if code == 302:
                self.send_header('Location', origin + '/elsewhere')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with tempfile.TemporaryDirectory() as temporary:
        temp = Path(temporary)
        cert, key = temp / 'cert.pem', temp / 'key.pem'
        subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes',
                        '-subj', '/CN=localhost', '-addext', 'subjectAltName=IP:127.0.0.1',
                        '-days', '1', '-keyout', key, '-out', cert], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        with http.server.ThreadingHTTPServer(('127.0.0.1', 0), Releases) as server:
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.load_cert_chain(cert, key)
            server.socket = context.wrap_socket(server.socket, server_side=True)
            origin = f'https://127.0.0.1:{server.server_port}'
            homepage = origin + '/apps/probe/'
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                for scenario in ['current', 'available', 'refresh', 'older', 'older-build',
                                 'higher-build', 'shorter', 'wrong-id', 'wrong-home', 'invalid-json', 'redirect',
                                 'bad-version', 'wrong-origin', 'missing-digest', 'bad-digest',
                                 'download-redirect', 'tampered', 'close-during-check']:
                    hits.clear()
                    subprocess.run([binary, homepage, scenario], check=True,
                                   env={**os.environ, 'CURL_CA_BUNDLE': str(cert), 'NO_PROXY': '127.0.0.1'})
                    assert '/elsewhere' not in hits, scenario
                    if scenario not in ('tampered', 'download-redirect'):
                        assert all('/downloads/' not in path for path in hits), scenario
                    print(scenario, 'passed', flush=True)
            finally:
                server.shutdown()
                thread.join()


if __name__ == '__main__':
    main(sys.argv[1])
