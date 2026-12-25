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

// Only build visible board items. Neither a locked item nor an item on a
// read-only board accepts position changes. Link endpoints are model IDs.
const board=put(220,'board:graph'), item=put(240,'board_item:graph');
const link=put(260,'board_link:graph'), menu=put(280,'board_menu:overlay');
const table=put(304,'table'), group=put(320,'table_group_row:bool');
const view=new Float32Array(memory,360,3), xy=new Float32Array(memory,380,2);
view.set([0,0,1]);
xy.set([20,30]);
let frame=5;
function boardFrame(locked=false, readOnly=false, popup=false) {
  const widget=env.__ide_widget;
  widget(board,4,label,0,0,360,0.1,4,+readOnly,0,0,0);
  widget(item,7,0,0,0,380,2,1,+locked,0,0,0);
  widget(item,0,0,-1,0,0,0,0,0,0,0,0);
  widget(link,8,label,0,0,0,42,2,3,0,1,0);
  widget(board,0,0,-1,0,0,0,0,0,0,0,0);
  if (popup) {
    widget(menu,4,label,1,0,0,1,0,0,0,0,0);
    widget(menu,0,0,-1,0,0,0,0,0,0,0,0);
  }
  done(++frame);
  return window.inspectUI().nodes;
}
inspectUI(env,()=>memory,()=>{ boardFrame(); boardFrame(); });
const nodes=boardFrame();
assert.equal(nodes[1].id,'board:4/board_item:2');
assert.equal(nodes[2].parent,nodes[0].id);
assert.deepEqual([nodes[2].linkId,nodes[2].from,nodes[2].to],[42,2,3]);
const edit=(node,value)=>window.interactUI({id:node.id,action:'set_value',value},()=>true);
assert((await edit(nodes[1],[50,60])).retained);
assert.deepEqual([...xy],[50,60]);
assert.match((await edit(nodes[0],[0,0,8])).error,/Invalid/);
assert.deepEqual(boardFrame(true)[1].actions,[]);
assert.deepEqual(boardFrame(false,true)[1].actions,[]);
const modal=boardFrame(false,false,true);
assert(modal[1].disabled);
assert.deepEqual(modal[3].actions,['dismiss']);

// Implicit row ends must leave the next row and the following control
// in the correct parent, even when both groups use the same widget key.
env.__ide_widget(table,0,label,1,0,0,0,0,0,0,0,0);
for (let i=0;i<2;i++) env.__ide_widget(group,9,0,0,i,400+i,0,0,0,0,0,0);
env.__ide_widget(table,0,0,-1,0,0,0,0,0,0,0,0);
submit();
done(++frame);
const rows=window.inspectUI().nodes;
assert.deepEqual(rows.map(n=>n.parent),[null,rows[0].id,rows[0].id,null]);
assert.deepEqual(rows[1].actions,['set_value']);
assert.deepEqual(rows[2].actions,[]);
console.log('PASS board actions, targeted menus and grouped rows');
