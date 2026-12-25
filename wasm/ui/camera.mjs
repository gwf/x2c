// One live stream per app. Starting again releases the previous camera
// before opening another, including on devices that allow only one camera.
export const cameraImports = ['x2c_camera_start', 'x2c_camera_status',
  'x2c_camera_stop', 'x2c_camera_facing', 'x2c_camera_frame'];

export function bindCamera(env, memory) {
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

  env.x2c_camera_start = rear => {
    if (rear !== 0 && rear !== 1) return -4;
    if (window.frameElement?.style.visibility === 'hidden') return -3;
    if (document.hidden || !navigator.userActivation?.isActive) return -2;
    if (!navigator.mediaDevices?.getUserMedia) return -1;
    release(1);
    current = {};
    open(current, rear);
    return status;
  };
  env.x2c_camera_status = () => status;
  env.x2c_camera_stop = () => release(0);
  env.x2c_camera_facing = () => {
    const facing = current?.track?.getSettings?.().facingMode;
    return facing === 'user' ? 1 : facing === 'environment' ? 2 : 0;
  };

  // Copy the newest presented frame, unmirrored in browser display
  // orientation, as packed top-down RGBA8. Dimensions are little-endian i32.
  // Reacquire memory on each call. No guest view survives a frame yield.
  env.x2c_camera_frame = (pixels, maxWidth, maxHeight, dimensions) => {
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
    const buffer = memory(), dst = Number(pixels), size = Number(dimensions);
    const length = width * height * 4;
    if (!Number.isSafeInteger(dst) || dst < 1 || dst > buffer.byteLength - length ||
        !Number.isSafeInteger(size) || size < 1 || size > buffer.byteLength - 8 ||
        (size < dst + length && dst < size + 8)) return -4;
    try {
      const canvas = context.canvas;
      if (canvas.width !== width) canvas.width = width;
      if (canvas.height !== height) canvas.height = height;
      context.drawImage(video, 0, 0, width, height);
      new Uint8Array(buffer, dst, length).set(context.getImageData(0, 0, width, height).data);
      const view = new DataView(buffer, size, 8);
      view.setInt32(0, width, true);
      view.setInt32(4, height, true);
      session.time = video.currentTime;
      session.fresh = false;
      return 1;
    } catch {
      release(-3);
      return status;
    }
  };

  function interrupt() { if (current) release(-3); }
  function visibility() { if (document.hidden) interrupt(); }
  window.addEventListener('pagehide', interrupt);
  window.addEventListener('x2c-output-hidden', interrupt);
  document.addEventListener('visibilitychange', visibility);
  return () => {
    window.removeEventListener('pagehide', interrupt);
    window.removeEventListener('x2c-output-hidden', interrupt);
    document.removeEventListener('visibilitychange', visibility);
    release(0);
  };
}
