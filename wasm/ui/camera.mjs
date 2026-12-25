// One live stream per app. Starting again releases the previous camera
// before opening another, including on devices that allow only one camera.
export const cameraImports = ['x2c_camera_start', 'x2c_camera_status',
  'x2c_camera_stop', 'x2c_camera_facing', 'x2c_camera_frame'];

function cameraOutput(memory, pixels, dimensions, width, height) {
  const buffer = memory(), dst = Number(pixels), size = Number(dimensions);
  const length = width * height * 4;
  if (!Number.isSafeInteger(dst) || dst < 1 || dst > buffer.byteLength - length ||
      !Number.isSafeInteger(size) || size < 1 || size > buffer.byteLength - 8 ||
      (size < dst + length && dst < size + 8)) return null;
  return data => {
    new Uint8Array(buffer, dst, length).set(data);
    const view = new DataView(buffer, size, 8);
    view.setInt32(0, width, true);
    view.setInt32(4, height, true);
  };
}

export function bindCamera(env, memory, cameraPort) {
  // Only the top-level IDE and standalone host omit this option. A null
  // player port explicitly denies capture without any browser request.
  if (cameraPort !== undefined) return bindPlayerCamera(env, memory, cameraPort);
  const camera = openCameraSource();
  env.x2c_camera_start = camera.start;
  env.x2c_camera_status = camera.status;
  env.x2c_camera_stop = camera.stop;
  env.x2c_camera_facing = camera.facing;
  env.x2c_camera_frame = (pixels, maxWidth, maxHeight, dimensions) =>
    camera.read(maxWidth, maxHeight, (w, h) => cameraOutput(memory, pixels, dimensions, w, h));
  return camera.close;
}

// Used by the IDE, standalone exports and the trusted player. The frame
// destination is acquired after sizing and consumed within one read.
export function openCameraSource() {
  let current, status = 0;
  function release(next) {
    const session = current;
    current = undefined;
    status = next;
    if (!session) return;
    const {video, stream, track, frame} = session;
    if (track) track.onended = track.onmute = null;
    if (frame != null) video.cancelVideoFrameCallback(frame);
    if (video) {
      video.pause();
      video.srcObject = null;
    }
    if (stream) for (const t of stream.getTracks()) t.stop();
  }

  async function open(session, rear) {
    try {
      // An ideal constraint allows a single camera. Report the negotiated
      // facing below, never the requested preference.
      const stream = await navigator.mediaDevices.getUserMedia({
        audio:false, video:{facingMode:{ideal:rear ? 'environment' : 'user'}}
      });
      if (session !== current) {
        for (const t of stream.getTracks()) t.stop();
        return;
      }
      session.stream = stream;
      const track = session.track = stream.getVideoTracks()[0];
      if (!track || track.readyState === 'ended') return release(-1);
      track.onended = track.onmute = () => {
        if (current === session) release(-3);
      };
      const video = session.video = document.createElement('video');
      video.muted = video.playsInline = true;
      video.srcObject = stream;
      await video.play();
      if (session !== current) return;
      const canvas = document.createElement('canvas');
      session.context = canvas.getContext('2d', {willReadFrequently:true});
      if (!session.context) return release(-1);
      status = 2;
      session.fresh = true;
      if (video.requestVideoFrameCallback) {
        function presented() {
          if (session !== current) return;
          session.fresh = true;
          session.frame = video.requestVideoFrameCallback(presented);
        }
        session.frame = video.requestVideoFrameCallback(presented);
      }
    } catch (error) {
      // An opaque player origin can cause SecurityError even with permission.
      // Retrying the user's permission prompt cannot fix the host origin.
      if (current === session) release(error.name === 'NotAllowedError' ? -2 : -1);
    }
  }

  function start(rear) {
    if (rear !== 0 && rear !== 1) return -4;
    if (window.frameElement?.style.visibility === 'hidden') return -3;
    if (document.hidden) return -2;
    if (!navigator.mediaDevices?.getUserMedia) return -1;
    release(1);
    current = {};
    open(current, rear);
    return status;
  }
  function facing() {
    const facing = current?.track?.getSettings?.().facingMode;
    return facing === 'user' ? 1 : facing === 'environment' ? 2 : 0;
  }

  // Copy the newest presented frame, unmirrored in browser display
  // orientation, as packed top-down RGBA8. Dimensions are little-endian i32.
  // Reacquire memory on each call. No guest view survives a frame yield.
  function read(maxWidth, maxHeight, target) {
    if (status !== 2) return status < 0 ? status : 0;
    const session = current;
    const {video, context} = session;
    const w = video.videoWidth, h = video.videoHeight;
    if (!w || !h || video.readyState < 2) return 0;
    if (video.requestVideoFrameCallback ? !session.fresh : video.currentTime === session.time)
      return 0;
    if (maxWidth < 1 || maxHeight < 1 || maxWidth > 640 || maxHeight > 640) return -4;
    const scale = Math.min(1, maxWidth / w, maxHeight / h);
    const width = Math.max(1, Math.round(w * scale));
    const height = Math.max(1, Math.round(h * scale));
    const output = target(width, height);
    if (!output) return -4;
    try {
      const canvas = context.canvas;
      if (canvas.width !== width) canvas.width = width;
      if (canvas.height !== height) canvas.height = height;
      context.drawImage(video, 0, 0, width, height);
      output(context.getImageData(0, 0, width, height).data);
      session.time = video.currentTime;
      session.fresh = false;
      return 1;
    } catch {
      release(-3);
      return status;
    }
  }

  function interrupt() { if (current) release(-3); }
  function visibility() { if (document.hidden) interrupt(); }
  window.addEventListener('pagehide', interrupt);
  window.addEventListener('x2c-output-hidden', interrupt);
  document.addEventListener('visibilitychange', visibility);
  function close() {
    window.removeEventListener('pagehide', interrupt);
    window.removeEventListener('x2c-output-hidden', interrupt);
    document.removeEventListener('visibilitychange', visibility);
    release(0);
  }
  return {start, facing, read, status:() => status, stop:() => release(0), close};
}

