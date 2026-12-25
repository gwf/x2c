// Per application. Device IDs stay in the host. Enumerating inputs never
// opens a stream, and refreshing the list cannot retarget an existing choice.
export const microphoneImports = ['x2c_mic_refresh', 'x2c_mic_count', 'x2c_mic_label',
  'x2c_mic_configure', 'x2c_mic_status', 'x2c_mic_setting'];

export function bindMicrophone(env, memory, current) {
  const encoder = new TextEncoder();
  let inputs = [], count = 0, choice, label = '', settings = {};
  env.x2c_mic_refresh = async () => {
    if (count === -1) return;
    count = -1;
    inputs = [];
    try {
      const devices = await navigator.mediaDevices.enumerateDevices();
      inputs = devices.filter(d => d.kind === 'audioinput' && d.deviceId);
      count = inputs.length;
    } catch {
      count = -2;
    }
  };
  env.x2c_mic_count = () => count;
  env.x2c_mic_label = (index, pointer, capacity) => {
    const text = index === -1 ? label : inputs[index]?.label;
    const address = Number(pointer);
    const buffer = memory();
    if (text == null || !Number.isSafeInteger(address) || address <= 0 ||
        capacity < 1 || address > buffer.byteLength - capacity) return -1;
    const bytes = new Uint8Array(buffer, address, capacity);
    const {written} = encoder.encodeInto(text, bytes.subarray(0, -1));
    bytes[written] = 0;
    return written;
  };
  env.x2c_mic_configure = (index, exact, unprocessed) => {
    const id = inputs[index]?.deviceId;
    if (index !== -1 && !id) return 0;
    choice = {id, exact, unprocessed};
    return 1;
  };
  env.x2c_mic_status = () => current()?.micStatus ?? 0;
  const keys = ['channelCount', 'sampleRate', 'echoCancellation', 'noiseSuppression', 'autoGainControl'];
  env.x2c_mic_setting = key => {
    const value = settings[keys[key]];
    return typeof value === 'boolean' || typeof value === 'number' ? Number(value) : -1;
  };

  async function open(capture, channels, attach) {
    const {id, exact, unprocessed} = choice;
    const audio = {channelCount:exact ? {exact:channels} : {ideal:channels}};
    if (id) audio.deviceId = {exact:id};
    if (unprocessed) Object.assign(audio, {
      echoCancellation:false, noiseSuppression:false, autoGainControl:false
    });
    capture.micStatus = 1;
    label = '';
    settings = {};
    let stream;
    try {
      if (!navigator.mediaDevices?.getUserMedia) throw Error('Microphone unavailable');
      stream = await navigator.mediaDevices.getUserMedia({audio, video:false});
      if (current() !== capture) return;
      const [track] = stream.getAudioTracks();
      settings = track.getSettings?.() ?? {};
      // A browser can ignore constraints it does not recognize.
      if (id && settings.deviceId !== id)
        throw Error(settings.deviceId ? 'Wrong microphone' : 'Cannot verify microphone');
      if (exact && settings.channelCount !== channels)
        throw Error(settings.channelCount ? 'Channel count mismatch' : 'Channel count unavailable');
      label = track.label;
      attach(stream);
      capture.micStatus = 2;
      track.onended = () => {
        if (current() !== capture) return;
        label = 'Microphone disconnected';
        capture.micStatus = -1;
      };
    } catch (error) {
      if (current() !== capture) return;
      label = error.name === 'Error' ? error.message : error.name;
      if (error.constraint) label += ' (' + error.constraint + ')';
      capture.micStatus = -1;
    } finally {
      if (stream && capture.micStatus !== 2)
        for (const track of stream.getTracks()) track.stop();
    }
  }
  return {get configured() { return !!choice; }, open};
}
