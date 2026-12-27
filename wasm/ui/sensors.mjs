// Per application. No permissions on bind or read.
export const sensorImports = ['x2c_location_start', 'x2c_location_read', 'x2c_location_stop',
  'x2c_motion_start', 'x2c_motion_read', 'x2c_motion_stop'];

const sensorStatus = {pending:1, active:2, unavailable:-1, denied:-2, interrupted:-3, invalid:-4, timeout:-5};
const sensorFailure = error => ['NotAllowedError', 'SecurityError'].includes(error?.name)
  ? sensorStatus.denied : sensorStatus.unavailable;

// Called in the document that owns browser permission. Deliver only the
// documented position values, and stop the native watch after a one-shot fix.
export function watchLocation(watch, update) {
  const {active, unavailable, denied, timeout} = sensorStatus;
  let geo, id, listening = true;
  const finite = Number.isFinite;
  const optional = value => finite(value) ? value : NaN;
  function stop() {
    listening = false;
    if (id === undefined) return;
    geo.clearWatch(id);
    id = undefined;
  }
  function fail(status) {
    if (!listening) return;
    stop();
    update(status);
  }
  function position({coords, timestamp}) {
    if (!listening) return;
    const {latitude, longitude, accuracy, altitude, altitudeAccuracy, speed, heading} = coords;
    if (![latitude, longitude, accuracy, timestamp].every(finite) ||
        Math.abs(latitude) > 90 || Math.abs(longitude) > 180 || accuracy < 0)
      return fail(unavailable);
    if (!watch) stop();
    // Degrees, metres, epoch ms, metres, metres, m/s and course in degrees.
    update(active, new Float64Array([latitude, longitude, accuracy, timestamp, optional(altitude),
      optional(altitudeAccuracy), optional(speed), optional(heading)]));
  }
  try {
    geo = window.navigator.geolocation;
    id = geo.watchPosition(position, ({code}) => fail(code === 1 ? denied : code === 3 ? timeout : unavailable),
      {enableHighAccuracy:true, maximumAge:0, timeout:15000});
    if (!listening) stop();
  } catch (error) {
    fail(sensorFailure(error));
  }
  return stop;
}

