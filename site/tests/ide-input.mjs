import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';

export async function checkInput(use,target,snapshot,page) {
  const call=(tool,args={})=>use(tool,{...target,...args});
  const find=label=>snapshot.nodes.find(n=>n.label===label);
  const act=(label,action,value)=>call('interact',{id:find(label).id,action,value});
  const text=async label=>{
    const labels=(await call('inspect_ui')).nodes.map(n=>n.label);
    assert(labels.includes(label),JSON.stringify(labels));
  };
  const key=()=>call('press_key',{key:'Enter'});
  const click=()=>call('drag_app',{x:80,y:30,toX:80,toY:30});
  assert(!find('secret'));
  assert.equal(find('Price').value,12.5);
  assert((await act('Price','set_value','123')).error);
  assert((await act('Price','set_value',98.75)).retained);
  assert((await act('Price','set_value',98.75)).unchanged);
  await text('Changes 1 / cents 9875');
  assert((await act('name','set_value','Tea')).retained);
  await text('Submitted 0: none');
  assert((await act('name','submit')).delivered);
  await text('Submitted 1: Tea');
  assert((await call('press_button',{label:'Locked'})).error);
  for(const label of ['Increment','Row 19','Increment'])
    assert.equal((await call('press_button',{label})).dispatched,label);
  await text('Hits 3');
  const top=async()=> (await call('inspect_app')).items.find(n=>n.label==='Row 0').y;
  const initial=await top();
  assert((await act('rows','scroll_to',-1)).error);
  for(const value of [1000,0]) {
    const result=await act('rows','scroll_to',value);
    assert(result.delivered,JSON.stringify(result));
    const reached=async()=>value?(await top())<initial-500:Math.abs(await top()-initial)<1;
    for(let i=0;i<50 && !await reached();i++) await delay(20);
    assert(await reached(),JSON.stringify({value,initial,y:await top()}));
  }
  await page.evaluate(()=>document.activeElement.blur());
  assert.match((await key()).error,/Focus/);
  for(let i=0;i<3;i++) assert((await click()).dispatched);
  assert(await page.evaluate(()=>document.activeElement.tagName==='IFRAME' &&
    document.activeElement.contentDocument.activeElement.tagName==='CANVAS'));
  await page.keyboard.type('Gym');
  await delay(150);
  const entered=await key();
  assert.equal(entered.dispatched,'Enter',JSON.stringify(entered));
  await text('Submitted 2: Gym');
  assert((await call('drag_app',{x:80,y:128,toX:80,toY:128})).dispatched);
  assert.match((await act('Price','set_value',42)).error,/draft/);
  const focus=await act('name','focus');
  assert(focus.observed?.focused,JSON.stringify(focus));
  assert.equal((await call('read_component',{id:find('Price').id})).node.value,98.75);
  for(const value of [-1,1.234]) assert((await act('Price','set_value',value)).error);
  assert((await act('Price','set_value',42)).retained);
  await text('Changes 2 / cents 4200');
  await act('name','set_value','Bed');
  await key();
  await text('Submitted 3: Bed');
  assert((await act('notes','submit')).error);
  assert((await act('query','set_value','Train')).retained);
  assert((await act('query','submit')).delivered);
  await text('Submitted 4: Train');
  assert((await call('drag_app',{x:80,y:30,toX:150,toY:30})).dispatched);
  assert((await call('drag_app',{x:-1,y:30,toX:150,toY:30})).error);
}
