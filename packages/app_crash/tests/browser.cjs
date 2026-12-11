// Optional Chrome regression. Run with Playwright from site/node_modules on NODE_PATH.
const assert = require('node:assert/strict');
const path = require('node:path');
const {chromium} = require('playwright');

const site = 'http://localhost:8765';
const support = 'https://support.example/issues';
const helper = path.resolve(__dirname, '../../../etc/app-support.js');
const identity = {name:'Fixture', id:'org.example.fixture', version:'1.2', build:'3', support};
// A Wasm module exporting a function whose only instruction is unreachable.
const trap = `const bytes = [0,97,115,109,1,0,0,0,1,4,1,96,0,0,3,2,1,0,
                             7,8,1,4,116,114,97,112,0,0,10,5,1,3,0,0,11];
const {instance} = await WebAssembly.instantiate(new Uint8Array(bytes));`;
const worker = `import {formatAppFailure} from '/app-support.js';
${trap}
try { instance.exports.trap(); }
catch (error) { self.postMessage(formatAppFailure(${JSON.stringify(identity)},error)); }`;

function fixture(runInWorker) {
  return `<!doctype html><button>Run</button><div id="notice"></div>
<script type="module">
import {showAppReport, watchWasmFailures} from '/app-support.js';
const notice = document.querySelector('#notice'), metadata = ${JSON.stringify(identity)};
watchWasmFailures(notice,metadata);
${trap}
document.querySelector('button').onclick = () => {
  if (!${runInWorker}) return instance.exports.trap();
  const worker = new Worker('/worker.js?document=private-note',{type:'module'});
  worker.onmessage = event => { showAppReport(notice,metadata,'Worker stopped.',event.data); worker.terminate(); };
};
</script>`;
}

async function check(browser, denied) {
  const context = await browser.newContext({permissions:['clipboard-read','clipboard-write']});
  try {
    const requests = [];
    await context.route('**/*', async route => {
      const request = route.request();
      if (request.url() === site + '/app-support.js')
        return route.fulfill({path:helper, contentType:'text/javascript'});
      if (request.url() === site + '/worker.js?document=private-note')
        return route.fulfill({body:worker, contentType:'text/javascript'});
      if (request.url() === site + '/?document=private-note')
        return route.fulfill({body:fixture(denied), contentType:'text/html',
          headers:denied ? {'Permissions-Policy':'clipboard-write=()'} : {}});
      requests.push([request.method(), request.url(), request.postData(), await request.headerValue('referer')]);
      await route.fulfill({body:'Support',contentType:'text/html'});
    });
    const page = await context.newPage();
    await page.goto(site + '/?document=private-note');
    await page.getByText('Run',{exact:true}).click();
    await page.getByText('View report',{exact:true}).click();
    const preview = page.getByRole('textbox',{name:'Failure report'});
    const report = await preview.inputValue();
    assert.match(report, /^Fixture 1\.2\nBuild 3\norg\.example\.fixture\nPlatform: WebAssembly \(browser\)\nWebAssembly trap: unreachable\nwasm-function\[0\]:0x[0-9a-f]+$/);
    await page.getByRole('button',{name:'Copy Report'}).click();
    if (denied) {
      await page.getByText('Report selected for copying',{exact:true}).waitFor();
      assert.equal(await preview.evaluate(el => el.value.slice(el.selectionStart,el.selectionEnd)), report);
    } else {
      await page.getByText('Report copied',{exact:true}).waitFor();
      assert.equal(await page.evaluate(() => navigator.clipboard.readText()),report);
    }
    assert.deepEqual(requests, []);
    const opened = context.waitForEvent('page');
    await page.getByRole('link',{name:'Open Support Page'}).click();
    const popup = await opened;
    await popup.waitForURL(support);
    await popup.waitForLoadState();
    assert.deepEqual(requests,[['GET',support,null,null]]);
  } finally {
    await context.close();
  }
}

(async () => {
  const browser = await chromium.launch({channel:'chrome'});
  try {
    await check(browser,false);
    await check(browser,true);
    console.log('Main and worker Wasm traps, redacted preview, clipboard copy and fallback, support link passed.');
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
