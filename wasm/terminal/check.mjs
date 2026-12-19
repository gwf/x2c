// Optional browser exercise. Pass the address of a served --demo directory.
import assert from 'node:assert/strict';
import {chromium} from 'playwright-core';

const browser = await chromium.launch({executablePath:process.env.CHROMIUM});
try {
  const page = await browser.newPage();
  page.setDefaultTimeout(10000);
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(process.argv[2]);
  const screen = page.locator('.xterm-rows');
  const text = () => screen.innerText();
  const click = name => page.getByRole('button', {name, exact:true}).click();
  const see = value => screen.filter({hasText:value}).waitFor();
  const exited = () => page.getByText('Exit 0', {exact:true}).waitFor();

  await see('gateway');
  if (process.argv.includes('--offline')) {
    await page.waitForFunction(() => !!navigator.serviceWorker.controller);
    await page.context().setOffline(true);
    await page.reload();
    await see('gateway');
  }
  await page.keyboard.type('auth');
  await see('1 matches');
  const row = screen.locator(':scope > div').nth(2);
  assert.match(await row.innerText(), /ERROR auth/);
  const box = await row.boundingBox();
  await page.mouse.click(box.x + 45, box.y + box.height / 2);
  await page.keyboard.press('Escape');
  await exited();
  await see('selected=auth');

  await click('Greetings');
  await see('Name?');
  await page.keyboard.insertText('caf\u00e9');
  await page.keyboard.press('Enter');
  await see('Hello, caf\u00e9!');
  await page.keyboard.press('Enter');
  await exited();
  await see('Goodbye.');

  await click('Raw input');
  await see('@');
  const position = async () => (await text()).indexOf('@');
  const start = await position();
  await page.keyboard.press('d');
  await see(/ {10}@/);
  assert.equal(await position(), start + 1);
  const dimensions = () => page.locator('small').innerText();
  const before = await dimensions();
  await page.setViewportSize({width:760, height:650});
  await page.locator('small').filter({hasText:before}).waitFor({state:'hidden'});
  await see((await dimensions()).replace('\u00d7', 'x'));
  await page.keyboard.press('q');
  await exited();
  await see('Raw mode ended.');

  await click('Game of Life');
  await see('#');
  const first = await text();
  await page.waitForFunction(old => document.querySelector('x2c-terminal')
    .shadowRoot.querySelector('.xterm-rows').innerText !== old, first);
  await click('Stop');
  await page.getByText('Stopped', {exact:true}).waitFor();
  await click('Run');
  await see('#');
  await page.keyboard.press('x');
  await exited();

  // A program that never returns control must not hang the host page.
  await page.route('**/busy.mjs', route => route.fulfill({
    contentType:'text/javascript',
    body:'export default m => { m.onRuntimeInitialized(); while(true) {} }'
  }));
  await page.locator('x2c-terminal').evaluate(el => el.run('./busy.mjs'));
  await page.getByText('Running', {exact:true}).waitFor();
  await click('Stop');
  await click('Greetings');
  await see('Name?');
  assert.deepEqual(errors, []);
  console.log('Terminal demos and worker cancellation passed.');
} finally {
  await browser.close();
}
