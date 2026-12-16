// Optional loopback check. Only this HTTPS client trusts the temporary certificate.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {once} from 'node:events';
import {copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {request} from 'node:https';
import {createServer} from 'node:net';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

const work = mkdtempSync(join(tmpdir(), 'x2c-host-'));
const tool = name => join(import.meta.dirname, 'home-screen', name + '.mjs');
const ip = '127.0.0.1';
const run = (cmd, ...args) => execFileSync(cmd, args, {cwd:work, stdio:'pipe'});
let host;
try {
  run('openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
      '-subj', '/CN=test', '-addext', 'subjectAltName=IP:' + ip,
      '-out', 'cert.pem', '-keyout', 'key.pem');
  mkdirSync(work + '/public/data', {recursive:true});
  copyFileSync(new URL('../../site/public/apple-touch-icon.png', import.meta.url), work + '/public/icon.png');
  writeFileSync(work + '/public/index.html', '<!doctype html><head><!-- home-screen --></head>');
  writeFileSync(work + '/public/app.webmanifest', '{"name":"Test","icons":[{"src":"icon.png"}]}');
  writeFileSync(work + '/public/data/test file.wasm', Buffer.from([0,97,115,109,1,0,0,0]));
  run(process.execPath, tool('package'), 'public', 'release');
  writeFileSync(work + '/release/extra.txt', 'not packaged');
  const args = [tool('host'), 'release', ip, 'cert.pem', 'key.pem'];
  const socket = createServer().listen(0, ip);
  await once(socket, 'listening');
  const port = socket.address().port;
  socket.close();
  await once(socket, 'close');
  host = spawn(process.execPath, [...args, String(port)], {cwd:work, stdio:['ignore','pipe','inherit']});
  const [line] = await once(host.stdout, 'data', {signal:AbortSignal.timeout(5000)});
  const url = line.toString().trim();
  assert.equal(url, 'https://' + ip + ':' + port + '/');
  const ca = readFileSync(work + '/cert.pem');
  function get(path, method = 'GET') {
    return new Promise((resolve, reject) => {
      request(url + path, {ca, method}, res => {
        const chunks = [];
        res.on('data', chunk => chunks.push(chunk));
        res.on('end', () => resolve({code:res.statusCode, type:res.headers['content-type'], body:Buffer.concat(chunks)}));
      }).on('error', reject).end();
    });
  }
  for (const [name, type] of Object.entries({'index.html':'text/html; charset=utf-8',
       'worker.js':'text/javascript', 'app.webmanifest':'application/manifest+json',
       'icon.png':'image/png', 'data/test file.wasm':'application/wasm'})) {
    const response = await get(name === 'index.html' ? '?launch' : name);
    assert.equal(response.code, 200);
    assert.equal(response.type, type);
    assert.deepEqual(response.body, readFileSync(work + '/release/' + name));
  }
  assert.equal((await get('', 'HEAD')).body.length, 0);
  assert.equal((await get('', 'POST')).code, 405);
  for (const name of ['extra.txt','key.pem','data/']) assert.equal((await get(name)).code, 404);
  host.kill();
  await once(host, 'exit');
  host = null;
  for (const [address, error] of [['0.0.0.0', /private LAN/], ['192.168.1.2', /does not cover/]])
    assert.throws(() => run(process.execPath, tool('host'), 'release', address, 'cert.pem', 'key.pem'), error);
  writeFileSync(work + '/release/index.html', 'changed');
  assert.throws(() => run(process.execPath, ...args), /changed package asset/);
  console.log('HTTPS package, types, file boundaries, address and digest checks passed.');
} finally {
  host?.kill();
  rmSync(work, {recursive:true, force:true});
}
