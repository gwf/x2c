// Optional loopback check. Only this HTTPS client trusts the temporary certificate.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {createInterface} from 'node:readline';
import {once} from 'node:events';
import {copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {request} from 'node:https';
import {createServer} from 'node:net';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';

const work = mkdtempSync(join(tmpdir(), 'x2c-host-'));
const x2c = resolve(process.argv[2] ?? join(import.meta.dirname, '../../builds/0/x2c'));
const ip = '127.0.0.1';
const env = {...process.env, CAROOT:work};
const run = (cmd, ...args) => execFileSync(cmd, args, {cwd:work, env, stdio:'pipe'});
let host;
try {
  mkdirSync(work + '/public/data', {recursive:true});
  copyFileSync(new URL('../../site/public/apple-touch-icon.png', import.meta.url), work + '/public/icon.png');
  writeFileSync(work + '/public/index.html', '<!doctype html><head><!-- home-screen --></head>');
  writeFileSync(work + '/public/app.webmanifest', '{"name":"Test","icons":[{"src":"icon.png"}]}');
  writeFileSync(work + '/public/data/test file.wasm', Buffer.from([0,97,115,109,1,0,0,0]));
  run(x2c, 'web', 'pack', 'public', 'release');
  writeFileSync(work + '/release/extra.txt', 'not packaged');
  const args = ['web', 'host', 'release', ip];
  assert.throws(() => run(x2c, ...args), /existing mkcert CA/);
  assert.ok(!existsSync(work + '/rootCA.pem'));
  // Initialize a disposable CA without installing it anywhere.
  run('mkcert', ip);
  cpSync(work + '/public', work + '/guide/demo', {recursive:true});
  cpSync(work + '/release', work + '/--pair', {recursive:true});
  writeFileSync(work + '/guide/index.html', 'Guide');
  writeFileSync(work + '/guide/private.txt', 'not public');
  for (const [op, ...inputs] of [['host', 'release'], ['preview', 'public'], ['host', './--pair'],
       ['preview', '--pair', 'guide'], ['host', '--pair', 'guide']]) {
    const paired = inputs[0] === '--pair';
    if (paired && op === 'preview') assert.ok(!existsSync(work + '/guide-offline'));
    if (paired && op === 'host') {
      cpSync(work + '/release', work + '/guide-offline', {recursive:true});
      writeFileSync(work + '/guide/demo/private.txt', 'not packaged');
    }
    const socket = createServer().listen(0, ip);
    await once(socket, 'listening');
    const port = socket.address().port;
    socket.close();
    await once(socket, 'close');
    host = spawn(x2c, ['web', op, ...inputs, ip, String(port)], {cwd:work, env, stdio:['ignore','pipe','inherit']});
    const lines = createInterface({input:host.stdout});
    const startup = [];
    const timeout = setTimeout(() => host.kill(), 10000);
    for await (const line of lines) {
      if (line.startsWith('Press Ctrl+C')) break;
      startup.push(line);
    }
    clearTimeout(timeout);
    const [url, ...qr] = startup.slice(0, -1);
    assert.equal(url, 'https://' + ip + ':' + port + '/');
    assert.equal(qr.length, 33);
    assert.ok(qr[4].includes('\u2588'));
    const ca = readFileSync(work + '/rootCA.pem');
    function get(path, method = 'GET') {
      return new Promise((resolve, reject) => {
        request(url + path, {ca, method}, res => {
          const chunks = [];
          res.on('data', chunk => chunks.push(chunk));
          res.on('end', () => resolve({code:res.statusCode, location:res.headers.location, type:res.headers['content-type'], body:Buffer.concat(chunks)}));
        }).on('error', reject).end();
      });
    }
    const prefix = paired ? 'guide-offline/' : '';
    if (paired) {
      const root = await get('');
      assert.equal(root.code, 302);
      assert.equal(root.location, '/guide/');
      assert.equal((await get('guide/')).body.toString(), 'Guide');
      assert.deepEqual((await get('guide/demo/')).body, readFileSync(work + '/public/index.html'));
      for (const path of ['worker.js', 'guide/worker.js', 'guide/demo/worker.js',
           'guide/private.txt', 'guide/demo/private.txt', 'guide-offline/extra.txt'])
        assert.equal((await get(path)).code, 404);
    }
    for (const [name, type] of Object.entries({'index.html':'text/html; charset=utf-8',
         'worker.js':'text/javascript', 'app.webmanifest':'application/manifest+json',
         'icon.png':'image/png', 'data/test file.wasm':'application/wasm'})) {
      const response = await get(prefix + (name === 'index.html' ? '?launch' : name));
      assert.equal(response.code, 200);
      assert.equal(response.type, type);
      assert.deepEqual(response.body, readFileSync(work + '/release/' + name));
    }
    assert.equal((await get('', 'HEAD')).body.length, 0);
    assert.equal((await get('', 'POST')).code, 405);
    for (const name of ['extra.txt','rootCA-key.pem','data/']) assert.equal((await get(name)).code, 404);
    host.kill();
    await once(host, 'exit');
    host = null;
  }
  assert.throws(() => run(x2c, 'web', 'host', 'release', '0.0.0.0'), /local private/);
  writeFileSync(work + '/release/index.html', 'changed');
  assert.throws(() => run(x2c, ...args), /changed package asset/);
  writeFileSync(work + '/guide-offline/icon.png', 'changed');
  assert.throws(() => run(x2c, 'web', 'host', '--pair', 'guide', ip), /changed package asset/);
  symlinkSync(work + '/guide', work + '/alias');
  assert.throws(() => run(x2c, 'web', 'preview', '--pair', 'alias', ip), /without symlinks/);
  console.log('Root and paired host and preview passed.');
  console.log('HTTPS package, types, file boundaries, address and digest checks passed.');
} finally {
  host?.kill();
  rmSync(work, {recursive:true, force:true});
}
