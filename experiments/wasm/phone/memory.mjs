// Only the diagnostic workers and the disposable app frame import this.
// All four tools and the app construct instances directly.
// A helper miss can instantiate the same compiler twice. Report the
// instance that completed the translation and release the earlier one.
const memories = new Map();
WebAssembly.Instance = new Proxy(WebAssembly.Instance, {
  construct(target, args) {
    const instance = new target(...args);
    // The compiler's export names are minified.
    for (const value of Object.values(instance.exports))
      if (value instanceof WebAssembly.Memory) memories.set(args[0], value);
    return instance;
  }
});

export function sample() {
  const sizes = Array.from(memories.values(), memory => memory.buffer.byteLength);
  memories.clear();
  return sizes;
}