export function bindSensors(env, memory, locationPort) {
  const {pending, active, unavailable, denied, interrupted, invalid, timeout} = sensorStatus;
  const finite = Number.isFinite;
  const number = value => finite(value) ? value : NaN;
  const host = globalThis.window;
  const page = host?.document;
  const canStart = () => !host || host.isSecureContext === false ? unavailable :
    page?.hidden || host.frameElement?.style.visibility === 'hidden' ? interrupted : pending;

  function channel(count, reset = () => {}) {
    const values = new Float64Array(count).fill(NaN);
    reset(values);
    let status = 0, release;
    function stop(result = 0) {
      const old = release;
      release = undefined;
      status = result;
      values.fill(NaN);
      reset(values);
      old?.();
    }
    function begin(cleanup) {
      stop(canStart());
      if (status === pending) release = cleanup;
      return status;
    }
    function read(pointer) {
      const offset = Number(pointer), buffer = memory();
      if (!Number.isSafeInteger(offset) || offset <= 0 || offset % 8 ||
          offset > buffer.byteLength - values.byteLength) return invalid;
      new Float64Array(buffer, offset, count).set(values);
      return status;
    }
    return {values, begin, read, stop, current: cleanup => cleanup === release,
      ready() { status = active; }, get status() { return status; }};
  }

  const location = channel(8), motion = channel(12, values => { values[10] = 0; });
  let locationSession = 0;
  function playerLocation(watch, update) {
    const session = ++locationSession;
    locationPort.onmessage = ({data}) => {
      if (data.session === session) update(data.status, data.values);
    };
    locationPort.postMessage({session, action:'start', watch});
    return () => {
      locationPort.onmessage = null;
      locationPort.postMessage({session, action:'stop'});
    };
  }
  env.x2c_location_stop = () => location.stop();
  env.x2c_location_read = location.read;
  env.x2c_location_start = watch => {
    if (watch !== 0 && watch !== 1) return invalid;
    let release;
    const clear = () => release?.();
    if (location.begin(clear) !== pending) return location.status;
    // The Share player explicitly passes null when it cannot broker location.
    if (locationPort === null) { location.stop(denied); return denied; }
    const locate = locationPort === undefined ? watchLocation : playerLocation;
    release = locate(watch, (status, values) => {
      if (!location.current(clear)) return;
      if (status < 0) location.stop(status);
      else if (status === active && values instanceof Float64Array && values.length === 8) {
        location.values.set(values);
        location.ready();
      }
    });
    if (!location.current(clear)) release();
    return location.status;
  };

  const rad = Math.PI / 180;
  const angle = () => host.screen?.orientation?.angle ?? host.orientation ?? 0;
  const wrap = degrees => (degrees % 360 + 360) % 360;
  // Rotate the device's right and top axes into the current screen axes.
  function rotate(x, y, degrees) {
    switch (wrap(degrees)) {
      case 90: return [-y, x];
      case 180: return [-x, -y];
      case 270: return [y, -x];
      default: return [x, y];
    }
  }

  env.x2c_motion_stop = () => motion.stop();
  env.x2c_motion_read = motion.read;
  env.x2c_motion_start = () => {
    const values = motion.values;
    const needsGesture = Symbol();
    let timer, prompt, absoluteStream = false;
    function clear() {
      clearTimeout(timer);
      prompt?.remove();
      prompt = undefined;
      host.removeEventListener('devicemotion', movement);
      host.removeEventListener('deviceorientation', orientation);
      host.removeEventListener('deviceorientationabsolute', orientation);
    }
    function sample() {
      values[11] = Date.now();
      motion.ready();
    }
    function movement(event) {
      const a = event.accelerationIncludingGravity, g = event.rotationRate;
      const degrees = angle();
      // m/s² including gravity, then rates around x, y and z in degrees/s.
      const [ax, ay] = rotate(number(a?.x), number(a?.y), degrees);
      const [gx, gy] = rotate(number(g?.beta), number(g?.gamma), degrees);
      const axes = [ax, ay, number(a?.z), gx, gy, number(g?.alpha)];
      values.set(axes);
      if (axes.some(finite)) sample();
    }
    function orientation(event) {
      const degrees = angle();
      const {alpha, beta, gamma, webkitCompassHeading:heading, webkitCompassAccuracy:accuracy} = event;
      const tilted = finite(beta) && finite(gamma);
      const b = beta * rad, g = gamma * rad;
      if (tilted) {
        // Signed inclinations of the screen axes relative to the horizon.
        const [right, top] = rotate(-Math.sin(g) * Math.cos(b), Math.sin(b), degrees);
        values[6] = -Math.asin(right) / rad;
        values[7] = Math.asin(top) / rad;
      }
      if (event.type === 'deviceorientationabsolute') absoluteStream = true;
      if (!absoluteStream || event.type === 'deviceorientationabsolute') {
        values[8] = values[9] = NaN;
        values[10] = 0;
        if (finite(heading) && heading >= 0 && heading < 360 &&
            (accuracy == null || (finite(accuracy) && accuracy >= 0))) {
          values[8] = wrap(heading + degrees);
          values[9] = number(accuracy);
          values[10] = 1; // WebKit magnetic north
        } else if ((event.absolute === true || absoluteStream) && finite(alpha) && tilted) {
          // Horizontal projection of the screen top under Rz(alpha) Rx(beta) Ry(gamma).
          const s = degrees * rad;
          const x = Math.cos(g) * Math.sin(s);
          const y = Math.sin(b) * Math.sin(g) * Math.sin(s) + Math.cos(b) * Math.cos(s);
          if (Math.hypot(x, y) > 1e-6) {
            values[8] = wrap(Math.atan2(x, y) / rad - alpha);
            values[10] = 3; // Absolute, north reference unspecified
          }
        }
      }
      if (tilted || values[10]) sample();
    }
    if (motion.begin(clear) !== pending) return motion.status;
    if (!host.DeviceMotionEvent && !host.DeviceOrientationEvent) {
      motion.stop(unavailable);
      return unavailable;
    }
    async function request(api, ...args) {
      if (!api) return unavailable;
      try {
        return !api.requestPermission || await api.requestPermission(...args) === 'granted'
          ? pending : denied;
      } catch (error) {
        return error?.name === 'NotAllowedError' ? needsGesture : sensorFailure(error);
      }
    }
    function ask(retry = false) {
      // Start both native requests inside the button event on the retry.
      const permissions = [request(host.DeviceMotionEvent), request(host.DeviceOrientationEvent, true)];
      Promise.all(permissions).then(([rates, angles]) => {
        if (!motion.current(clear)) return;
        const gestureRequired = rates === needsGesture || angles === needsGesture;
        if (gestureRequired && !retry && page?.body) {
          // WebKit may report active user activation after the gesture that
          // permits a prompt has ended. Use a native button in that case.
          prompt = page.createElement('dialog');
          prompt.setAttribute('aria-label', 'Motion and orientation');
          prompt.style.cssText = 'max-width: calc(100% - 2rem); padding: 1rem; color-scheme: light dark; font: 16px system-ui';
          const enable = page.createElement('button');
          const cancel = page.createElement('button');
          enable.textContent = 'Request motion access';
          cancel.textContent = 'Cancel';
          enable.onclick = event => {
            if (!event.isTrusted) return;
            ask(true);
            prompt?.remove();
            prompt = undefined;
          };
          const dismiss = () => motion.stop();
          cancel.onclick = dismiss;
          prompt.oncancel = event => { event.preventDefault(); dismiss(); };
          prompt.append(enable, ' ', cancel);
          page.body.append(prompt);
          prompt.showModal();
          return;
        }
        if (rates === pending) host.addEventListener('devicemotion', movement);
        if (angles === pending) {
          host.addEventListener('deviceorientation', orientation);
          host.addEventListener('deviceorientationabsolute', orientation);
        }
        if (rates !== pending && angles !== pending)
          return motion.stop(gestureRequired || rates === denied || angles === denied ? denied : unavailable);
        timer = setTimeout(() => {
          if (motion.current(clear) && motion.status === pending) motion.stop(timeout);
        }, 10000);
      });
    }
    ask();
    return motion.status;
  };

  function interrupt() {
    if (location.status > 0) location.stop(interrupted);
    if (motion.status > 0) motion.stop(interrupted);
  }
  function visibility() {
    if (page.hidden) interrupt();
  }
  page?.addEventListener('visibilitychange', visibility);
  host?.addEventListener('pagehide', interrupt);
  host?.addEventListener('x2c-output-hidden', interrupt);
  return () => {
    page?.removeEventListener('visibilitychange', visibility);
    host?.removeEventListener('pagehide', interrupt);
    host?.removeEventListener('x2c-output-hidden', interrupt);
    location.stop();
    motion.stop();
    locationPort?.close();
  };
}
