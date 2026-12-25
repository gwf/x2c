import {test} from 'node:test';
import assert from 'node:assert/strict';
import {bindCamera, cameraImports} from './camera.mjs';

const flush = () => new Promise(resolve => setImmediate(resolve));

function stream(facingMode) {
  const track = {stops:0, stop() { this.stops++; }, getSettings:() => ({facingMode})};
  return {track, getTracks:() => [track], getVideoTracks:() => [track]};
}

function setup(t, getUserMedia, callbacks = true) {
  const video = {
    readyState:2, currentTime:0, videoWidth:1280, videoHeight:720,
    async play() {}, pause() { this.paused = true; }
  };
  if (callbacks) {
    video.requestVideoFrameCallback = fn => { video.present = fn; return 0; };
    video.cancelVideoFrameCallback = () => { video.present = null; };
  }
  let color = 0;
  const canvas = {getContext:() => ({
    canvas,
    drawImage(v, x, y, w, h) {
      assert.equal(v, video);
      assert.deepEqual([x,y,w,h], [0,0,canvas.width,canvas.height]);
    },
    getImageData:() => ({data:new Uint8ClampedArray(canvas.width * canvas.height * 4).fill(++color)})
  })};
  const doc = Object.assign(new EventTarget(), {
    hidden:false, createElement:name => ({video,canvas})[name]
  });
  const nav = {userActivation:{isActive:true}, mediaDevices:{getUserMedia}};
  const restore = [];
  for (const [key,value] of Object.entries({window:new EventTarget(), document:doc, navigator:nav})) {
    const previous = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.defineProperty(globalThis, key, {value, configurable:true});
    restore.push(() => {
      if (previous) Object.defineProperty(globalThis, key, previous);
      else delete globalThis[key];
    });
  }
  const env = {}, memory = new WebAssembly.Memory({initial:16});
  const cleanup = bindCamera(env, () => memory.buffer);
  t.after(() => {
    cleanup();
    for (const reset of restore) reset();
  });
  assert.deepEqual(Object.keys(env).sort(), [...cameraImports].sort());
  return {env, video, memory, cleanup};
}

test('browser denial and retry without activation, camera-only constraints and negotiated facing', async t => {
  const requests = [], front = stream('user'), rear = stream('environment'), unknown = stream();
  const {env, video} = setup(t, async options => {
    requests.push(options);
    if (requests.length === 1) throw new DOMException('Denied', 'NotAllowedError');
    return [front,rear,unknown][requests.length - 2];
  });
  assert.equal(env.x2c_camera_status(), 0);
  assert.equal(env.x2c_camera_start(2), -4);
  navigator.userActivation.isActive = false;
  assert.equal(env.x2c_camera_start(0), 1);
  await flush();
  assert.equal(env.x2c_camera_status(), -2);
  env.x2c_camera_start(1);
  await flush();
  assert.deepEqual(requests, ['user','environment'].map(ideal =>
    ({audio:false, video:{facingMode:{ideal}}})));
  assert.ok(video.muted && video.playsInline);
  assert.equal(env.x2c_camera_status(), 2);
  assert.equal(env.x2c_camera_facing(), 1);
  env.x2c_camera_start(1);
  assert.equal(front.track.stops, 1);
  await flush();
  assert.equal(env.x2c_camera_facing(), 2);
  env.x2c_camera_start(0);
  await flush();
  assert.equal(env.x2c_camera_facing(), 0);
  env.x2c_camera_stop();
  env.x2c_camera_stop();
  assert.equal(unknown.track.stops, 1);
  assert.equal(video.srcObject, null);
  assert.equal(video.present, null);
  delete navigator.mediaDevices;
  assert.equal(env.x2c_camera_start(1), -1);
});

test('a late grant cannot replace the current stream, and hiding the page releases it', async t => {
  const late = stream('user'), active = stream('environment');
  let grant;
  const {env, video} = setup(t, () => grant ? active : new Promise(resolve => { grant = resolve; }));
  env.x2c_camera_start(0);
  env.x2c_camera_start(1);
  await flush();
  grant(late);
  await flush();
  assert.equal(late.track.stops, 1);
  assert.equal(video.srcObject, active);
  document.hidden = true;
  document.dispatchEvent(new Event('visibilitychange'));
  assert.equal(active.track.stops, 1);
  assert.equal(env.x2c_camera_status(), -3);
  assert.equal(env.x2c_camera_facing(), 0);
  assert.equal(env.x2c_camera_start(0), -2);
});

