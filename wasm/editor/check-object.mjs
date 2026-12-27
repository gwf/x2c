// Run with node wasm/editor/check-object.mjs /path/to/browser-sdk.
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

const sdk = name => pathToFileURL(join(process.argv[2], name)).href;
const {runLLVM} = await import(sdk('clang/bundle.js'));
const {compileUnits, tools} = await import(sdk('engine.mjs'));
await runLLVM(null, {}, {fetchProgress:() => {}});

const {llvm} = tools(runLLVM);
const flags = ['clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj', '-x', 'c'];
function compile(source) {
  return compileUnits(llvm, flags, {}, {'main.c':source}, ['main.c'], [], {})['main.c.o'];
}

// Compare a small object and a multi-chunk zero-filled object with Clang's
// normal file output. Include nonzero bytes after the array.
for (const count of [1, 2097152]) {
  const source = `static int buf[${count}]; int *addr(void) { return buf; }
                  const unsigned char trailer[] = {0, 255, 1};`;
  const start = performance.now();
  const reference = llvm([...flags, '-o', 'main.o', 'main.c'], {'main.c':source})['main.o'];
  const streamed = performance.now();
  const actual = compile(source);
  const end = performance.now();
  assert.deepEqual(actual, reference);
  console.log(`${actual.length} bytes matched. File ${Math.round(streamed-start)} ms, stream ${Math.round(end-streamed)} ms.`);
}
assert.throws(() => compile('#error sample_failure'), /main.c:1:2: error: sample_failure/);
