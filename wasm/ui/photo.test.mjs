import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {setImmediate} from 'node:timers/promises';

const read = name => readFileSync(new URL(name, import.meta.url), 'utf8');
const host = read('../../packages/x2cui/web/file-picker.mjs') + '\n' + read('photo.mjs');
const stubs = 'export const navigator = {}; const createImageBitmap = (...args) => navigator.decode(...args);';
const {bindPhoto, photoImports, navigator} = await import('data:text/javascript,' + encodeURIComponent(host + '\n' + stubs));

function setup(t, showPicker) {
  let input, buffer = new ArrayBuffer(1024);
  const activation = {isActive:true};
  navigator.userActivation = activation;
  const decode = t.mock.fn();
  navigator.decode = decode;
  const doc = {
    body:{append() {}},
    createElement:tag => ({
      ownerDocument:doc,
      append(element) { input = element; },
      remove() { input = null; },
      toggleAttribute() {},
      showPicker,
      click() { assert.equal(tag, 'input'); },
      getContext:() => ({
        drawImage() {},
        getImageData:(x, y, w, h) => ({data:new Uint8Array(w * h * 4).fill(123)})
      })
    })
  };
  const env = {};
  const dispose = bindPhoto(env, () => buffer, {ownerDocument:doc, focus() {}});
  assert.deepEqual(Object.keys(env).sort(), [...photoImports].sort());
  function pick(file) {
    assert.equal(env.x2c_photo_start(), 1);
    assert.equal(input.accept, 'image/jpeg,image/png');
    assert.equal(input.multiple, false);
    input.files = [file];
    input.onchange();
    assert.equal(input, null);
  }
  return {env, activation, decode, pick, dispose, input:() => input, grow:() => buffer = new ArrayBuffer(4096)};
}

const jpeg = new Blob([new Uint8Array([
  255,216,255,225,0,4,0,0,255,194,0,8,8,1,144,3,32,3
])]);

test('browser picker without activation, pending, cancellation and retry', t => {
  const {env, activation, input, dispose} = setup(t);
  activation.isActive = false;
  assert.equal(env.x2c_photo_start(), 1);
  const chooser = input();
  assert.equal(env.x2c_photo_start(), 1);
  assert.equal(input(), chooser);
  assert.equal(env.x2c_photo_read(64, 16, 16, 4), 0);
  chooser.oncancel();
  assert.equal(env.x2c_photo_status(), -6);
  assert.equal(env.x2c_photo_start(), 1);
  chooser.oncancel();
  assert.equal(env.x2c_photo_status(), 1);
  dispose();
  assert.equal(input(), null);
  assert.equal(env.x2c_photo_status(), 0);
});

test('browser refusal ends the pending photo request', t => {
  const {env, input} = setup(t, () => { throw new DOMException('Denied', 'NotAllowedError'); });
  assert.equal(env.x2c_photo_start(), -2);
  assert.equal(env.x2c_photo_status(), -2);
  assert.equal(input(), null);
});

test('orientation, bounded RGBA, memory growth and stop', async t => {
  const {env, decode, pick, grow} = setup(t);
  let closed = false;
  decode.mock.mockImplementation(() => ({width:400, height:800, close() { closed = true; }}));
  pick(jpeg);
  await setImmediate();
  assert.equal(env.x2c_photo_status(), 2);
  assert.equal(closed, true);
  assert.equal(decode.mock.calls[0].arguments[1].imageOrientation, 'from-image');
  assert.equal(env.x2c_photo_read(64, 32, 32, 4), -4);
  const buffer = grow();
  assert.equal(env.x2c_photo_read(64, 641, 32, 4), -4);
  assert.equal(env.x2c_photo_read(64, 32, 32, 60), -4);
  assert.equal(env.x2c_photo_read(64n, 32, 32, 4n), 1);
  assert.deepEqual([...new Int32Array(buffer, 4, 4)], [16,32,400,800]);
  assert.ok(new Uint8Array(buffer, 64, 2048).every(value => value === 123));
  assert.equal(new Uint8Array(buffer)[2112], 0);
  env.x2c_photo_stop();
  assert.equal(env.x2c_photo_read(64, 32, 32, 4), 0);
});

test('reject invalid or oversized images before decoding', async t => {
  const {env, decode, pick} = setup(t);
  const png = new Blob([new Uint8Array([
    137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,32,0,0,0,32,0
  ])]);
  for (const [file, status] of [[{size:16777217}, -7], [png, -7], [new Blob(['abc']), -8],
                               [new Blob(['<svg/>']), -8], [jpeg.slice(0, 12), -8]]) {
    pick(file);
    await setImmediate();
    assert.equal(env.x2c_photo_status(), status);
  }
  assert.equal(decode.mock.callCount(), 0);
});

test('disposal during decode closes late bitmap', async t => {
  const {env, decode, pick, dispose} = setup(t);
  const pending = Promise.withResolvers();
  decode.mock.mockImplementation(() => pending.promise);
  pick(jpeg);
  await setImmediate();
  dispose();
  let closed = false;
  pending.resolve({width:800, height:400, close() { closed = true; }});
  await setImmediate();
  assert.equal(closed, true);
  assert.equal(env.x2c_photo_status(), 0);
});
