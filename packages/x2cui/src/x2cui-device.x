#pragma once

/* Browser device queries. Only programs using them need the host imports. */
#include "x2cui.x"
#include "x2cui-device-platform.h"
#include <string.h>

/** Reports the browser SDK's current SDL microphone request. A live
    track is <active> even when quiet. An ended or muted track or an
    interrupted audio context reports <interrupt>. Native builds and
    capture failures other than permission denial report <unavail>.
*/
inline Symbol App.microphone_status(void) {
  switch (x2c_mic_capture_state()) {
    case 0: return <stopped>;
    case 1: return <pending>;
    case 2: return <active>;
    case -2: return <denied>;
    case -3: return <interrupt>;
    default: return <unavail>;
  }
}

/** Creates a reusable picker in the current scope. Use one per app. */
DevicePicker DevicePicker.new(void) => xcalloc(1, sizeof(struct DevicePicker));
$region.effect(DevicePicker.new, %(alloc));

static Symbol _pick(DevicePicker picker, int mode) {
  if (picker.active) return <busy>;
  switch (x2c_device_pick(mode)) {
    case 1: picker.active = true; return <pending>;
    case 0: return <busy>;
    case -4: return <no-folder>;
    default: return <unavail>;
  }
}

/** Asks the user to choose files. Returns <pending> if the chooser
    opened, <busy> for an existing request, or <unavail> on native builds.
*/
Symbol DevicePicker.pick_files(DevicePicker picker) => _pick(picker, 2);

/** Asks for a folder. Returns <no-folder> if only files are supported. */
Symbol DevicePicker.pick_folder(DevicePicker picker) => _pick(picker, 1);

/** Advances one request by one batch. Iterate a <batch> with foreach
    before polling again. While <pending> or after a <batch>, keep polling
    until <done>, <cancelled> or <rejected>. No request returns <idle>.
*/
Symbol DevicePicker.poll(DevicePicker picker) {
  if (!picker.active) return <idle>;
  int n = x2c_device_metadata(picker.batch, sizeof picker.batch);
  picker.used = n > 0 ? n : 0;
  if (n > 0) return <batch>;
  if (!n) return <pending>;
  picker.active = false;
  if (n == -1) return <done>;
  if (n == -2) return <cancelled>;
  return <rejected>;
}

/** Yields the selected files in this batch. The path is a copy in the
    active string pool and survives reuse of the picker's buffer.
*/
int DevicePicker.try_next(DevicePicker picker, int &at, DeviceFile &file) {
  if (at >= picker.used) return 0;
  // The host sends complete, unaligned little-endian records to Wasm.
  const char *p = picker.batch + at;
  uint32_t header;
  memcpy(&header, p, 4);
  memcpy(&file.size, p + 4, 8);
  int length = header & 0x7fffffff;
  file.name_only = header >> 31;
  file.path = String.new_len(p + 12, length);
  at += 12 + length;
  return 1;
}
