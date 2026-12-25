import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {chromium} from 'playwright';
import {build, sdk} from '../../wasm/ui/test-app.mjs';

export async function guest(source, test, {
  width = 820, height = 600, files, input = 'local/test.x', inspect = true, hasTouch = false
} = {}) {
  const app = await build(input, source, files, inspect);
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM_PATH,
    args:['--enable-unsafe-swiftshader']});
  try {
    const page = await browser.newPage({viewport:{width, height}, hasTouch});
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    const shell = `<!doctype html><style>body { margin:0 } canvas { display:block; width:100vw }</style>
      <canvas id="canvas" width="${width}" height="${height}" tabindex="0"></canvas>
      <script type="module">
        import './host.mjs';
        const module = await WebAssembly.compileStreaming(fetch('app.wasm'));
        await window.launch({module, offset:${app.offset}, embedded:true,
          interruptible:true, asm:Uint8Array.fromBase64('${Buffer.from(app.asm).toString('base64')}')},
          message => { if (message.error) throw Error(message.error); });
      </script>`;
    await page.route('http://localhost/**', route => {
      const name = new URL(route.request().url()).pathname.slice(1);
      if (!name) return route.fulfill({contentType:'text/html', body:shell});
      if (name === 'app.wasm') return route.fulfill({contentType:'application/wasm',
        body:Buffer.from(app.binary)});
      if (['host.mjs', 'inspect.mjs'].includes(name))
        return route.fulfill({contentType:'text/javascript', path:fileURLToPath(sdk('ui/' + name))});
      return route.fulfill({status:404});
    });
    await page.goto('http://localhost/');
    try {
      await test(page, app);
    } finally {
      assert.deepEqual(errors, []);
    }
  } finally {
    await browser.close();
  }
}
