// package.mjs appends this to the Emscripten module for both the
// editor frame and the standalone HTML application.
window.launch = async ({module, offset, asm, interruptible}, report, restore) => {
  const canvas = document.querySelector('canvas');
  if (!WebAssembly.Suspending) throw Error('x2cui requires WebAssembly JSPI.');
  if (!canvas.getContext('webgl2')) throw Error('x2cui requires WebGL 2.');
  function instantiateWasm(imports, ready) {
    // User data changes the address of SDL's embedded JavaScript. The
    // host indexes those functions by address in the original link.
    let shift;
    for (const [name, fn] of Object.entries(imports.env)) {
      if (name.startsWith('emscripten_asm_const_'))
        imports.env[name] = (address, ...rest) => fn(address - shift, ...rest);
    }
    if (interruptible) {
      // Only suspend after a long uninterrupted task. Normal frame yields
      // let the timer clear the deadline. Synchronous constructors cannot
      // call JSPI, even if the import would return without suspending.
      let deadline;
      imports.env.__ide_poll = () => {
        if (!deadline) {
          deadline = performance.now() + 50;
          setTimeout(() => { deadline = 0; }, 0);
        }
        return performance.now() >= deadline;
      };
      imports.env.__ide_yield = new WebAssembly.Suspending(() =>
        new Promise(resolve => setTimeout(resolve, 0)));
    }
    const instance = new WebAssembly.Instance(module, imports);
    const e = instance.exports;
    const base = e.__start_em_asm.value;
    const actual = new Uint8Array(e.memory.buffer, Number(base), Number(e.__stop_em_asm.value - base));
    if (actual.length !== asm.length || !asm.every((v, i) => v === actual[i]))
      throw Error('This program needs different Emscripten JavaScript bindings.');
    shift = base - BigInt(offset);
    // Clang gives the two supported C entry points different link names.
    // The generated host calls main with argc=0 and a null argv.
    if (!e.main && !e.__main_argc_argv) throw Error('Missing main function.');
    ready(e.main ? instance : {exports:{...e, main:e.__main_argc_argv}});
  }
  canvas.onpointerdown = () => canvas.focus();
  const runtime = await Module({canvas, instantiateWasm, noInitialRun:!!restore,
    // Report touchscreen availability at startup, including on hybrid laptops.
    preRun: [({ENV}) => {
      if (navigator.maxTouchPoints > 0) ENV.X2C_TOUCH = '1';
    }],
    print:line => report({stdout:line + '\n'}),
    onRuntimeInitialized:() => { if (!restore) report({ready:true}); },
    onAbort:message => report({error:String(message)}),
    onExit:code => report({code})
  });
  if (restore) {
    await restore(runtime);
    report({ready:true});
    await runtime.callMain();
  }
};
