import assert from 'node:assert/strict';
import test from 'node:test';
import {bindSensors, sensorImports} from './sensors.mjs';

const flush = () => new Promise(resolve => setImmediate(resolve));

function setup(t) {
  const host = new EventTarget();
  const page = new EventTarget();
  const watches = new Map();
  const cleared = [];
  let id = 0;
  const geolocation = {
    watchPosition(position, error) {
      watches.set(id, {position, error});
      return id++;
    },
    clearWatch(id) { cleared.push(id); }
  };
  Object.assign(host, {document:page, navigator:{geolocation, userActivation:{isActive:true}},
    DeviceMotionEvent:{}, DeviceOrientationEvent:{}, screen:{orientation:{angle:0}}});
  globalThis.window = host;
  const memory = new WebAssembly.Memory({initial:1});
  const env = {};
  const close = bindSensors(env, () => memory.buffer);
  t.after(() => {
    close();
    delete globalThis.window;
  });
  assert.deepEqual(Object.keys(env).sort(), [...sensorImports].sort());
  const emit = (type, props) => host.dispatchEvent(Object.assign(new Event(type), props));
  const read = (kind, status) => {
    assert.equal(env['x2c_' + kind + '_read'](8n), status);
    return [...new Float64Array(memory.buffer, 8, kind === 'motion' ? 12 : 8)];
  };
  return {env, host, page, watches, cleared, emit, memory, close,
    location:status => read('location', status), motion:status => read('motion', status)};
}

const fix = {timestamp:123456, coords:{latitude:0, longitude:-110, accuracy:4,
  altitude:null, altitudeAccuracy:null, speed:0, heading:null}};

test('one shot releases watch zero and preserves the first fix across memory growth', t => {
  const {env, location, watches, cleared, memory} = setup(t);
  assert.equal(env.x2c_location_start(0), 1);
  location(1);
  watches.get(0).position(fix);
  watches.get(0).error({code:1});
  assert.deepEqual(cleared, [0]);
  memory.grow(1);
  assert.deepEqual(location(2), [0, -110, 4, 123456, NaN, NaN, 0, NaN]);
  env.x2c_location_stop();
  assert.ok(location(0).every(Number.isNaN));
  assert.deepEqual(cleared, [0]);
});

test('watch updates and terminal errors retire old callbacks', t => {
  const {env, location, watches, cleared} = setup(t);
  for (const [i, status] of [-2,-1,-5].entries()) {
    assert.equal(env.x2c_location_start(1), 1);
    watches.get(i).position(fix);
    assert.equal(location(2)[3], fix.timestamp);
    watches.get(i).position({...fix, timestamp:234567});
    assert.equal(location(2)[3], 234567);
    watches.get(i).error({code:i + 1});
    watches.get(i).position(fix);
    assert.ok(location(status).every(Number.isNaN));
  }
  assert.deepEqual(cleared, [0,1,2]);
});

test('invalid parameters and missing APIs fail, inactive requests reach the browser', t => {
  const {env, host, watches} = setup(t);
  assert.equal(env.x2c_location_start(2), -4);
  for (const pointer of [0, 1, -8, 65536 - 56, 2n**62n]) {
    assert.equal(env.x2c_motion_read(pointer), -4);
    assert.equal(env.x2c_location_read(pointer), -4);
  }
  host.navigator.userActivation.isActive = false;
  assert.equal(env.x2c_location_start(0), 1);
  assert.equal(watches.size, 1);
  assert.equal(env.x2c_motion_start(), 1);
  env.x2c_motion_stop();
  delete host.navigator.geolocation;
  delete host.DeviceMotionEvent;
  delete host.DeviceOrientationEvent;
  assert.equal(env.x2c_location_start(1), -1);
  assert.equal(env.x2c_motion_start(), -1);
});