// The player owns the browser-authorized stream. Ask for one bounded
// frame at a time and never retain Wasm views.
function bindPlayerCamera(env, memory, port) {
  let session = 0, status = 0, facing = 0, waiting = false, frame;
  function stop(next) {
    if (status > 0) port.postMessage({session, action:'stop'});
    ++session;
    status = next;
    facing = 0;
    waiting = false;
    frame = undefined;
  }
  if (port) port.onmessage = ({data}) => {
    if (data.session !== session) return;
    if (data.status < 0) return stop(data.status);
    status = data.status;
    facing = data.facing;
    if (data.pixels) {
      waiting = false;
      frame = data;
    }
  };
  env.x2c_camera_start = rear => {
    if (rear !== 0 && rear !== 1) return -4;
    if (document.hidden) return -2;
    if (!port) {
      status = -2;
      return status;
    }
    stop(1);
    port.postMessage({session, action:'start', rear});
    return status;
  };
  env.x2c_camera_status = () => status;
  env.x2c_camera_facing = () => facing;
  env.x2c_camera_stop = () => stop(0);
  env.x2c_camera_frame = (pixels, maxWidth, maxHeight, dimensions) => {
    if (status !== 2) return status < 0 ? status : 0;
    if (maxWidth < 1 || maxHeight < 1 || maxWidth > 640 || maxHeight > 640) return -4;
    if (waiting) return 0;
    const image = frame;
    frame = undefined;
    waiting = true;
    port.postMessage({session, action:'read', maxWidth, maxHeight});
    if (!image || image.width > maxWidth || image.height > maxHeight) return 0;
    const output = cameraOutput(memory, pixels, dimensions, image.width, image.height);
    if (!output) return -4;
    output(image.pixels);
    return 1;
  };
  function interrupt() { if (status > 0) stop(-3); }
  window.addEventListener('pagehide', interrupt);
  return () => {
    window.removeEventListener('pagehide', interrupt);
    stop(0);
    port?.close();
  };
}
