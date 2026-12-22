// Optional tests for ide-adapters.x in a new disposable IDE session.
import assert from 'node:assert/strict';

export async function checkAdapters(use, target, snapshot) {
  const one = role => snapshot.nodes.find(n=>n.role===role && !n.disabled);
  const read = async id => (await use('read_component',{...target,id})).node;
  async function edit(node,value,action='set_value',reject=false) {
    const id=node.id;
    const before=await read(id);
    const result=await use('interact',{...target,id,action,value});
    const after=await read(id);
    if (reject) {
      assert(result.error,node.role);
      assert.deepEqual(after.value,before.value);
      assert.deepEqual(after.selection,before.selection);
    } else {
      assert(result.delivered,node.role);
      assert.deepEqual(after.value,result.observed.value);
      if (action==='select') assert.deepEqual(after.selection,value);
      if (action==='set_value') assert.deepEqual(after.value,value);
    }
    console.log('CHECK',node.role,action,reject?'rejected':'applied');
    return after;
  }
  const button=one('confirm_button');
  assert.deepEqual(button.actions,['confirm']);
  assert.equal(button.confirmLabel,'Really accept?');
  for (const expected of [0,1]) {
    const result=await use('interact',{...target,id:button.id,action:'confirm'});
    assert(result.dispatched,JSON.stringify({expected,result}));
    const current=await use('inspect_ui',target);
    assert(current.nodes.some(n=>n.label==='Confirmed '+expected),'confirmation '+expected);
  }
  console.log('PASS two distinct confirmation clicks');
  const hue=one('gradient_slider');
  const snapped=await use('interact',{...target,id:hue.id,action:'set_value',value:113});
  assert.equal(snapped.observed.value,120);
  assert((await use('inspect_ui',target)).nodes.some(n=>n.label==='Green on change'),'stale slider color');
  const cases = {
    multi_select:[[1,3],[1,1]], toggle_group:[[2],[0,1]],
    range_slider:[[25,75],[70,20]], histogram_slider:[[25,75],[-1,55]],
    time_picker:[[13,45],[13,42]], time_dial:[[19,30],[24,0]],
    date_picker:['2028-02-29','2027-02-29'], calendar:['2027-02-28','2026-04-31'],
    date_range_picker:[['2027-02-01','2027-02-02'],['2027-02-03','2027-02-01']],
    range_calendar:[['2026-01-01','2026-01-05'],['2026-01-01']],
    color_picker:['#aabbccff','#abc'], prop_vec2:[[2,3],[0,20]],
    prop_vec3:[[1,2,3],[1,2]], prop_vec4:[[0,0.5,1,1],[0,0,0,2]],
    prop_text:['New note','x'.repeat(96)], inline_edit:['New name','x'.repeat(96)],
    chat_composer:['Draft only','x'.repeat(96)], code_editor:['a\u00e9b','x'.repeat(128)]
  };
  for (const [role,[valid,invalid]] of Object.entries(cases)) {
    await edit(one(role),valid);
    await edit(one(role),invalid,'set_value',true);
  }
  const code=one('code_editor');
  await edit(code,[1,2],'select',true);
  await edit(code,[1,3],'select');
  assert.equal((await edit(code,'X','replace_selection')).value,'aXb');
  await edit(snapshot.nodes.find(n=>n.role==='code_editor' && n.disabled),'blocked','set_value',true);
}