test('bounded packed RGBA, resize, memory growth, frame freshness and interruption', async t => {
  const camera = stream();
  const {env, video, memory} = setup(t, () => camera);
  const frame = env.x2c_camera_frame;
  env.x2c_camera_start(0);
  await flush();
  for (const args of [[16,641,640,8],[16,0,640,8],[0,640,640,8],[16,640,640,12],
      [16,640,640,memory.buffer.byteLength-4],[200000,640,640,8]])
    assert.equal(frame(...args), -4);
  assert.equal(frame(16n,640,640,8n), 1);
  assert.deepEqual([...new Int32Array(memory.buffer,8,2)], [640,360]);
  const end = 16 + 640 * 360 * 4;
  assert.deepEqual([...new Uint8Array(memory.buffer,end-4,5)], [1,1,1,1,0]);
  assert.equal(frame(16,640,640,8), 0);
  memory.grow(1);
  video.videoWidth = 720;
  video.videoHeight = 1280;
  video.present();
  assert.equal(frame(16,640,320,8), 1);
  assert.deepEqual([...new Int32Array(memory.buffer,8,2)], [180,320]);
  assert.equal(new Uint8Array(memory.buffer)[16], 2);
  camera.track.onmute();
  assert.equal(frame(16,640,640,8), -3);
  assert.equal(camera.track.stops, 1);
});

test('fallback avoids repeated timestamps and cleanup releases a live stream', async t => {
  const camera = stream();
  const {env, video, cleanup} = setup(t, () => camera, false);
  env.x2c_camera_start(0);
  await flush();
  const frame = () => env.x2c_camera_frame(16,80,60,8);
  assert.equal(frame(), 1);
  assert.equal(frame(), 0);
  video.currentTime += 0.1;
  assert.equal(frame(), 1);
  cleanup();
  assert.equal(camera.track.stops, 1);
  assert.equal(env.x2c_camera_status(), 0);
});

test('an invalid security origin is unavailable even when the user did not deny access', async t => {
  const {env} = setup(t, async () => { throw new DOMException('Invalid security origin', 'SecurityError'); });
  assert.equal(env.x2c_camera_start(0), 1);
  await flush();
  assert.equal(env.x2c_camera_status(), -1);
});

test('hiding IDE output releases capture while the document stays visible', async t => {
  const camera = stream();
  const {env} = setup(t, () => camera);
  env.x2c_camera_start(1);
  await flush();
  window.dispatchEvent(new Event('x2c-output-hidden'));
  assert.equal(camera.track.stops, 1);
  assert.equal(env.x2c_camera_status(), -3);
  window.frameElement = {style:{visibility:'hidden'}};
  assert.equal(env.x2c_camera_start(0), -3);
});

test('player reads are bounded and ignore stale replies after stop or restart', t => {
  let close;
  t.after(() => close?.());
  setup(t, () => assert.fail('Sandbox tried to open its own camera'));
  const env = {}, messages = [];
  const port = {postMessage:message => messages.push(message), close() {}};
  let memory = new ArrayBuffer(64);
  close = bindCamera(env, () => memory, port);
  const frame = () => env.x2c_camera_frame(16n, 2, 1, 8n);
  assert.equal(env.x2c_camera_start(1), 1);
  const session = messages[0].session;
  port.onmessage({data:{session, status:2, facing:2}});
  assert.equal(env.x2c_camera_facing(), 2);
  assert.equal(env.x2c_camera_frame(16, 641, 1, 8), -4);
  assert.equal(frame(), 0);
  assert.equal(frame(), 0);
  assert.equal(messages.length, 2);
  const data = {session, status:2, facing:2, width:2, height:1, pixels:new Uint8Array(8).fill(27)};
  port.onmessage({data});
  memory = new ArrayBuffer(64);
  assert.equal(frame(), 1);
  assert.deepEqual([...new Uint32Array(memory, 8, 2)], [2,1]);
  assert.equal(new Uint8Array(memory)[23], 27);
  assert.equal(new Uint8Array(memory)[24], 0);
  env.x2c_camera_stop();
  port.onmessage({data});
  assert.equal(env.x2c_camera_status(), 0);
  assert.equal(env.x2c_camera_start(0), 1);
  port.onmessage({data});
  assert.equal(env.x2c_camera_status(), 1);
});
