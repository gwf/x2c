// Exercise frame transitions that are hard to time through a browser.
import assert from 'node:assert/strict';
import {inspectUI} from '../../wasm/ui/inspect.mjs';

const env={}, memory=new ArrayBuffer(1024);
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

env.__ide_inspector(inspector,10);
env.__ide_property(1,field,100,0,0,50,1,0,0,0,field,80);
env.__ide_inspector(0,0);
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

// The same inspector and property appear in two CUI ID scopes. A change
// in submission order must not redirect an edit to the first matching row.
let waits=0, redraw;
globalThis.ideFrameWait=async ms=>{ assert.equal(ms,10); waits++; };
inspectUI(env,()=>memory,()=>redraw());
const active=()=>true;
const act=(node,action,value)=>window.interactUI({id:node.id,action,value},active);
const params=()=>window.inspectParameters().parameters;
const speed=put(512,'Speed'), renamed=put(520,'Velocity');
const rates=new Int32Array(memory,540,2);
rates.set([3,5]);
function cards(order,title=speed) {
  for (const i of order) {
    env.__ide_inspector(inspector,10+i);
    env.__ide_property(1,title,540+i*4,0,0,30,1,0,0,0,field,80+i);
    env.__ide_inspector(0,0);
  }
  done(++frame);
  return params();
}
const [one,two]=cards([0,1]);
assert.notEqual(one.id,two.id);
assert.notEqual(one.parent,two.parent);
const legacy={inspector:"prefs",field:"rate",value:7};
assert.match((await window.setParameter(legacy,active)).error,/ambiguous/);
redraw=()=>{ cards([1,0],renamed); cards([1,0],renamed); };
const edited=await window.setParameter({id:two.id,value:9},active);
assert.equal(edited.parameter.label,"Velocity");
assert.deepEqual(params().map(r=>[r.id,r.value]),[[two.id,9],[one.id,3]]);
assert((await edit(two,11)).retained);
assert.deepEqual([...rates],[3,11]);
assert((await edit(two,11)).unchanged);
// The uniquely named row disappears during delivery. The replacement
// must not receive its edit, even when the old row reappears later.
cards([0]);
redraw=()=>{ cards([1]); cards([0]); };
assert.equal((await window.setParameter(legacy,active)).delivered,false);
assert.deepEqual([...rates],[3,11]);
assert.match((await edit(two,11)).error,/missing/);
redraw=()=>{ cards([0]); cards([0]); };
assert.equal((await window.setParameter(legacy,active)).parameter.value,7);
console.log('PASS scoped inspector fields, reorder, changed labels and legacy requests');

// Mimic the caller-owned table key. Date has no sort pointer. Changing
// the sort order must not dispatch a click on a selected row.
const header=put(560,'table_column:header'), date=put(584,'Date'), amount=put(592,'Amount');
const direction=new Uint8Array(memory,608,1);
const selectedRow=put(710,"table_row");
new Uint8Array(memory)[610]=1;
let sort=null;
function orders(title=amount) {
  const widget=env.__ide_widget;
  widget(table,5,label,1,0,0,0,0,0,0,0,0);
  widget(header,8,date,0,0,0,0,0,0,0,0,0);
  direction[0]=Number(sort);
  if (widget(header,8,title,0,0,608,1,+(sort!==null),1,0,0,0)) sort=!!direction[0];
  assert.equal(widget(selectedRow,12,0,0,0,610,0,0,0,0,0,0),0);
  widget(table,0,0,-1,0,0,0,0,0,0,0,0);
  done(++frame);
  return window.inspectUI().nodes;
}
const [ordersTable,inert,total]=orders();
assert.deepEqual(ordersTable.columns,['Date','Amount']);
assert.deepEqual(inert.actions,[]);
assert.equal(total.value,null);
assert(total.descendingFirst && total.sortable);
redraw=()=>{ orders(); orders(); };
assert((await act(inert,'press')).error);
assert((await act(total,'press')).retained);
assert.equal(sort,true);
assert((await act(total,'press')).retained);
assert.equal(sort,false);
assert((await edit(total,true)).retained);
assert((await edit(total,true)).unchanged);
redraw=()=>{ orders(label); orders(); };
assert.equal((await act(total,'press')).delivered,false);
assert.equal(sort,true);
console.log('PASS table sort direction, toggle, inert and stale columns');

// Board polls precede the visible item list. The application owns the
// links. A request to redraw is not a link event, and a handler can veto.
const connect=put(620,'board_connect:graph'), disconnect=put(646,'board_disconnect:graph');
const event=new Int32Array(memory,680,2);
const handled=[];
let edge;
function model({locked=false,readOnly=false,noConnect=false,poll=true,veto=false,missing=false}={}) {
  const widget=env.__ide_widget;
  widget(board,4,label,0,0,360,0.1,4,+readOnly,0,+noConnect,0);
  if (poll) for (const role of [disconnect,connect]) {
    const result=widget(role,8,0,0,0,680,0,0,0,0,0,0);
    if (result<=0) continue;
    handled.push(role===connect?[...event]:event[0]);
    if (!veto) edge=role===connect?[...event]:undefined;
    assert.equal(widget(role,8,0,0,0,680,0,0,0,0,0,0),0);
  }
  for (const id of missing?[2,4]:[2,3,4]) {
    widget(item,7,0,0,0,380,id,0,+(locked && id===3),0,0,0);
    widget(item,0,0,-1,0,0,0,0,0,0,0,0);
  }
  if (edge) widget(link,8,label,0,0,0,42,...edge,0,0,0);
  widget(board,0,0,-1,0,0,0,0,0,0,0,0);
  done(++frame);
  return window.inspectUI().nodes[0];
}
assert.deepEqual(model({poll:false}).actions,['set_value']);
assert.deepEqual(model({readOnly:true}).actions,['set_value']);
assert(!model({noConnect:true}).actions.includes('connect'));
assert.match((await act(model({locked:true}),'connect',[2,3])).error,/locked/);
assert((await act(model(),'connect',[2,2])).error);
assert((await act(model(),'connect',[2,9])).error);
for (const change of [{locked:true},{readOnly:true},{noConnect:true},{poll:false},{missing:true}]) {
  redraw=()=>{ model(change); model(); };
  const stale=await act(model(),'connect',[2,3]);
  assert(stale.error && !stale.delivered);
}
assert.deepEqual(handled,[]);
redraw=()=>{ model(); model({veto:true}); model(); };
const refused=await act(model(),'connect',[2,3]);
assert(refused.delivered && !refused.retained);
redraw=()=>{ model(); model(); model(); };
assert((await act(model(),'connect',[2,3])).retained);
assert.match((await act(model(),'connect',[3,2])).error,/already linked/);
assert.match((await act(model({locked:true}),'disconnect',42)).error,/locked/);
redraw=()=>{ edge=[2,4]; model(); model(); };
assert.equal((await act(model(),'disconnect',42)).delivered,false);
assert.deepEqual(edge,[2,4]);
redraw=()=>{ model(); model(); model(); };
assert((await act(model(),'disconnect',42)).retained);
assert.deepEqual(handled,[[2,3],[2,3],42]);
assert(waits>0);
delete globalThis.ideFrameWait;
console.log('PASS Board link polling, stale targets, locks, app veto and observed changes');
