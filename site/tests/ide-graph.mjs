// Run with a fresh build of ide-graph.x and a WebMCP executor.
import assert from 'node:assert/strict';

export async function checkGraph(use,target,snapshot) {
  const get=(role,label)=>snapshot.nodes.find(n=>n.role===role && (!label || n.label===label));
  const editor=get('node_editor'), pad=get('canvas'), spare=get('node','Spare');
  const act=async (node,action,value,outcome='delivered',retained=true)=>{
    const before=snapshot.nodes;
    const result=await use('interact',{...target,id:node.id,action,value});
    assert(result[outcome],JSON.stringify(result));
    snapshot=await use('inspect_ui',target);
    for (const pin of snapshot.nodes.filter(n=>n.pinId!==undefined)) {
      assert.equal(pin.connected,snapshot.nodes.some(n=>n.from===pin.pinId || n.to===pin.pinId));
    }
    if (outcome==='delivered') {
      assert.deepEqual(snapshot.nodes.find(n=>n.id===node.id),result.observed);
      assert.equal(result.retained,action==='click_at'?undefined:retained);
    } else assert.deepEqual(snapshot.nodes,before);
    console.log('CHECK',node.role,action,outcome);
  };
  assert.equal(get('node_input').connected,true);
  assert.equal(get('node_link').linkId,100);
  assert.equal(get('slider').parent,get('node_content').id);
  await act(get('slider'),'set_value',0.75);
  await act(spare,'set_value',[390,110]);
  await act(spare,'set_value',[390,110],'unchanged');
  await act(spare,'set_value',[0],'error');
  await act(editor,'set_value',[-20,10,1.25]);
  assert.deepEqual(get('canvas_controls').value,[-20,10,1.25]);
  await act(editor,'set_value',[0,0,2.5],'error');
  await act(get('canvas_controls'),'set_value',[5,10,1.5]);
  assert.deepEqual(get('node_editor').value,[5,10,1.5]);
  await act(get('canvas_controls'),'set_value',[0,0,5],'error');
  await act(get('canvas_controls'),'set_value',[9,7,4],'delivered',false);
  assert.deepEqual(get('canvas_controls').value,[9,7,2]);
  for (const pair of [[11,30],[21,20],[30,21],[10,20],[10,99],[10]]) {
    await act(editor,'connect',pair,'error');
  }
  await act(editor,'connect',[11,31],'delivered',false);
  await act(editor,'connect',[21,30]);
  assert(snapshot.nodes.some(n=>n.linkId===101 && n.from===21 && n.to===30));
  await act(editor,'delete_node',2,'error');
  await act(editor,'disconnect',101);
  await act(editor,'disconnect',101,'error');
  await act(editor,'delete_node',2);
  assert(!get('node','Spare'));
  await act(spare,'set_value',[0,0],'error');
  await act(editor,'disconnect',100);
  assert(!get('node_link'));
  await act(editor,'connect',[10,20]);
  assert.equal(get('node_link').linkId,100);
  assert(get('label','Created 3 Removed 2 Deleted 1 Zooms 2'));
  for (const point of [[pad.width,0],[0,pad.height],[-1,10],[1],[1,'5']]) {
    await act(pad,'click_at',point,'error');
  }
  await act(pad,'click_at',[0,0]);
  await act(pad,'click_at',[75.5,58]);
  assert(get('label','Clicks 2 Dot 75.500000 58.000000'));
  console.log('PASS graph effects');
}
