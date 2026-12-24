// Keep the input in the host page. Call choose from a browser button handler.
export function supportsFolderPicker() {
  return 'webkitdirectory' in HTMLInputElement.prototype;
}

export function createFilePicker(parent, {select, cancel}) {
  const input = parent.ownerDocument.createElement('input');
  input.type = 'file';
  input.hidden = true;
  input.onchange = () => input.files.length ? select(input.files) : cancel();
  input.oncancel = cancel;
  parent.append(input);
  function clear() { input.value = ''; }
  return {
    clear,
    choose({folder = false, multiple = false, accept = ''} = {}) {
      clear();
      input.accept = accept;
      input.multiple = folder || multiple;
      input.toggleAttribute('webkitdirectory', folder);
      input.click();
    }
  };
}

export const deviceFileImports = ['x2c_device_pick', 'x2c_device_metadata'];

// The browser owns the selection. A Wasm instance receives metadata only.
export function bindDeviceFiles(env, canvas, memory) {
  const chooser = document.createElement('dialog');
  chooser.setAttribute('aria-label', 'Device files');
  chooser.style.cssText = 'max-width: calc(100% - 2rem); padding: 1rem; color-scheme: light dark; font: 16px system-ui';
  const notice = document.createElement('p');
  notice.textContent = 'This app can read the names, paths and sizes of your selection.';
  const open = document.createElement('button');
  open.type = 'button';
  const cancel = document.createElement('button');
  cancel.type = 'button';
  cancel.textContent = 'Cancel';
  chooser.append(notice, open, ' ', cancel);
  document.body.append(chooser);

  const encode = new TextEncoder();
  let files = null, cursor = 0, state = 0, folder = false;
  function finish(result) {
    files = null;
    state = result;
    picker.clear();
    chooser.close();
    canvas.focus();
  }
  const picker = createFilePicker(chooser, {
    select(selection) {
      if (selection.length > 100000) return finish(-3);
      files = selection;
      cursor = 0;
      chooser.close();
      canvas.focus();
    },
    cancel: () => finish(-2)
  });
  open.onclick = () => picker.choose({folder, multiple:true});
  cancel.onclick = () => finish(-2);
  chooser.oncancel = event => { event.preventDefault(); finish(-2); };

  env.x2c_device_pick = mode => {
    if ((mode !== 1 && mode !== 2) || chooser.open || files) return 0;
    if (mode === 1 && !supportsFolderPicker()) return -4;
    folder = mode === 1;
    state = 0;
    open.textContent = folder ? 'Choose Folder...' : 'Choose Files...';
    chooser.showModal();
    return 1;
  };

  // Each batch contains [u32 UTF-8 path length with the missing-relative-path
  // flag in bit 31, u64 logical bytes, UTF-8 path] for each entry.
  env.x2c_device_metadata = (pointer, capacity) => {
    if (!files) {
      const result = state;
      state = 0;
      return result;
    }
    if (cursor === files.length) { finish(0); return -1; }
    const address = Number(pointer);
    const buffer = memory();
    if (!Number.isSafeInteger(address) || address <= 0 ||
        capacity < 4096 || capacity > 65536 || address > buffer.byteLength - capacity) {
      finish(0);
      return -3;
    }
    const view = new DataView(buffer, address, capacity);
    const bytes = new Uint8Array(buffer, address, capacity);
    let used = 0;
    for (let n = 0; cursor < files.length && n < 256; n++, cursor++) {
      const file = files[cursor];
      const relative = file.webkitRelativePath;
      const path = encode.encode(relative || file.name);
      const size = file.size;
      const space = 12 + path.length;
      if (!Number.isSafeInteger(size) || size < 0 || !path.length || space > capacity) {
        finish(0);
        return -3;
      }
      if (space > capacity - used) break;
      view.setUint32(used, path.length + (relative ? 0 : 0x80000000), true);
      view.setBigUint64(used + 4, BigInt(size), true);
      bytes.set(path, used + 12);
      used += space;
    }
    return used;
  };
}
