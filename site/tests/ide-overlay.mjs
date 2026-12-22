// Run with a fresh build of ide-overlay.x and a WebMCP executor.
import assert from 'node:assert/strict';

export async function checkOverlay(use,target,snapshot) {
  const find=label=>snapshot.nodes.find(n=>n.label===label);
  const has=label=>assert(find(label),label);
  const act=async (label,action='press',reject=false,value)=>{
    const node=typeof label==='string'?find(label):label;
    assert(node,JSON.stringify(label));
    const before=snapshot.nodes;
    const r=await use('interact',{...target,id:node.id,action,value});
    snapshot=await use('inspect_ui',target);
    if (reject) {
      assert(r.error,JSON.stringify(r));
      assert.deepEqual(snapshot.nodes,before);
    } else {
      assert(r.delivered,JSON.stringify(r));
      assert.notEqual(r.retained,false);
    }
    console.log('CHECK',node.role,action,reject?'rejected':'delivered');
  };
  const blocked=async()=>{
    for (const label of ['Before','After']) {
      assert(find(label).disabled && !find(label).actions.length);
      await act(label,'press',true);
    }
  };
  const clear=()=>{
    assert(!snapshot.nodes.some(n=>n.open || n.role==='menu_item'));
    assert(!find('Before').disabled && !find('After').disabled);
  };
  await act('Offline','open',true);
  await act('File','open');
  assert.equal(find('New draft').shortcut,'Ctrl N');
  await act('New draft');
  clear();
  has('Choices 1 Last New draft');
  await act('Options','open');
  await blocked();
  assert.equal(find('Pinned').checked,false);
  assert(find('Discard').danger);
  await act('Unavailable','press',true);
  const item=find('Pinned');
  await act(item);
  clear();
  await act(item,'press',true);
  await act('Options','open');
  assert(find('Pinned').checked);
  await act('Options','dismiss');
  clear();
  for (const [menu,choice] of [['Sam','Profile'],['Document actions','Duplicate']]) {
    await act(menu,'open');
    await act(choice);
    clear();
  }
  has('Choices 4 Last Duplicate');
  await act('Show details');
  await act('Include notes','set_value',false,true);
  await act('Details','dismiss');
  clear();
  await act('Show details');
  assert(find('Include notes').value);
  await act('Apply');
  clear();
  await act('Review draft');
  const approval=find('Approval');
  assert(approval.danger && approval.title==='Approve draft?' &&
    approval.confirmLabel==='Approve' && approval.cancelLabel==='Keep draft');
  await act(approval,'press',true);
  await act(approval,'cancel');
  clear();
  has('Approved 0 Saved 0 Applied 1 Background 0');
  await act('Review draft');
  await act('Approval','confirm');
  await act(approval,'confirm',true);
  clear();
  await act('Edit draft');
  await blocked();
  await act('More');
  await act('Save','press',true);
  await act('Draft','dismiss',true);
  await act('Extra','dismiss');
  assert(find('Draft').open);
  await act('Save');
  clear();
  await act('Edit draft');
  await act('Draft','dismiss');
  clear();
  await act('Open required');
  assert(find('Required').persistent && !find('Required').closeButton);
  await act('Required','dismiss',true);
  await act('Acknowledge');
  await act('Preferences');
  await blocked();
  await act('Notify','set_value',false,true);
  await act('Alerts','dismiss');
  clear();
  await act('Preferences');
  assert(find('Notify').value);
  await act('Done');
  clear();
  has('Approved 1 Saved 1 Applied 1 Background 0');
  console.log('PASS overlay effects');
}
