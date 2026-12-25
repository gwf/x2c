// The picker and this module share one SDK host. Only this explicit request
// exposes pixels. DevicePicker remains metadata-only.
export const photoImports = ['x2c_photo_start', 'x2c_photo_status', 'x2c_photo_stop', 'x2c_photo_read'];

// Check dimensions before passing compressed bytes to the browser decoder.
// Accept ordinary PNG and sequential/progressive JPEG only.
function photoHeader(buffer) {
  const view = new DataView(buffer);
  if (view.getUint32(0) === 0x89504e47 && view.getUint32(4) === 0x0d0a1a0a &&
      view.getUint32(8) === 13 && view.getUint32(12) === 0x49484452)
    return ['image/png', view.getUint32(16), view.getUint32(20)];
  if (view.getUint16(0) !== 0xffd8) return [];
  let offset = 2;
  while (view.getUint8(offset++) === 0xff) {
    while (view.getUint8(offset) === 0xff) offset++;
    const marker = view.getUint8(offset++);
    const length = view.getUint16(offset);
    if (length < 2 || offset + length > buffer.byteLength) break;
    if (marker >= 0xc0 && marker <= 0xc2 && length >= 8)
      return ['image/jpeg', view.getUint16(offset + 5), view.getUint16(offset + 3)];
    if (!(marker >= 0xe0 && marker <= 0xef) && ![0xfe, 0xdb, 0xc4, 0xdd].includes(marker)) break;
    offset += length;
  }
  return [];
}

export function bindPhoto(env, memory, canvas) {
  const doc = canvas.ownerDocument;
  const preview = doc.createElement('canvas');
  let state = 0, parent, generation = 0, width, height;
  function finish(status) {
    generation++;
    parent?.remove();
    parent = null;
    preview.width = preview.height = 0;
    state = status;
    return status;
  }

  async function decode(file, request) {
    let bitmap;
    try {
      if (file.size > 16 * 1024 * 1024) return finish(-7);
      const bytes = await file.arrayBuffer();
      if (request !== generation) return;
      const [type, w, h] = photoHeader(bytes);
      if (!w || !h) return finish(-8);
      if (w > 8192 || h > 8192 || w * h > 16777216) return finish(-7);
      bitmap = await createImageBitmap(new Blob([bytes], {type}), {imageOrientation:'from-image'});
      if (request !== generation) return;
      width = bitmap.width;
      height = bitmap.height;
      if (!(width === w && height === h || width === h && height === w)) return finish(-8);
      const scale = Math.min(1, 640 / Math.max(width, height));
      preview.width = Math.max(1, Math.round(width * scale));
      preview.height = Math.max(1, Math.round(height * scale));
      const context = preview.getContext('2d');
      if (!context) return finish(-1);
      context.drawImage(bitmap, 0, 0, preview.width, preview.height);
      state = 2;
    } catch (error) {
      if (request === generation) finish(error.name === 'NotReadableError' ? -3 : -8);
    } finally {
      bitmap?.close();
    }
  }

  env.x2c_photo_start = () => {
    if (state === 1) return state;
    if (typeof createImageBitmap !== 'function') return finish(-1);
    if (!navigator.userActivation?.isActive) return finish(-2);
    finish(1);
    const request = generation;
    parent = doc.createElement('div');
    doc.body.append(parent);
    const picker = createFilePicker(parent, {
      select(files) {
        if (request !== generation || !parent) return;
        const file = files[0];
        picker.clear();
        parent.remove();
        parent = null;
        canvas.focus();
        decode(file, request);
      },
      cancel() {
        if (request !== generation || !parent) return;
        finish(-6);
        canvas.focus();
      }
    });
    try {
      picker.choose({accept:'image/jpeg,image/png'});
      return state;
    } catch {
      return finish(-2);
    }
  };
  env.x2c_photo_stop = () => { finish(0); };
  env.x2c_photo_status = () => state;
  env.x2c_photo_read = (rgba, limitWidth, limitHeight, dimensions) => {
    if (state !== 2) return state < 0 ? state : 0;
    if (limitWidth < 1 || limitWidth > 640 || limitHeight < 1 || limitHeight > 640) return -4;
    const scale = Math.min(1, limitWidth / width, limitHeight / height);
    const w = Math.max(1, Math.round(width * scale));
    const h = Math.max(1, Math.round(height * scale));
    const address = Number(rgba), size = Number(dimensions), length = w * h * 4;
    const buffer = memory();
    if (!Number.isSafeInteger(address) || address <= 0 || address > buffer.byteLength - length ||
        !Number.isSafeInteger(size) || size <= 0 || size > buffer.byteLength - 16 ||
        (size < address + length && address < size + 16)) return -4;
    let source = preview;
    if (w !== preview.width || h !== preview.height) {
      source = doc.createElement('canvas');
      source.width = w;
      source.height = h;
      source.getContext('2d').drawImage(preview, 0, 0, w, h);
    }
    const pixels = source.getContext('2d').getImageData(0, 0, w, h);
    new Uint8Array(buffer, address, length).set(pixels.data);
    const view = new DataView(buffer, size, 16);
    [w, h, width, height].forEach((value, i) => view.setInt32(i * 4, value, true));
    return 1;
  };
  return env.x2c_photo_stop;
}
