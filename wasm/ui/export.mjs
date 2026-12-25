// Only the linked application and its display bindings go into the file.
export async function text(path) {
  const response = await fetch(new URL(path, import.meta.url));
  if (!response.ok) throw Error('Cannot load ' + path);
  return response.text();
}

export async function application({binary, offset, asm, inspect}, bindings = text('host.mjs'), credits = text('notices.txt'), name) {
  if (inspect) throw Error('Run without inspection before exporting this app.');
  const compressed = new Blob([binary]).stream().pipeThrough(new CompressionStream('gzip'));
  const [host, notices, program] = await Promise.all([
    bindings, credits, new Response(compressed).arrayBuffer()
  ]);
  const html = `<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${name ? name.replaceAll('&','&amp;').replaceAll('<','&lt;') : 'x2cui application'}</title>
${name ? `<!-- home-screen -->
<meta name="theme-color" content="#ffffff">` : ''}
<style>
  body { margin: 0; font: 14px system-ui, sans-serif;
    padding: env(safe-area-inset-top) env(safe-area-inset-right)
      env(safe-area-inset-bottom) env(safe-area-inset-left); }
  canvas { display: block; width: 100%;
    height: calc(100dvh - env(safe-area-inset-top) - env(safe-area-inset-bottom) - var(--footer, 0px)); }
  pre, details { max-width: 80ch; margin-inline: auto; padding-inline: 1em; }
  pre { margin-block: 1em; white-space: pre-wrap; overflow-wrap: anywhere; }
  summary { cursor: pointer; color: #555; }
  #status[role="alert"] { position: fixed; inset: 10% env(safe-area-inset-right) auto env(safe-area-inset-left);
    margin: auto; max-height: 65dvh; overflow: auto; background: white; padding: 12px; }
${name ? `
  details { margin-block: 1em; border-top: 1px solid #ddd; padding-top: 1em; }
  #offline:not([hidden]), #saving:not([hidden]) { display: block; text-align: center; padding: 12px; color: #305d4e; }
  body #offline[data-transient]:not([hidden]), #saving:not([hidden]) {
    position: fixed; top: auto; bottom: calc(env(safe-area-inset-bottom) + 6px);
    left: 50%; transform: translateX(-50%); border-radius: 10px; background: #202020f7; color: white;
  }
  #offline:not([data-transient]):has(button) { position: fixed; bottom: 68px; left: 0; right: 0; background: white; }
  #offline button { padding: 12px; }
  [data-x2c-install] { display: block; margin: 10px auto; background: #103c35; color: white;
    border: 0; border-radius: 24px; font: 600 1rem system-ui; padding: 12px 20px; cursor: pointer; }
  [data-x2c-install][hidden] { display: none; }
  body:has([data-x2c-install]:not([hidden])) canvas { --footer: 68px; }` : `
  /* SDL consumes scroll gestures over the canvas. Leave a target below it. */
  body { --footer: 44px; }
  summary { line-height: var(--footer); }`}
</style>
<canvas id="canvas" tabindex="0"></canvas>
<pre id="status" role="status">Starting application...</pre>
${name ? `<button type="button" data-x2c-install hidden>Install on iPhone</button>
<output id="offline">Preparing offline access...</output>
<output id="saving" hidden>Saving files...</output>
<script>
if (navigator.standalone || matchMedia('(display-mode: standalone)').matches) {
  const offline = document.getElementById('offline');
  offline.hidden = true;
  offline.setAttribute('data-transient', '');
}
</script>` : ''}
<details><summary>Licenses and notices</summary><pre>${notices.replaceAll('&','&amp;').replaceAll('<','&lt;')}</pre></details>
<script id="program" type="application/gzip">${new Uint8Array(program).toBase64()}</script>
<script type="module">
${host.replaceAll(/<\/script/gi, '<\\/script')}
const status = document.getElementById('status');
function report({ready, stdout, error, code}) {
  if (ready) status.textContent = '';
  if (stdout) status.textContent = (status.textContent + stdout).slice(-1048576);
  if (error) {
    status.setAttribute('role', 'alert');
    status.textContent = error;
  }
  if (code !== undefined) status.textContent += 'Exit ' + code;
  status.hidden = !status.textContent;
}
try {
  const bytes = Uint8Array.fromBase64(document.getElementById('program').textContent);
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  const module = await WebAssembly.compile(await new Response(stream).arrayBuffer());
  // Safe areas and browser chrome can change the CSS box without the
  // window resize event SDL uses to update its viewport and drawing buffer.
  const canvas = document.getElementById('canvas');
  let bounds = canvas.getBoundingClientRect();
  window.addEventListener('resize', () => { bounds = canvas.getBoundingClientRect(); });
  new ResizeObserver(([{contentRect}]) => {
    if (contentRect.width !== bounds.width || contentRect.height !== bounds.height)
      window.dispatchEvent(new Event('resize'));
  }).observe(canvas);
  await window.launch({module, interruptible:true, offset:${offset}, asm:Uint8Array.fromBase64('${asm.toBase64()}')}, report${name ? ', restore' : ''});
} catch (error) {
  report({error:'Cannot start the application. ' + error});
}
</script>`;
  return new Blob([html], {type:'text/html'});
}
