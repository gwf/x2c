// Run against a new instance of ide-grid.x using WebMCP only.
import assert from 'node:assert/strict';

export async function checkGrid(use,target) {
  const query = async (role,label) => (await use('find_component',{...target,role})).nodes
    .filter(n=>label===undefined || n.label===label);
  const one = async (role,label) => {
    const matches=await query(role,label);
    assert.equal(matches.length,1,label);
    return matches[0];
  };
  const read = async node => (await use('read_component',{...target,id:node.id})).node;
  async function act(node,value,action='set_value',reject=false) {
    const result=await use('interact',{...target,id:node.id,action,...(value===undefined?{}:{value})});
    if (reject) assert(result.error,node.id);
    else {
      assert(result.delivered,node.id);
      if (action!=='press') assert(result.retained,node.id);
    }
    console.log('CHECK',node.role,action,reject?'rejected':'delivered');
  }
  const docs=await one('tree','Docs');
  await act(docs,true);
  const guide=await one('tree','Guide');
  assert.equal(guide.parent,docs.id);
  await act(guide,undefined,'press');
  await one('label','Opened Guide');
  await act(docs,false);
  assert.equal(await read(guide),undefined);
  await act(guide,undefined,'press',true);
  const source=await one('tree_row','Source'), file=await one('tree_row','view.x');
  assert.equal(file.parent,source.id);
  await act(file,true,'set_selected');
  await one('label','Selection changes 1');
  await act(file,undefined,'press');
  await one('label','Activated 2');
  await act(source,false);
  assert.equal(await read(file),undefined);
  await act(source,true);
  assert((await read(file)).selected);
  const grid=await one('data_grid','Tasks');
  assert.deepEqual(grid.columns,['ID','Task','Notes']);
  assert(grid.lastExclusive<grid.rowCount);
  const row=(await query('grid_row'))[0];
  const cell=async (title,index)=>(await query('grid_edit',title)).find(n=>n.row===index);
  const task=await cell('Task',0), notes=await cell('Notes',0);
  await act(row,true);
  await act(row,undefined,'press');
  await one('label','Clicked 0');
  await act(task,'x'.repeat(task.maxBytes+1),'set_value',true);
  await act((await query('data_grid_cell_text','0'))[0],'bad','set_value',true);
  await one('label','Commits 0');
  await act(task,'First');
  await act(notes,'Reviewed');
  await one('label','Commits 2');
  await act(grid,24,'set_value',true);
  await act(grid,23);
  assert.equal(await read(task),undefined);
  await act(task,'stale','set_value',true);
  assert.equal((await cell('Task',23)).value,'Task 23');
  const beforeSort=await cell('Task',23);
  await act(await one('grid_column','ID'),true);
  await act(beforeSort,'wrong record','set_value',true);
  assert.equal((await cell('Task',23)).value,'First');
  assert.equal((await cell('Notes',23)).value,'Reviewed');
  await act(await one('grid_column','Task'),false,'set_value',true);
  await one('label','Commits 2');
  console.log('PASS hierarchy and edit effects');
}
