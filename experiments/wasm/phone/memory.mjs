// Only the diagnostic workers and the disposable app frame import this.
// Emscripten instantiates asynchronously. YoWASP, the helper and the app
// construct instances directly. Keep each memory only until its stage ends.
const memories = [];
function observe(result) {
  // The compiler's export names are minified.
  for (const value of Object.values((result.instance || result).exports))
    if (value instanceof WebAssembly.Memory) memories.push(value);
  return result;
}

for (const key of ['instantiateStreaming', 'instantiate']) {
  const original = WebAssembly[key];
  if (original) WebAssembly[key] = (...args) => original(...args).then(observe);
}
WebAssembly.Instance = new Proxy(WebAssembly.Instance, {
  construct(target, args) { return observe(new target(...args)); }
});

export function sample() {
  return memories.splice(0).map(memory => memory.buffer.byteLength);
}
