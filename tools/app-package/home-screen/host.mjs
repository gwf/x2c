// Serve one packaged snapshot. Never resolve request paths against the filesystem.
import {createHash, X509Certificate} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:https';
import {isIPv4} from 'node:net';
import {extname} from 'node:path';
import {readPublic} from './package.mjs';

const [dir, ip, certFile, keyFile, port = '8443', extra] = process.argv.slice(2);
if (!keyFile || extra !== undefined || !/^[1-9]\d{0,4}$/.test(port) || +port > 65535)
  throw Error('Usage: node host.mjs RELEASE LOCAL_IPV4 CERT.pem KEY.pem [PORT]');
if (!isIPv4(ip) || !/^(10|192\.168|172\.(1[6-9]|2\d|3[01])|127)\./.test(ip))
  throw Error('Use a private LAN IPv4 address or loopback for machine-only tests.');

const cert = readFileSync(certFile);
const leaf = new X509Certificate(cert);
if (!leaf.checkIP(ip)) throw Error('Site certificate does not cover ' + ip);
if (Date.now() < leaf.validFromDate || Date.now() > leaf.validToDate)
  throw Error('Site certificate is outside its validity period.');

const origin = new URL('https://' + ip + ':' + port);
// Use the asset list emitted by bundle.mjs, without executing the worker.
const files = readPublic(dir);
const list = files['worker.js']?.toString().match(/^const files = (\[.*\]);$/m);
if (!list) throw Error('Expected a Home Screen package with a generated worker.js');
const assets = new Map([['/worker.js', files['worker.js']]]);
for (const [name, digest] of JSON.parse(list[1])) {
  const bytes = files[name];
  if (!bytes || 'sha256-' + createHash('sha256').update(bytes).digest('base64') !== digest)
    throw Error('Missing or changed package asset: ' + name);
  assets.set(new URL(name, origin).pathname, bytes);
}
const types = {
  '.html':'text/html; charset=utf-8', '.js':'text/javascript', '.mjs':'text/javascript',
  '.css':'text/css', '.webmanifest':'application/manifest+json', '.json':'application/json',
  '.wasm':'application/wasm', '.png':'image/png', '.svg':'image/svg+xml', '.jpg':'image/jpeg',
  '.webp':'image/webp', '.woff2':'font/woff2', '.txt':'text/plain; charset=utf-8'
};
createServer({cert, key:readFileSync(keyFile)}, (req, res) => {
  if (req.headers.host !== origin.host) return res.writeHead(400).end();
  if (!['GET','HEAD'].includes(req.method)) return res.writeHead(405).end();
  const path = req.url.split('?')[0];
  const name = path === '/' ? '/index.html' : path;
  const bytes = assets.get(name);
  if (!bytes) return res.writeHead(404).end();
  res.writeHead(200, {'Content-Type':types[extname(name)] || 'application/octet-stream',
    'Cache-Control':'no-store', 'Content-Length':bytes.length}).end(bytes);
}).listen(+port, ip, () => console.log(origin.href));
