// Serve one packaged snapshot. Never resolve request paths against the filesystem.
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';
import {existsSync, mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {createServer} from 'node:https';
import {isIPv4} from 'node:net';
import {networkInterfaces, tmpdir} from 'node:os';
import {extname, join, resolve} from 'node:path';
import {qr} from './qr.mjs';
import {pack, readPublic} from './package.mjs';

const preview = process.argv[2] === '--preview';
const [dir, address, port = '8443', extra] = process.argv.slice(preview ? 3 : 2);
if (!dir || extra !== undefined || !/^[1-9]\d{0,4}$/.test(port) || +port > 65535)
  throw Error('Specify a directory and a port between 1 and 65535. See x2c help web.');

const lan = Object.values(networkInterfaces()).flat().map(entry => entry.address)
  .filter(ip => isIPv4(ip) && /^(10|192\.168|172\.(1[6-9]|2\d|3[01]))\./.test(ip));
const ip = address ?? (lan.length === 1 ? lan[0] : undefined);
if (ip !== '127.0.0.1' && !lan.includes(ip))
  throw Error('Choose a local private IPv4 address: ' + [...lan, '127.0.0.1 (this machine only)'].join(', '));

function credentials() {
  // mkcert would create an untrusted CA if none existed.
  const ca = resolve(execFileSync('mkcert', ['-CAROOT'], {encoding:'utf8'}).trim());
  if (!['rootCA.pem', 'rootCA-key.pem'].every(name => existsSync(join(ca, name))))
    throw Error('Local hosting needs an existing mkcert CA trusted by the phone. No CA was created.');
  const temp = mkdtempSync(join(tmpdir(), 'x2c-site-'));
  try {
    execFileSync('mkcert', ['-cert-file', 'site.pem', '-key-file', 'key.pem', ip],
      {cwd:temp, env:{...process.env, CAROOT:ca}, stdio:'pipe'});
    return {cert:readFileSync(join(temp, 'site.pem')), key:readFileSync(join(temp, 'key.pem'))};
  } finally {
    rmSync(temp, {recursive:true, force:true});
  }
}

// On disk, expose only the files recorded by the generated worker.
function readRelease(dir) {
  const files = readPublic(dir);
  const list = files['worker.js']?.toString().match(/^const files = (\[.*\]);$/m);
  if (!list) throw Error('Expected a Home Screen package with a generated worker.js');
  const release = {'worker.js':files['worker.js']};
  for (const [name, digest] of JSON.parse(list[1])) {
    const bytes = files[name];
    if (!bytes || 'sha256-' + createHash('sha256').update(bytes).digest('base64') !== digest)
      throw Error('Missing or changed package asset: ' + name);
    release[name] = bytes;
  }
  return release;
}

const origin = new URL('https://' + ip + ':' + port);
const files = preview ? await pack(dir) : readRelease(dir);
const assets = new Map();
for (const [name, bytes] of Object.entries(files))
  assets.set(new URL(name, origin).pathname, bytes);
const types = {
  '.html':'text/html; charset=utf-8', '.js':'text/javascript', '.mjs':'text/javascript',
  '.css':'text/css', '.webmanifest':'application/manifest+json', '.json':'application/json',
  '.wasm':'application/wasm', '.png':'image/png', '.svg':'image/svg+xml', '.jpg':'image/jpeg',
  '.webp':'image/webp', '.woff2':'font/woff2', '.txt':'text/plain; charset=utf-8'
};
createServer(credentials(), (req, res) => {
  if (req.headers.host !== origin.host) return res.writeHead(400).end();
  if (!['GET','HEAD'].includes(req.method)) return res.writeHead(405).end();
  const path = req.url.split('?')[0];
  const name = path === '/' ? '/index.html' : path;
  const bytes = assets.get(name);
  if (!bytes) return res.writeHead(404).end();
  res.writeHead(200, {'Content-Type':types[extname(name)] || 'application/octet-stream',
    'Cache-Control':'no-store', 'Content-Length':bytes.length}).end(bytes);
}).listen(+port, ip, () => {
  console.log(origin.href);
  console.log(qr(origin.href));
  console.log(ip === '127.0.0.1' ? 'Loopback only.' : 'Open in Safari and choose Share > Add to Home Screen.');
  console.log('Press Ctrl+C to stop.');
});
