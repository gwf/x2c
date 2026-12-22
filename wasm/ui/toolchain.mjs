import {archive, decode, sysroot, tools} from '../engine.mjs';

// The translator reads x2c sources. Both C compilations use the package
// headers, but only the final application links against SDL and WebGL.
export async function headers(usePackaged = false) {
  const {units, headers, cui, stamp, chrome} = await archive('ui/headers.gz');
  return {
    stamp,
    packaged:usePackaged && packagedHelper,
    extend(includes) {
      includes.sys.cui = cui;
      Object.assign(includes.runtime, headers);
      for (const [name, value] of Object.entries(units))
        if (name.endsWith('.h')) includes.runtime[name] = value;
    },
    mount(fs) {
      function add(dir, entries) {
        fs.mkdirTree(dir);
        for (const [name, data] of Object.entries(entries)) fs.writeFile(dir + '/' + name, data);
      }
      add('/include/cui', cui);
      add('packages/x2cui/src', units);
      // Nature programs name this file relative to their own directory.
      for (const dir of ["examples/cbn", "local"]) add(dir, {"chrome.x":chrome});
      return ['--package-dir', 'packages', '--x-include-dir', 'packages/x2cui/src',
        '-I', '/include', '--x-include-dir', 'packages/x2cui/examples'];
    }
  };
}

// A missing or stale package only costs a helper rebuild. x2c still
// checks the manifest against the actual inputs in its new filesystem.
async function packagedHelper(stamp) {
  try {
    const item = await archive('ui/helper.gz');
    if (item.stamp !== stamp || !item.dir) return null;
    const binary = decode(item.binary);
    return {dir:item.dir, stamp, manifest:decode(item.manifest),
      module:new WebAssembly.Module(binary), bytes:binary.length};
  } catch {
    return null;
  }
}

// Clang emits calls even in empty loops with coverage pruning disabled.
// Count in Wasm so tight loops only cross into JS occasionally.
const checkpoint = `
extern int __ide_poll(void);
extern void __ide_yield(void);
__attribute__((no_sanitize("coverage")))
void __sanitizer_cov_trace_pc(void) {
  static unsigned ticks;
  if (!(++ticks & 16383) && __ide_poll()) __ide_yield();
}
`;

export async function prepareUI() {
  const {includes, runLLVM} = await sysroot((await headers()).extend);
  const sdk = await archive('ui/libraries.gz');
  const {archives, libraries, imports, exports, offset} = sdk;
  for (const [name, data] of Object.entries(archives)) archives[name] = decode(data);
  const asm = decode(sdk.asm);
  return (files, [source], reactor, progress, interruptible) => {
    const {llvm, executable} = tools(runLLVM);
    // x2cui's web archives use Emscripten longjmp. The project helper
    // and ordinary console programs use Wasm exceptions.
    progress('Compiling C');
    const coverage = interruptible ? [
      '-fsanitize-coverage-type=3', '-fsanitize-coverage-trace-pc', '-fsanitize-coverage-no-prune'
    ] : [];
    if (interruptible) files = {...files, [source]:files[source] + '\n' + checkpoint};
    const object = llvm([
      'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
      '-target-feature', '+multivalue', '-target-feature', '+reference-types',
      '-mllvm', '-enable-emscripten-sjlj', '-fgnuc-version=4.2.1',
      ...coverage,
      '-iquote', 'runtime', '-isystem', 'builtin', '-isystem', 'sys',
      '-ferror-limit', '6', '-o', 'app.o', '-x', 'c', source
    ], {...includes, ...files})['app.o'];
    progress('Linking');
    const allowed = interruptible ? [...imports, '__ide_poll', '__ide_yield'] : imports;
    const linked = llvm([
      'wasm-ld', '-mwasm64', '-o', 'app.wasm', '--allow-undefined-file=imports.txt',
      '--strip-debug', '--export-table', '-z', 'stack-size=8388608', '--max-memory=1073741824',
      '--initial-memory=67108864', '--no-entry', '--stack-first', '--table-base=1',
      '--extra-features=extended-const', '-mllvm', '-enable-emscripten-sjlj',
      '--export-if-defined=main', '--export-if-defined=__main_argc_argv',
      '--export-if-defined=x2c_embed_keys',
      ...exports.filter(name => name !== 'main').map(name => '--export=' + name),
      'app.o', 'libx2cui.a', '--whole-archive', 'libx2c.a', '--no-whole-archive',
      'libcui.a', ...libraries
    ], {...archives, 'imports.txt':allowed.join('\n'), 'app.o':object})['app.wasm'];
    // WebAssembly.Module has no API to recover bytes for a later export.
    return {...executable(linked), binary:linked, offset, asm};
  };
}
