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
  const noticeDetails = `<details><summary>Licenses and notices</summary><pre>${notices.replaceAll('&','&amp;').replaceAll('<','&lt;')}</pre></details>`;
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
  #app-controls {
    position: fixed; z-index: 1; right: calc(6px + env(safe-area-inset-right));
    bottom: calc(4px + env(safe-area-inset-bottom)); width: 44px; height: 44px;
    border: 0; border-radius: 10px; background: #272727; color: white;
    font: 24px system-ui, sans-serif; cursor: pointer;
  }
  #app-controls:focus-visible { outline: 2px solid #79b9ff; }
  #app-dialog {
    box-sizing: border-box;
    inset: env(safe-area-inset-top) env(safe-area-inset-right)
      env(safe-area-inset-bottom) env(safe-area-inset-left);
    max-width: min(80ch, calc(100vw - env(safe-area-inset-left) - env(safe-area-inset-right) - 16px));
    max-height: calc(100dvh - env(safe-area-inset-top) - env(safe-area-inset-bottom) - 16px);
    padding: 16px; border: 0; border-radius: 10px; overscroll-behavior: contain;
  }
  #app-dialog h2 { margin-block: 0 8px; }
  #app-dialog button { min-height: 44px; font: inherit; cursor: pointer; }
  #app-dialog summary { line-height: 44px; }
  #app-dialog pre { padding: 0; }`}
</style>
${name ? '' : `<button type="button" id="app-controls" aria-label="App controls" aria-haspopup="dialog"
        aria-controls="app-dialog" aria-keyshortcuts="F6" title="App controls (F6)">&#8943;</button>`}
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
</script>
${noticeDetails}` : `
<dialog id="app-dialog" aria-labelledby="app-dialog-title">
  <h2 id="app-dialog-title">App controls</h2>
  <form method="dialog"><button autofocus>Close</button></form>
  <button type="button" id="share-link" hidden>Share link</button>
  <button type="button" id="copy-link" hidden>Copy link</button>
  <output id="link-status" role="status"></output>
  ${noticeDetails}
</dialog>
<script>
{
  const dialog = document.getElementById('app-dialog');
  const controls = document.getElementById('app-controls');
  const status = document.getElementById('link-status');
  controls.onclick = () => {
    status.textContent = '';
    dialog.showModal();
  };
  // Match the IDE preview's keyboard shortcut for leaving the canvas.
  window.addEventListener('keydown', event => {
    if (event.target.id !== 'canvas' || event.key !== 'F6') return;
    event.preventDefault();
    event.stopImmediatePropagation();
    controls.focus();
  }, true);
  // Keep the browser's default key actions in the controls while SDL runs.
  for (const type of ['keydown', 'keypress', 'keyup'])
    window.addEventListener(type, event => {
      if (event.target === controls || dialog.open || (event.target === document.body && event.key === 'Tab'))
        event.stopImmediatePropagation();
    }, true);
  if (location.protocol === 'https:') {
    const share = document.getElementById('share-link');
    const copy = document.getElementById('copy-link');
    share.hidden = !navigator.share;
    copy.hidden = !navigator.clipboard;
    share.onclick = async () => {
      try {
        await navigator.share({url: location.href});
      } catch (error) {
        if (error.name !== 'AbortError') status.textContent = 'Could not share the link.';
      }
    };
    copy.onclick = async () => {
      try {
        await navigator.clipboard.writeText(location.href);
        status.textContent = 'Link copied.';
      } catch {
        status.textContent = 'Could not copy the link.';
      }
    };
  }
}
</script>`}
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
