// Only the linked application and its display bindings go into the file.
export async function text(path) {
  const response = await fetch(new URL(path, import.meta.url));
  if (!response.ok) throw Error('Cannot load ' + path);
  return response.text();
}

export async function application({binary, offset, asm}, bindings = text('host.mjs'), credits = text('notices.txt'), name) {
  const compressed = new Blob([binary]).stream().pipeThrough(new CompressionStream('gzip'));
  const [host, notices, program] = await Promise.all([
    bindings, credits, new Response(compressed).arrayBuffer()
  ]);
  const html = `<!doctype html>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${name ? name.replaceAll('&','&amp;').replaceAll('<','&lt;') : 'x2cui application'}</title>
${name ? `<!-- home-screen -->
<meta name="theme-color" content="#ffffff">` : ''}
<style>
  body { margin: auto; width: fit-content; max-width: 100%; font: 14px system-ui, sans-serif; }
  canvas { display: block; max-width: 100%; max-height: 100dvh; margin: auto; }
  pre, details { max-width: 80ch; margin: 1em auto; padding-inline: 1em; }
  details { border-top: 1px solid #ddd; padding-top: 1em; }
  pre { white-space: pre-wrap; overflow-wrap: anywhere; }
  summary { cursor: pointer; color: #555; }
  #offline:not([hidden]), #saving:not([hidden]) { display: block; text-align: center; padding: 12px; color: #305d4e; }
</style>
<canvas id="canvas" tabindex="0"></canvas>
<pre id="status" role="status">Starting application...</pre>
${name ? '<output id="offline">Preparing offline access...</output><output id="saving" hidden>Saving files...</output>' : ''}
<details><summary>Licenses and notices</summary><pre>${notices.replaceAll('&','&amp;').replaceAll('<','&lt;')}</pre></details>
<script id="program" type="application/gzip">${new Uint8Array(program).toBase64()}</script>
<script type="module">
${host.replaceAll(/<\/script/gi, '<\\/script')}
const status = document.getElementById('status');
function report({ready, stdout, error, code}) {
  if (ready) status.textContent = '';
  if (stdout) status.textContent = (status.textContent + stdout).slice(-1048576);
  if (error) status.textContent = error;
  if (code !== undefined) status.textContent += 'Exit ' + code;
  status.hidden = !status.textContent;
}
try {
  const bytes = Uint8Array.fromBase64(document.getElementById('program').textContent);
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  const module = await WebAssembly.compile(await new Response(stream).arrayBuffer());
  await window.launch({module, offset:${offset}, asm:Uint8Array.fromBase64('${asm.toBase64()}')}, report${name ? ', restore' : ''});
} catch (error) {
  report({error:'Cannot start the application. ' + error});
}
</script>`;
  return new Blob([html], {type:'text/html'});
}
