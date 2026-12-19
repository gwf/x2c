import {application, text} from './export.mjs';
// package.mjs stages the shared packager beside the ZIP writer.
import {bundle} from './bundle.mjs';
import {zipSync} from './zip.mjs';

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
  const manifest = {name, background_color:'#ffffff', theme_color:'#ffffff', icons};
  const [html, install, worker] = await Promise.all([
    application(app, text('web-host.mjs'), undefined, name),
    text('./install.js'), text('./worker.js')
  ]);
  const assets = {'index.html':new Uint8Array(await html.arrayBuffer())};
  for (const {src, sizes} of icons) assets[src] = await icon(name, parseInt(sizes));
  const files = await bundle(assets, manifest, {install, worker, singleDocument:true});
  return new Blob([zipSync(files, {level:3})], {type:'application/zip'});
}
