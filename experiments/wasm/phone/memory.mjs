// Only the diagnostic workers and the disposable app frame import this.
// All four tools and the app construct instances directly.
const memories = [];
WebAssembly.Instance = new Proxy(WebAssembly.Instance, {
  construct(target, args) {
    const instance = new target(...args);
    // The compiler's export names are minified.
    for (const value of Object.values(instance.exports))
      if (value instanceof WebAssembly.Memory) memories.push(value);
    return instance;
  }
});

export function sample() {
  return memories.splice(0).map(memory => memory.buffer.byteLength);
}
