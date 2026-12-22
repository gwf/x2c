// Exercise frame transitions that are hard to time through a browser.
import assert from 'node:assert/strict';
import {inspectUI} from '../../wasm/ui/inspect.mjs';

const env={}, memory=new ArrayBuffer(512);
globalThis.window={};
function put(address,text) {
  new Uint8Array(memory,address).set(new TextEncoder().encode(text));
  return address;
}
const button=put(1,'button:press'), label=put(20,'Go'), dialog=put(30,'dialog:overlay');
const inspector=put(60,'prefs'), field=put(80,'rate');
const submit=()=>env.__ide_widget(button,7,label,0,0,0,0,0,0,0,0,0);
const done=frame=>env.__ide_parameters_done(frame);
inspectUI(env,()=>memory,()=>{
  // A second control with the same ID appears during delivery.
  for (const frame of [2,3]) {
    assert.equal(submit(),frame===2?1:0);
    assert.equal(submit(),0);
    done(frame);
  }
});
submit();
done(1);
const press=()=>window.interactUI({id:'button:7',action:'press'},()=>true);
const result=await press();
assert(result.delivered && result.error.includes('ambiguous'));
assert.match((await press()).error,/ambiguous/);

env.__ide_inspector(inspector);
env.__ide_property(1,field,100,0,0,50,1,0,0,0,field);
env.__ide_inspector(0);
env.__ide_widget(dialog,8,label,1,0,0,1,0,0,0,0,0);
env.__ide_widget(dialog,8,label,-1,0,0,1,0,0,0,0,0);
done(4);
const row=window.inspectParameters().parameters[0];
assert(row.disabled);
assert.deepEqual(row,window.inspectUI().nodes.find(n=>n.role==='parameter'));
assert.match((await window.setParameter({...row,value:2},()=>true)).error,/disabled/);
console.log('PASS changing identities and modal parameter state');

// Before layout, a field still accepts edits and submission. Its hit
// rectangle only determines whether we can send a focus click.
const input=put(128,'input:string');
env.__ide_widget(input,9,label,0,0,160,0,0,0,200,0,24);
done(5);
assert.deepEqual(window.inspectUI().nodes[0].actions,['set_value','submit']);
console.log('PASS first-frame input actions before layout');
