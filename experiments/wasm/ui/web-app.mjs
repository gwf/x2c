import {application, offlineWorker, text} from './export.mjs';
import {zipSync, strToU8} from './zip.mjs';

async function icon(name, size) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  const g = canvas.getContext('2d');
  g.scale(size / 512, size / 512);
  g.fillStyle = '#103c35';
  g.fillRect(0, 0, 512, 512);
  g.fillStyle = '#9df2bf';
  g.beginPath();
  g.arc(256, 256, 198, 0, 2 * Math.PI);
  g.fill();
  const initials = name.split(/\s+/).slice(0, 2).map(word => [...word][0]).join('').toUpperCase();
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.font = 'bold 178px system-ui';
  g.fillStyle = '#103c35';
  g.fillText(initials, 256, 263, 292);
  const blob = await new Promise(resolve => canvas.toBlob(resolve));
  return new Uint8Array(await blob.arrayBuffer());
}

export async function webApp(app, name) {
  if (!crypto.subtle) throw Error('Open the editor on localhost or HTTPS to export a web app.');
  const icons = [192, 512].map(size => ({
    src:'icon-' + size + '.png', sizes:size + 'x' + size, type:'image/png'
  }));
  const manifest = {name, start_url:'./', scope:'./', display:'standalone',
    background_color:'#ffffff', theme_color:'#ffffff', icons};
  const [html, worker] = await Promise.all([
    application(app, text('web-host.mjs'), undefined, name), text('worker.js')
  ]);
  const files = {
    'index.html':new Uint8Array(await html.arrayBuffer()),
    'app.webmanifest':strToU8(JSON.stringify(manifest, null, 2))
  };
  for (const {src, sizes} of icons) files[src] = await icon(name, parseInt(sizes));
  files['worker.js'] = await offlineWorker(files, worker);
  return new Blob([zipSync(files, {level:3})], {type:'application/zip'});
}
