// A local HTTPS IPv4 URL fits in version 2-L (25 modules, 32 bytes).
// Byte mode, one block of 34 data and 10 error correction codewords.
function codewords(url) {
  const bytes = new TextEncoder().encode(url);
  if (bytes.length > 32) throw Error('Local URL too long for QR code');
  const data = [0x40 | bytes.length >> 4];
  let pending = bytes.length << 4;
  for (const byte of bytes) {
    data.push((pending & 240) | byte >> 4);
    pending = byte << 4;
  }
  data.push(pending & 240);
  for (let pad = 0; data.length < 34; pad++) data.push(pad % 2 ? 17 : 236);

  // Reed-Solomon remainder over GF(256), primitive polynomial 0x11d.
  const generator = [216,194,159,111,199,94,95,113,157,193];
  const parity = Array(10).fill(0);
  for (const byte of data) {
    let factor = byte ^ parity.shift();
    parity.push(0);
    for (let bit = 1; bit < 256; bit <<= 1) {
      for (let i = 0; i < 10; i++)
        if (generator[i] & bit) parity[i] ^= factor;
      factor = (factor << 1) ^ (factor & 128 ? 0x11d : 0);
    }
  }
  return data.concat(parity);
}

export function qr(url) {
  const data = codewords(url);
  const rows = Array.from({length:25}, () => Array(25));
  function target(x, y, radius) {
    for (let j = -radius; j <= radius; j++)
      for (let i = -radius; i <= radius; i++) {
        const distance = Math.max(Math.abs(i), Math.abs(j));
        if (rows[y+j] && x+i >= 0 && x+i < 25)
          rows[y+j][x+i] = radius === 2 ? distance !== 1 : distance !== 4 && distance !== 2;
      }
  }
  target(3,3,4);
  target(21,3,4);
  target(3,21,4);
  target(18,18,2);
  for (let i = 8; i <= 16; i++) rows[6][i] = rows[i][6] = i % 2 === 0;

  // Two copies of the format bits for level L, mask 0.
  for (let i = 0; i < 15; i++) {
    const dark = (0x77c4 >> i) & 1;
    if (i < 8) rows[i < 6 ? i : i+1][8] = rows[8][24-i] = dark;
    else rows[8][i === 8 ? 7 : 14-i] = rows[i+10][8] = dark;
  }
  rows[17][8] = true;

  // Fill paired columns alternately upwards and downwards, skipping timing.
  let bit = 0, up = true;
  for (let right = 24; right > 0; right -= 2) {
    if (right === 6) right--;
    for (let i = 0; i < 25; i++) {
      const y = up ? 24-i : i;
      for (const x of [right, right-1]) {
        if (rows[y][x] !== undefined) continue;
        const byte = data[bit >> 3] ?? 0; // Seven trailing remainder bits.
        const value = (byte >> (7 - bit % 8)) & 1;
        rows[y][x] = value ^ ((x+y) % 2 === 0);
        bit++;
      }
    }
    up = !up;
  }
  // Two terminal cells per module with a four-module white border.
  const margin = ' '.repeat(8);
  const blank = ' '.repeat(66);
  const lines = Array(4).fill(blank);
  for (const row of rows)
    lines.push(margin + row.map(dark => dark ? '\u2588\u2588' : '  ').join('') + margin);
  lines.push(...Array(4).fill(blank));
  return lines.map(line => '\x1b[30;107m' + line + '\x1b[0m').join('\n');
}