test('permission requests share the gesture, cancellation prevents late attachment', async t => {
  const {env, host, emit, motion} = setup(t);
  const calls = [];
  host.navigator.userActivation.isActive = false;
  host.DeviceMotionEvent.requestPermission = () => { calls.push('rates'); return 'granted'; };
  host.DeviceOrientationEvent.requestPermission = absolute => { calls.push(absolute); return 'granted'; };
  assert.equal(env.x2c_motion_start(), 1);
  assert.deepEqual(calls, ['rates', true]);
  env.x2c_motion_stop();
  await flush();
  emit('deviceorientation', {beta:20, gamma:10});
  motion(0);
  host.DeviceMotionEvent.requestPermission = () => Promise.reject(new DOMException('', 'NotAllowedError'));
  host.DeviceOrientationEvent.requestPermission = () => 'denied';
  env.x2c_motion_start();
  await flush();
  motion(-2);
  host.DeviceMotionEvent.requestPermission = () => 'granted';
  env.x2c_motion_start();
  await flush();
  emit('deviceorientation', {beta:20, gamma:10});
  motion(1);
  emit('devicemotion', {accelerationIncludingGravity:{x:0, y:2, z:9}});
  assert.deepEqual(motion(2).slice(0, 6), [0,2,9,NaN,NaN,NaN]);
});

test('screen-relative motion and level and WebKit magnetic heading', async t => {
  const {env, host, emit, motion} = setup(t);
  env.x2c_motion_start();
  await flush();
  host.screen.orientation.angle = 90;
  emit('devicemotion', {accelerationIncludingGravity:{x:1, y:2, z:3},
    rotationRate:{alpha:6, beta:4, gamma:5}});
  emit('deviceorientation', {beta:30, gamma:0, webkitCompassHeading:310, webkitCompassAccuracy:4});
  const data = motion(2);
  assert.deepEqual(data.slice(0,6), [-2,1,3,-5,4,6]);
  assert.ok(Math.abs(data[6] - 30) < 1e-9);
  assert.ok(Math.abs(data[7]) < 1e-9);
  assert.deepEqual(data.slice(8,11), [40,4,1]);
  assert.ok(data[11] > 0);
  emit('deviceorientation', {beta:0, gamma:0, webkitCompassHeading:0, webkitCompassAccuracy:-1});
  assert.deepEqual(motion(2).slice(8,11), [NaN,NaN,0]);
});

test('relative orientation never implies north and vertical screen top is singular', async t => {
  const {env, emit, motion} = setup(t);
  env.x2c_motion_start();
  await flush();
  const angles = {alpha:30, beta:0, gamma:0};
  emit('deviceorientation', angles);
  assert.deepEqual(motion(2).slice(8,11), [NaN,NaN,0]);
  emit('deviceorientationabsolute', {...angles, absolute:true});
  emit('deviceorientation', angles);
  assert.deepEqual(motion(2).slice(8,11), [330,NaN,3]);
  emit('deviceorientationabsolute', {...angles, absolute:true, beta:90});
  assert.deepEqual(motion(2).slice(8,11), [NaN,NaN,0]);
});

test('hide, page exit and disposal release both channels', async t => {
  const {env, emit, page, location, motion, watches, cleared, close} = setup(t);
  for (let i = 0; i < 3; ++i) {
    env.x2c_motion_start();
    env.x2c_location_start(1);
    await flush();
    if (i === 0) {
      page.hidden = true;
      page.dispatchEvent(new Event('visibilitychange'));
      page.hidden = false;
    } else if (i === 1) emit('pagehide');
    else close();
    watches.get(i).position(fix);
    emit('deviceorientation', {beta:20, gamma:10});
    motion(i === 2 ? 0 : -3);
    location(i === 2 ? 0 : -3);
  }
  assert.deepEqual(cleared, [0,1,2]);
});

test('hiding IDE output cancels both sensors without a page visibility change', async t => {
  const {env, emit, location, motion, cleared} = setup(t);
  env.x2c_motion_start();
  env.x2c_location_start(1);
  await flush();
  emit('x2c-output-hidden');
  emit('deviceorientation', {beta:20, gamma:10});
  location(-3);
  motion(-3);
  assert.deepEqual(cleared, [0]);
  window.frameElement = {style:{visibility:'hidden'}};
  assert.equal(env.x2c_motion_start(), -3);
  assert.equal(env.x2c_location_start(1), -3);
});
