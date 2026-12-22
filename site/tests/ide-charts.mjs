// Run against a fresh build of ide-charts.x in a disposable IDE session.
import assert from 'node:assert/strict';

export async function checkCharts(use,target,snapshot) {
  const charts=snapshot.nodes.filter(n=>n.data);
  const byRole=new Map(charts.map(n=>[n.role,n]));
  assert.equal(byRole.size,23);
  const data=role=>byRole.get(role).data;
  for (const role of ['line_chart','bar_chart']) {
    assert.deepEqual(data(role).axisLabels,['Jan','Feb','Mar']);
    assert.deepEqual(data(role).series.map(s=>s.name),['Desktop','Mobile']);
    assert.deepEqual(data(role).series[1].values,[1,3,5]);
  }
  assert.deepEqual(data('radar_chart').axisLabels,['Speed','Quality','Size']);
  assert.deepEqual(data('dot_chart').series[0].values,[4,9,2]);
  assert.deepEqual(data('scatter_chart').series[0].points[1],{x:6,y:4,size:3});
  assert.equal(data('donut_chart').items[1].value,9);
  assert.equal(data('candlestick').candles[1].close,11);
  assert.equal(data('ticker').items[0].text,'420');
  assert.equal(data('radial_gauge').items[0].value,36);
  assert.equal(data('uptime').series[0].values[1],0.5);
  assert.deepEqual(data('level_meter').series[0].values,[0.25,0.75]);
  assert.deepEqual(data('sankey').links,[{from:0,to:1,value:8}]);
  assert.equal(data('heatmap').series[0].values[4],5);
  assert.equal(data('calendar_heatmap').truncated,true);
  assert.equal(data('calendar_heatmap').series[0].values.length,64);
  assert.equal(data('calendar_heatmap').count,70);
  assert.deepEqual(data('histogram_slider').series[0].values,[1,3,4,2]);
  assert.deepEqual(data('waveform').series[0].values,[0.25,0.75]);
  assert.equal(data('time_histogram').bucketSeconds,60);
  let events=0;
  async function check(node,action,value,effect) {
    const args={...target,id:node.id};
    const result=await use('interact',{...args,action,value});
    if (effect) {
      assert(result.delivered,node.role);
      events++;
      const read=(await use('read_component',args)).node;
      if (action==='set_value') assert.deepEqual(read.value,value);
      if (node.role==='treemap') assert.equal(read.selected,value);
    } else assert(result.error,node.role);
    const labels=(await use('find_component',{...target,role:'label'})).nodes.map(n=>n.label);
    assert(labels.includes('Events '+events),JSON.stringify(labels));
    if (effect) assert(labels.includes(effect),effect);
    console.log('CHECK',node.role,action,effect?'delivered':'rejected');
  }
  for (const node of charts) {
    if (!node.actions.length) await check(node,'activate',0);
    else if (node.actions.includes('activate')) {
      const i=node.role==='heatmap'?4:node.markCount-1;
      if (node.data.items) assert(node.data.items[i].name);
      await check(node,'activate',i,node.label+' '+i);
      await check(node,'activate',node.markCount);
    }
  }
  for (const [role,value,bad,effect] of [
    ['waveform',0.75,1.1,'Seek'],['histogram_slider',[25,75],[75,25],'Price range'],
    ['time_histogram',[1260,1380],[1200,1500],'Time range']
  ]) {
    await check(byRole.get(role),'set_value',value,effect);
    await check(byRole.get(role),'set_value',bad);
  }
  assert.equal(events,12);
  for (const [role,value] of [['waveform',0.3],['histogram_slider',[25,60]]]) {
    const args={...target,id:byRole.get(role).id,action:'set_value',value};
    const changed=await use('interact',args);
    assert(changed.delivered);
    assert.equal(changed.retained,role==='waveform');
    const again=await use('interact',args);
    const labels=(await use('find_component',{...target,role:'label'})).nodes;
    events++;
    assert(labels.some(n=>n.label==='Events '+events),role+' repeated event');
    assert(again.unchanged,role);
    console.log('PASS repeat',role);
  }
  console.log('PASS chart data and events');
}
