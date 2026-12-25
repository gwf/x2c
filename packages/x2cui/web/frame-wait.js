// A host may keep a background frame responsive while a command is pending.
// Ordinary windows and exported apps use Emscripten's normal timer.
addToLibrary({
  emscripten_sleep__async: 'auto',
  emscripten_sleep: (ms) => globalThis.ideFrameWait?.(ms) ??
    new Promise(resolve => setTimeout(resolve, ms))
});
