// Optional end-to-end test. Use a disposable browser profile on loopback.
// Replace only the fixture catalog in the response. Use WebMCP for app
// operations. The input test also verifies browser focus and human typing.
import assert from 'node:assert/strict';
import {readFileSync, mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createRequire} from 'node:module';
import {setTimeout as delay} from 'node:timers/promises';
import {escape, unescape} from 'html-escaper';
import {checkComponents} from './ide-components.mjs';
import {checkParameterFields} from './ide-parameter-fields.mjs';
import {checkInput} from './ide-input.mjs';
import {sceneSource,checkScenes} from './ide-scenes.mjs';

const require=createRequire(import.meta.url);
const {chromium}=require('playwright');
const {Client}=require('@modelcontextprotocol/sdk/client/index.js');
const {StdioClientTransport}=require('@modelcontextprotocol/sdk/client/stdio.js');
const url=new URL('try/',process.argv[2]);
assert(['127.0.0.1','localhost'].includes(url.hostname));
assert(process.env.DEVTOOLS_MCP,'Set DEVTOOLS_MCP to the Chrome DevTools MCP CLI entry point');
const offline=process.argv[4]==='offline';
const profile=mkdtempSync(join(tmpdir(),'x2c-ide-'));
const browser=await chromium.launchPersistentContext(profile,{
  headless:true, executablePath:process.env.LAB_CHROMIUM, serviceWorkers:offline?'allow':'block',
  viewport:{width:1720,height:960},args:['--enable-blink-features=WebMCP',
    '--enable-unsafe-swiftshader','--remote-debugging-port=0','--remote-debugging-address=127.0.0.1']
});
const client=new Client({name:'x2c-ide-test',version:'1'});
try {
  const port=Number(readFileSync(join(profile,'DevToolsActivePort'),'utf8').split('\n')[0]);
  const page=browser.pages()[0];
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  let sample;
  const scenes=offline?null:await import(process.argv[3]).then(m=>m.default);
  if(offline) await page.addInitScript(()=>Object.defineProperty(navigator,'standalone',{value:true}));
  else await page.route('**/*',async route=>{
    const address=new URL(route.request().url());
    if(address.origin!==url.origin)return route.abort();
    if(address.href!==url.href)return route.continue();
    const response=await route.fetch();
    const body=(await response.text()).replace(/data-programs="([^"]+)"/,(_,raw)=>{
      const programs=JSON.parse(unescape(raw));
      const path='packages/x2cui/examples/'+sample+'.x';
      const index=programs.indexOf(path);
      const source=index>=0?programs[index+1]:sample==='scenes'?sceneSource(scenes):
        sample?readFileSync(new URL('./ide-'+sample+'.x',import.meta.url),'utf8'):null;
      return 'data-programs="'+escape(JSON.stringify(source?[path,source]:[]))+'"';
    });
    await route.fulfill({response,body});
  });
  await page.goto(url.href);
  if(offline) {
    await page.locator('#offline').filter({hasText:'Ready offline'}).waitFor({state:'attached',timeout:120000});
    await browser.setOffline(true);
    assert((await page.reload()).fromServiceWorker());
  }
  await page.waitForSelector('#agent');
  await client.connect(new StdioClientTransport({command:process.execPath,args:[
    process.env.DEVTOOLS_MCP,'--browserUrl=http://127.0.0.1:'+port,
    '--categoryExperimentalWebmcp=true','--no-usage-statistics','--no-performance-crux']}));
  async function call(name,args={}) {
    const result=await client.callTool({name,arguments:args});
    const text=result.content.map(t=>t.text).join('\n');
    assert(!result.isError,text);
    return text.split('\n## Console errors during this call')[0];
  }
  const pageId=Number((await call('list_pages')).match(/([0-9]+): x2c Playground/)[1]);
  const list=()=>call('list_webmcp_tools',{pageId});
  async function use(toolName,args={}) {
    const r=JSON.parse(await call('execute_webmcp_tool',{pageId,toolName,input:JSON.stringify(args)}));
    assert.equal(r.status,'Completed');
    return r.output;
  }
  async function grant(id) {
    await page.click('#agent');
    await page.click('#'+id);
    await delay(350);
    return list();
  }
  assert(!(await list()).includes('read_source'));
  const ro=await grant('read-only');
  assert.equal(ro.match(/readOnly":true/g)?.length,10);
  assert(!/apply_edit|build_and_run|inspect_app|press_key|list_apps|create_app|open_app|report_activity/.test(ro));
  assert((await use('language_guide')).guide);
  const describe=name=>use('describe_component',{name});
  const lookup=query=>use('lookup',{query});
  const slider=await describe('Ui.slider');
  assert.match(slider.signature,/float & value/);
  assert.equal(slider.returns,'bool');
  assert(slider.options.some(row=>row.includes('float step')));
  assert((await describe('button')).choices.cui_button_variant.includes('CUI_BUTTON_PRIMARY'));
  assert((await describe('column')).block);
  assert.match((await describe('money_input')).signature,/double & value/);
  assert.match((await describe('input')).usage,/TextField.new/);
  const chart=await describe('line_chart');
  assert.match(chart.signature,/Series series, List labels/);
  assert.match(chart.explicitSignature,/int count/);
  assert(chart.options.includes('float height // default 220'));
  assert.equal((await lookup('Series')).element,'cui_series');
  assert.equal((await lookup('TextField.empty')).returns,'bool');
  assert.equal((await lookup('struct')).matches[0].topic,'struct');
  assert.equal((await lookup('save file persistence')).matches[0].topic,'persistence');
  assert.match((await lookup('color')).matches[0].example,/cui_color/);
  assert((await use('component_example',{name:'card'})).example.includes('Quarterly report'));
  console.log('PASS read-only signatures, options, records, lookup and full scenes');
  await use('language_guide');
  const line=page.locator('#agent-status');
  assert.match(await line.innerText(),/Read only: Reading language guide/);
  await page.click('#agent');
  assert(!(await list()).includes('read_source'));
  assert.equal((await grant('collaborate')).match(/^name=/gm)?.length,27);
  if (process.argv[4]==='activity') {
    const bar=page.locator('#agent-activity');
    const time=page.locator('#agent-time');
    const motion=()=>bar.evaluate(el=>getComputedStyle(el,'::before').animationName);
    const report=(text,state)=>use('report_activity',{text,state});
    await page.emulateMedia({reducedMotion:'no-preference'});
    assert((await report('Checking\n <b>input</b>', 'working')).reported);
    assert.equal(await line.textContent(),'Collaborating: Checking <b>input</b>');
    assert.equal(await line.locator('b').count(),0);
    assert.notEqual(await motion(),'none');
    await use('workspace_status');
    await delay(2200);
    assert.match(await time.innerText(),/^[12]s$/);
    assert.equal(await line.textContent(),'Collaborating: Checking <b>input</b>');
    await page.emulateMedia({reducedMotion:'reduce'});
    assert.equal(await motion(),'none');
    for (const state of ['waiting','done','failed']) {
      await report('Example',state);
      assert.equal(await bar.getAttribute('data-state'),state);
    }
    await page.emulateMedia({reducedMotion:'no-preference'});
    await report('Preparing tests','working');
    console.log('PASS read only, reporting, polling, plain text, timing and reduced motion');
    await page.waitForSelector('#agent-activity[data-state=idle]',{timeout:65000});
    assert.match(await time.innerText(),/Last active 1m ago/);
    assert.equal(await motion(),'none');
    const {file,revision}=await use('read_source');
    await use('build_and_run',{file,revision});
    assert.match(await line.innerText(),/Building/);
    await page.waitForSelector('#agent-activity[data-state=done]',{timeout:30000});
    await report('Finishing checks','working');
    await page.click('#agent');
    assert.equal(await line.innerText(),'Off');
    assert.equal(await time.textContent(),'');
    assert.equal(await bar.getAttribute('title'),null);
    console.log('PASS inactivity, live build, completion and Stop sharing');
    await page.reload();
    await grant('collaborate');
  }
  const target=({file,revision})=>({file,revision});
  async function build(draft) {
    const bounded=draft.file.endsWith('/counter.x');
    const started=await use('build_and_run',{...target(draft),...(bounded && {wait:true,timeoutMs:1})});
    if (bounded) assert(started.timedOut);
    assert(started.building,JSON.stringify(started));
    for(let i=0;i<150;i++){
      await delay(250);
      const s=await use('workspace_status');
      assert.equal(s.attempt,started.attempt);
      if(!s.building && (s.status!=='Running' || s.running))return s;
    }
    throw Error('Build timed out for '+draft.file);
  }
  if(offline) {
    const selected=await use('workspace_status');
    assert.equal(selected.mode,'graphics');
    const result=await use('build_and_run',{...target(selected),wait:true});
    assert(result.running && result.outputCurrent,JSON.stringify(await use('read_output')));
    console.log('PASS offline full catalog',selected.file);
  } else {
    assert.equal((await use('workspace_status')).mode,'console');
    assert.match((await use('lookup',{query:'List.append'})).matches[0].example,/labels.append/);
    const original=await use('read_source');
    const broken=await use('apply_edit',{...target(original),find:'return 0;',replacement:'return 0'});
    assert.match((await use('build_and_run',target(original))).error,/Stale/);
    const failed=await use('build_and_run',{...target(broken),wait:true});
    assert.equal(failed.status,'Failed');
    assert(['translate','compile'].includes(failed.stage),JSON.stringify(failed));
    assert.equal(await page.locator('#agent-activity').getAttribute('data-state'),'failed');
    assert(failed.problems.length);
    assert.deepEqual(failed.problems,(await use('diagnostics')).problems);
    const fixed=await use('apply_edit',{...target(broken),find:'return 0',replacement:'return 0;'});
    assert.equal((await build(fixed)).status,'Finished');
    assert.match((await use('read_output')).terminal,/v = 3/);
    console.log('PASS permissions, revocation, stale edit, diagnosis, correction and output');
  }
  const cases=offline?['local']:process.argv.slice(4);
  for(sample of cases.length?cases:['counter','todo','mail','orders','particle-studio',
      'scenes','input','adapters','grid','charts','motion','graph','overlay']){
    if(sample==='local' || sample==='activity') continue;
    await page.goto(url.href);
    await grant('collaborate');
    const active=target(await use('workspace_status'));
    assert(active.file.endsWith('/'+sample+'.x'),active.file);
    if (sample==='counter') {
      const old=await use('read_source');
      const source=old.source.replace('int main(void) {',
        'extern int ide_missing_symbol(void);\nint main(void) { printf("%d",ide_missing_symbol());');
      const edited=await use('apply_edit',{...active,find:old.source,replacement:source});
      const failure=await use('build_and_run',{...target(edited),wait:true});
      assert.equal(failure.stage,'link',JSON.stringify(failure));
      assert.equal(failure.problems[0].symbol,'ide_missing_symbol');
      assert.equal(failure.outputCurrent,false);
      assert.deepEqual(failure.problems,(await use('diagnostics')).problems);
      const fixed=await use('apply_edit',{...target(edited),find:source,replacement:old.source});
      Object.assign(active,target(fixed));
      assert.deepEqual((await use('diagnostics')).problems,[]);
      console.log('PASS unlocated linker failure, symbol and diagnostics invalidation');
    }
    const state=await build(active);
    assert(state.running && state.matchesLastAttempt,JSON.stringify(await use('read_output')));
    await delay(400);
    const snapshot=await use('inspect_ui',active);
    assert(snapshot.nodes?.length,JSON.stringify(snapshot.error));
    if(sample==='counter'){
      const shot=await use('app_screenshot',active);
      assert(shot.png?.startsWith('iVBOR') && shot.width>0 && shot.height>0);
    }
    if(sample==='input') await checkInput(use,active,snapshot,page);
    else if(sample==='scenes') await checkScenes(use,active,snapshot);
    else if(['counter','todo','mail','orders','particle-studio'].includes(sample)){
      await checkComponents(use,active);
      if(sample==='particle-studio')await checkParameterFields(use);
    } else {
      const suite=await import('./ide-'+sample+'.mjs');
      await suite['check'+sample[0].toUpperCase()+sample.slice(1)](use,active,snapshot);
    }
    console.log('PASS',sample);
  }
  // Exercise the IDE's real New app path and local persistence in this
  // disposable profile. The browser alone controls recovery.
  if(!cases.length || cases.includes('local')){
    sample='counter';
    await page.setViewportSize({width:390,height:844});
    await page.goto(url.href);
    await page.waitForSelector('#agent');
    await delay(650);
    for (const [x,y] of [[130,18],[165,60]]) {
      await page.mouse.click(x,y,{delay:80});
      await delay(350);
    }
    await page.fill('#app-name','pocket',{timeout:4000});
    await page.press('#app-name','Enter');
    await page.waitForSelector('#app-name',{state:'hidden'});
    await grant('collaborate');
    const draft=await use('read_source');
    assert.equal(draft.file,'local/pocket.x');
    const key='x2c:ide:draft:'+draft.file;
    const saved=()=>page.evaluate(k=>localStorage.getItem(k),key);
    const replace={...target(draft),find:'count++;',replacement:'count += 2;'};
    await page.evaluate(k=>localStorage.setItem(k,'other tab'),key);
    assert.match((await use('apply_edit',replace)).error,/another tab/);
    assert.equal(await saved(),'other tab');
    await page.evaluate(([k,s])=>localStorage.setItem(k,s),[key,draft.source]);
    const tooLarge=await use('apply_edit',{...replace,replacement:'x'.repeat(66000)});
    assert.match(tooLarge.error,/oversized/);
    assert.equal(await page.evaluate(f=>sessionStorage.getItem('x2c:ide:before-agent:'+f),draft.file),null);
    const edited=await use('apply_edit',replace);
    assert(edited.applied && !edited.unsaved && edited.mode==='graphics');
    assert(edited.modified,JSON.stringify(edited));
    assert.equal(await saved(),draft.source.replace('count++;','count += 2;'));
    assert((await build(edited)).running);
    await delay(500);
    assert((await use('inspect_ui',target(edited))).nodes.length);
    const failed=await use('apply_edit',{...target(edited),find:'count += 2;',replacement:'count += ;'});
    const stale=await build(failed);
    assert(stale.running && !stale.outputCurrent && stale.status==='Failed', JSON.stringify(stale));
    assert((await use('inspect_ui',target(failed))).error);
    await page.click('#agent');
    assert(!(await list()).includes('apply_edit'));
    page.once('dialog',dialog=>dialog.accept());
    await page.click('#recover');
    assert.equal(await saved(),draft.source);
    await grant('collaborate');
    await page.evaluate(k=>{
      const set=Storage.prototype.setItem;
      Storage.prototype.setItem=function(name,value) {
        if (name===k) throw new DOMException('Storage full','QuotaExceededError');
        return set.call(this,name,value);
      };
    },key);
    const memory=await use('apply_edit',{...replace,...target(await use('read_source'))});
    assert(memory.applied && memory.unsaved && memory.warning, JSON.stringify(memory));
    assert((await use('workspace_status')).unsaved);
    assert.equal(await saved(),draft.source);
    assert.match((await use('read_source')).source,/count \+= 2;/);
    assert.match((await use('create_app',{...target(memory),name:'busy'})).error,/unsaved/);
    await page.reload();
    await page.waitForSelector('#agent');
    assert(!(await list()).includes('read_source'));
    await grant('remember');
    const start=target(await use('workspace_status'));
    const create=name=>use('create_app',{...start,name});
    assert.match((await create('../invalid')).error,/letter/);
    assert.match((await create('POCKET')).error,/already/);
    assert.equal(await saved(),draft.source);
    const other='x2c:ide:draft:local/other.x';
    await page.evaluate(k=>localStorage.setItem(k,'elsewhere'),other);
    assert((await create('other')).error);
    assert.equal(await page.evaluate(k=>localStorage.getItem(k),other),'elsewhere');
    await page.evaluate(k=>localStorage.removeItem(k),other);
    const created=await create('Savings');
    assert.equal(created.file,'local/savings.x',JSON.stringify(created));
    assert.match((await create('stale')).error,/Stale/);
    assert.match((await use('open_app',{...target(created),name:'missing'})).error,/not found/);
    await page.reload();
    await page.waitForSelector('#agent[aria-pressed=true]');
    const apps=await use('list_apps');
    assert.deepEqual(apps.apps.map(a=>a.name),['pocket','savings']);
    assert.match((await use('open_app',{...start,name:'pocket'})).error,/Stale/);
    const opened=await use('open_app',{...target(apps),name:'pocket'});
    assert.equal(opened.file,draft.file);
    assert.equal((await use('read_source')).source,draft.source);
    const second=await browser.newPage();
    await second.goto(url.href);
    await second.waitForSelector('#agent[aria-pressed=true]');
    await second.click('#agent');
    await page.waitForSelector('#agent[aria-pressed=false]');
    await second.close();
    await page.reload();
    await page.waitForSelector('#agent');
    assert(!(await list()).includes('read_source'));
    console.log('PASS app management, remembered access, cross-tab revocation and reload');
    console.log('PASS rejected edit, stale output and autosave failure');
    console.log('PASS local edit, autosave, build, inspection, revocation and recovery');
  }
  assert.deepEqual(errors,[]);
} finally {
  await client.close();
  await browser.close();
  rmSync(profile,{recursive:true,force:true});
}
