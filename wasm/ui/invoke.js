// --pre-js runs inside the generated Emscripten module. A user's try
// block can call functions with signatures absent from the binding app.
// Use the same longjmp protocol as Emscripten's generated invoke wrappers.
Module['x2cInvoke'] = result => (index, ...args) => {
  const saved = stackSave();
  try {
    return getWasmTableEntry(Number(index))(...args);
  } catch (error) {
    stackRestore(saved);
    if (!(error instanceof EmscriptenEH)) throw error;
    _setThrew(1, 0);
    if (result === 'j') return 0n;
  }
};
