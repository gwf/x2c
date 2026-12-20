// Shared by the Node packager and the browser's ZIP export. Only the
// embedded x2cui document can switch versions with a window still open.
const encode = text => new TextEncoder().encode(text);
async function hash(bytes) {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  return btoa(String.fromCharCode(...digest));
}

export async function bundle(assets, manifest, {
  install, worker, singleDocument = false, dynamicManifest = false
}) {
  const files = {...assets};
  // Each path must address exactly one file relative to this installation.
  for (const path of Object.keys(files)) {
    if (/[\\?#%:\x00-\x1f]/.test(path) || path.trim() !== path ||
        path.split('/').some(part => !part || part.startsWith('.')))
      throw Error('Expected a relative public asset path: ' + path);
  }
  if ('worker.js' in files || 'app.webmanifest' in files)
    throw Error('The packager supplies worker.js and app.webmanifest.');
  const app = {...manifest, start_url:'./', scope:'./', display:'standalone'};
  // Use the resolved start URL as the identity, including on a new host.
  delete app.id;
  if (!app.name?.trim()) throw Error('Give the app a name in app.webmanifest.');
  const png = app.icons?.find(icon => icon.src.endsWith('.png'));
  if (!png) throw Error('Include a PNG Home Screen icon in app.webmanifest.');
  for (const icon of app.icons) {
    if (!Object.hasOwn(files, icon.src.replace(/^\.\//, '')))
      throw Error('Missing local icon: ' + icon.src);
  }
  const icon = png.src.replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;');
  if (!files['index.html']) throw Error('Missing index.html in the public directory.');
  const html = new TextDecoder('utf-8', {fatal:true}).decode(files['index.html']);
  const parts = html.split('<!-- home-screen -->');
  if (parts.length !== 2)
    throw Error('Place <!-- home-screen --> once in the head of index.html.');
  // A player that builds a manifest for each launch URL supplies its own link.
  let link = '';
  if (!dynamicManifest) {
    link = '<link rel="manifest" href="./app.webmanifest">';
    files['app.webmanifest'] = encode(JSON.stringify(app, null, 2) + '\n');
  }
  files['index.html'] = encode(parts[0] + `${link}
<link rel="apple-touch-icon" href="${icon}">
<link rel="icon" href="${icon}">
<script type="module">
${install}</script>` + parts[1]);

  files['worker.js'] = await workerScript(files, worker, singleDocument);
  return files;
}

export async function workerScript(files, worker, singleDocument = false) {
  // Sort paths so ZIP order and filesystem traversal do not trigger updates.
  const digests = [];
  for (const path of Object.keys(files).sort())
    digests.push([path, 'sha256-' + await hash(files[path])]);
  const script = 'const files = ' + JSON.stringify(digests) + ';\n' +
    'const singleDocument = ' + singleDocument + ';\n' + worker;
  return encode('const revision = "' + await hash(encode(script)) + '";\n' + script);
}
