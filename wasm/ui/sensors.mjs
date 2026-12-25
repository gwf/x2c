// Per application. Start from a user action. No permissions on bind or read.
export const sensorImports = ['x2c_location_start', 'x2c_location_read', 'x2c_location_stop',
  'x2c_motion_start', 'x2c_motion_read', 'x2c_motion_stop'];

export function bindSensors(env, memory) {
  const pending = 1, active = 2;
  const unavailable = -1, denied = -2, interrupted = -3, invalid = -4, timeout = -5;
  const finite = Number.isFinite;
  const number = value => finite(value) ? value : NaN;
  const failure = error => ['NotAllowedError', 'SecurityError'].includes(error?.name)
    ? denied : unavailable;
  const host = globalThis.window;
  const page = host?.document;
  const canStart = () => !host || host.isSecureContext === false ? unavailable :
    page?.hidden || host.frameElement?.style.visibility === 'hidden' ? interrupted :
    host.navigator.userActivation?.isActive === false ? denied : pending;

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
  env.x2c_location_stop = () => location.stop();
  env.x2c_location_read = location.read;
  env.x2c_location_start = watch => {
    if (watch !== 0 && watch !== 1) return invalid;
    let geo, id, complete = false;
    function clear() {
      if (id !== undefined) geo.clearWatch(id);
      id = undefined;
    }
    function position({coords, timestamp}) {
      if (!location.current(clear) || complete) return;
      const {latitude, longitude, accuracy, altitude, altitudeAccuracy, speed, heading} = coords;
      if (![latitude, longitude, accuracy, timestamp].every(finite) ||
          Math.abs(latitude) > 90 || Math.abs(longitude) > 180 || accuracy < 0)
        return location.stop(unavailable);
      // Degrees, metres, epoch ms, metres, metres, m/s and course in degrees.
      location.values.set([latitude, longitude, accuracy, timestamp, number(altitude),
        number(altitudeAccuracy), number(speed), number(heading)]);
      location.ready();
      if (!watch) {
        complete = true;
        clear();
      }
    }
    function error({code}) {
      if (location.current(clear) && !complete)
        location.stop(code === 1 ? denied : code === 3 ? timeout : unavailable);
    }
    if (location.begin(clear) !== pending) return location.status;
    try {
      geo = host.navigator.geolocation;
      // A watch can be cancelled even before the first one-shot result.
      id = geo.watchPosition(position, error, {enableHighAccuracy:true, maximumAge:0, timeout:15000});
    } catch (error) {
      location.stop(failure(error));
    }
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
    let timer, absoluteStream = false;
    function clear() {
      clearTimeout(timer);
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
        return failure(error);
      }
    }
    // Both requests must start before the first await consumes user activation.
    const permissions = [request(host.DeviceMotionEvent), request(host.DeviceOrientationEvent, true)];
    Promise.all(permissions).then(([rates, angles]) => {
      if (!motion.current(clear)) return;
      if (rates === pending) host.addEventListener('devicemotion', movement);
      if (angles === pending) {
        host.addEventListener('deviceorientation', orientation);
        host.addEventListener('deviceorientationabsolute', orientation);
      }
      if (rates !== pending && angles !== pending)
        return motion.stop(rates === denied || angles === denied ? denied : unavailable);
      timer = setTimeout(() => {
        if (motion.current(clear) && motion.status === pending) motion.stop(timeout);
      }, 10000);
    });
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
  };
}
