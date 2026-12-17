// Serve a fixed set of public kit assets. The phone does all compilation.
import {createServer} from 'node:http';
import {readFileSync} from 'node:fs';
import {dirname, extname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {randomBytes} from 'node:crypto';
import {gzipSync} from 'node:zlib';

const here = dirname(fileURLToPath(import.meta.url));
const [, , sdk = resolve(here, 'try'), host = '127.0.0.1'] = process.argv;
const prefix = '/' + randomBytes(12).toString('hex') + '/';
const types = {'.html':'text/html; charset=utf-8', '.wasm':'application/wasm',
  '.mjs':'text/javascript', '.js':'text/javascript', '.x':'text/plain', '.txt':'text/plain'};
const files = new Map();
function add(url, file) {
  const body = readFileSync(file);
  const headers = {'Content-Type':types[extname(file)] || 'application/octet-stream',
    'Cache-Control':'private, max-age=1200'};
  const gzip = file.endsWith('.wasm') ? gzipSync(body, {level:3}) : null;
  files.set(prefix + url, {body, gzip, headers});
}
for (const file of ['index.html','phone.mjs','worker.mjs','memory.mjs','counter.x','app.html'])
  add(file === 'index.html' ? '' : file, resolve(here, file));
for (const file of ['compiler.wasm','translate.mjs','project.mjs','engine.mjs','execute.mjs','sysroot.gz',
  'interfaces.gz','ui/interfaces.gz',
  'clang/bundle.js','clang/llvm-resources.tar','clang/llvm.core.wasm','clang/llvm.core2.wasm',
  'clang/llvm.core3.wasm','clang/llvm.core4.wasm','ui/toolchain.mjs','ui/host.mjs',
  'ui/notices.txt','ui/headers.gz','ui/libraries.gz','ui/helper.gz'])
  add('try/' + file, resolve(sdk, file));

const events = /^(browser|edited|queries|bytes|count|matched|mismatch|visible|stop|(begin-|failed-)?(probe|translate|compile|link|start))$/;
let origin;
const server = createServer(async (req, res) => {
  const file = files.get(req.url);
  if (req.method === 'GET' && file) {
    const gzip = file.gzip && /\bgzip\b/.test(req.headers['accept-encoding']);
    const body = gzip ? file.gzip : file.body;
    if (gzip) res.setHeader('Content-Encoding', 'gzip');
    res.setHeader('Content-Length', body.length);
    return res.writeHead(200, file.headers).end(body);
  }
  if (req.method !== 'POST' || req.url !== prefix + 'result' || req.headers.origin !== origin)
    return res.writeHead(404).end();
  try {
    let data = '';
    for await (const chunk of req) {
      data += chunk;
      if (data.length > 512) throw Error();
    }
    const [run, event, ...values] = JSON.parse(data);
    if (typeof event !== 'string' || !events.test(event) || ![run,...values].every(Number.isSafeInteger))
      throw Error();
    console.log(new Date().toISOString(), run, event, ...values);
    res.writeHead(204).end();
  } catch { res.writeHead(400).end(); }
});
server.listen(0, host, () => {
  origin = 'http://' + host + ':' + server.address().port;
  console.log(origin + prefix);
  console.log('Test server ready for 20 minutes. Press Control-C to stop.');
  console.log('UTC time, run number, event and measurements');
  console.log('Browser flags are Memory64, JSPI, WebGL 2, gzip and base64.');
  console.log('Build stages report milliseconds, then Wasm memory sizes in bytes.');
  console.log('Count records a button response. Matched confirms the keyboard check.');
  setTimeout(() => { server.close(); server.closeAllConnections(); }, 1200000);
});
