// The standalone toolchain uses the original filenames. The completed UI
// SDK appends the asset map from sdk.json. Node uses local files directly.
export const assets = Object.create(null);

export async function loadAsset(path, load = fetch) {
  const entry = assets[path];
  const url = new URL(entry?.file ?? path, import.meta.url);
  let options;
  if (entry && url.protocol !== 'file:') {
    url.searchParams.set('sdk', entry.sha256);
    options = {integrity:'sha256-' + entry.sha256};
  }
  const response = await load(url, options);
  if (!response.ok) throw Error('Cannot load ' + path + ' (HTTP ' + response.status + ').');
  if (entry?.encoding !== 'gzip') return response;
  return new Response(response.body.pipeThrough(new DecompressionStream('gzip')),
    {headers:{'Content-Type':'application/wasm'}});
}
