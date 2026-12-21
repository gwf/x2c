// Reuse the repository QR encoder. Rasterize its two-column modules in the browser.
import {qr} from '../../../tools/app-package/home-screen/qr.mjs'
import {writeFileSync} from 'node:fs'
const rows = qr('blue').split('\n').map(line =>
  line.replace(/\x1b\[[\d;]+m/g,'').replaceAll('  ','0').replaceAll('\u2588\u2588','1'))
if(rows.length!==33 || rows.some(row=>!/^[01]{33}$/.test(row)))throw Error('Unexpected QR layout')
writeFileSync('builds/device-lab/marker.js','export default '+JSON.stringify(rows)+'\n')
// A two-note PCM sample for comparison with Web Audio synthesis.
const rate=22050, frames=rate*2, data=Buffer.alloc(44+frames*2)
data.write('RIFF'); data.writeUInt32LE(data.length-8,4); data.write('WAVEfmt ',8)
data.writeUInt32LE(16,16); data.writeUInt16LE(1,20); data.writeUInt16LE(1,22)
data.writeUInt32LE(rate,24); data.writeUInt32LE(rate*2,28)
data.writeUInt16LE(2,32); data.writeUInt16LE(16,34)
data.write('data',36); data.writeUInt32LE(frames*2,40)
for(let i=0;i<frames;i++){
 const x=i/rate, t=x%1
 data.writeInt16LE(Math.round(4000*Math.sin(2*Math.PI*(x<1?440:660)*t)*Math.sin(t*Math.PI)),44+i*2)
}
writeFileSync('builds/device-lab/notes.wav',data)
