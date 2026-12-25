// The inspector publishes copies at frame end. Never retain guest pointers.
export function inspectUI(env, memory, wake) {
  const frameWait = ms => globalThis.ideFrameWait?.(ms) ?? new Promise(resolve => setTimeout(resolve,ms));
  const decoder = new TextDecoder();
  const groups = [];
  let snapshot, pending;
  function string(address) {
    const bytes = new Uint8Array(memory(), Number(address));
    return decoder.decode(bytes.subarray(0, bytes.indexOf(0)));
  }
  // A scoped ID survives a reorder. Keep name-only requests for unique
  // fields, but bind the edit itself to the ID that resolved the request.
  const same = (row,args) => args.id === undefined ?
    row.inspector === args.inspector && row.field === args.field : row.id === args.id;
  function valid(row, value) {
    switch (row.type) {
      case 'bool': return typeof value === 'boolean';
      case 'color': return typeof value === 'string' && /^#[0-9a-f]{8}$/i.test(value);
      case 'enum': return Number.isInteger(value) && value >= 0 && value < row.items.length;
      case 'int':
        if (!Number.isInteger(value) || value < -2147483648 || value > 2147483647) return false;
        break;
      case 'double':
        if (!Number.isFinite(value)) return false;
        break;
      case 'float':
        if (!Number.isFinite(value) || !Number.isFinite(Math.fround(value))) return false;
        value = Math.fround(value);
        break;
      default: return false;
    }
    return row.min === undefined || (value >= row.min && value <= row.max);
  }
  let nodes = [], parents = [], command;
  const parent = () => parents.at(-1);
  function add(node, container = false) {
    node.id ??= node.role+":"+nodes.length;
    node.parent = parent()?.id ?? null;
    node.actions ??= [];
    nodes.push(node);
    if (container) parents.push(node);
  }
  const encoder = new TextEncoder();
  const equal = (a,b) => Array.isArray(a) ? Array.isArray(b) && a.length===b.length && a.every((v,i)=>v===b[i]) : a===b;
  function storedValue(node,value) {
    const f=Math.fround;
    if (node.role==='gradient_slider' && node.step>0) {
      const steps=Math.round((value-node.min)/node.step);
      return f(Math.min(node.max,node.min+steps*node.step));
    }
    if (node.type==='float') return f(value);
    if (node.role!=='histogram_slider') return value;
    // CUI stores each thumb through a normalized float position. Write the
    // round trip once so the following draw does not signal a second edit.
    const span=f(node.max-node.min);
    if (!(span>0 && Number.isFinite(span))) return value;
    return value.map(x=>{
      const position=f(f(f(x)-node.min)/span);
      return Math.max(node.min,Math.min(node.max,f(node.min+f(position*span))));
    });
  }
  function date(value) {
    if (typeof value!=='string' || !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value) || value.startsWith('0000')) return false;
    const d = new Date(value+'T00:00:00Z');
    return Number.isFinite(+d) && d.toISOString().startsWith(value);
  }
  function validSelection(node,value) {
    const bytes = encoder.encode(node.value);
    return Array.isArray(value) && value.length===2 && value.every(i=>
      Number.isInteger(i) && i>=0 && i<=bytes.length && (bytes[i]&192)!==128);
  }
  function replacement(node,value) {
    const [start,end] = [...node.selection].sort((a,b)=>a-b);
    const bytes = encoder.encode(node.value);
    return decoder.decode(bytes.slice(0,start))+value+decoder.decode(bytes.slice(end));
  }
  // Plan on a copy both when accepting the command and during the live
  // widget call. Index-based edits must still refer to the same records.
  const modes=['smooth','free','linear','step'];
  function plan(node,action,value) {
    const {role,min,max}=node, f=Math.fround;
    const number=x=>Number.isFinite(x) && Number.isFinite(f(x));
    const within=x=>number(x) && x>=min && x<=max;
    const same=(a,b)=>equal(a,b)?{unchanged:true}:null;
    if (role==='timeline_editor') {
      if (action==='press') return {op:5};
      if (action==='set_value' && within(value)) return same(node.value,f(value)) || {op:1,time:f(value)};
      if (action==='set_range' && Array.isArray(value) && value.length===2 && value.every(within) &&
          f(value[0])<f(value[1])) return same(node.range,value.map(f)) || {op:1,range:value.map(f)};
      return;
    }
    if (role==='timeline_track') {
      const field={set_locked:'locked',set_muted:'muted',set_collapsed:'collapsed'}[action];
      if (typeof value==='boolean') return same(node[field],value) || {op:1,field};
      return;
    }
    const event=role==='event_track', gradient=role==='gradient_editor', clips=role==='timeline_clips';
    const track=role==='timeline_keys' || clips;
    const list=structuredClone(node.records);
    const insert=action==='insert', remove=action==='remove';
    const args=Array.isArray(value)?[...value]:[value];
    const i=insert?-1:args.shift();
    if (!insert && (!Number.isInteger(i) || i<0 || i>=list.length)) return;
    const old=list[i];
    if (action==='set_selected') {
      if (track) {
        if (args.length!==1 || ![0,1].includes(args[0])) return;
        if (old.selected===!!args[0]) return {unchanged:true};
        old.selected=!!args[0];
      } else {
        if (args.length) return;
        if (node.selected===i) return {unchanged:true};
      }
      return {op:4,index:i,list};
    }
    if (remove) {
      if (args.length) return;
      list.splice(i,1);
      return {op:3,index:i,list};
    }
    if (clips) {
      if (!args.every(number)) return;
      const [start,end]=args.map(f);
      const move=action==='move_clip';
      if (args.length!==(move?1:2)) return;
      const stop=move?f(start+(old.end-old.start)):end;
      const offset=move?old.offset:f(old.offset+(start-old.start));
      if (!within(start) || !within(stop) || stop<=start || !number(offset) || offset<0 ||
          start<list[i-1]?.end || stop>list[i+1]?.start) return;
      if (start===old.start && stop===old.end) return {unchanged:true};
      Object.assign(old,{start,end:stop,offset});
      return {op:1,index:i,list};
    }
    if (!within(args[0])) return;
    let x=event?args[0]:f(args[0]), record;
    if (event) {
      if (args.length!==1) return;
      if (node.step>0) {
        const units=(x-min)/node.step;
        if (!Number.isFinite(units) || Math.abs(units-Math.round(units))>1e-7) return;
        x=Math.min(max,min+Math.round(units)*node.step);
      }
      record={x};
    } else if (gradient) {
      if (args.length!==2 || !valid({type:'color'},args[1])) return;
      record={x,color:args[1].toLowerCase()};
    } else {
      if (![2,3,7].includes(args.length) || !number(args[1])) return;
      const y=f(args[1]), mode=args.length>=3?args[2]:old?.mode??'smooth';
      if (!modes.includes(mode) || y<node.yMin || y>node.yMax) return;
      const handles=args.length===7?args.slice(3):old?.handles??[0,0,0,0];
      if (!handles.every(number) || (args.length===7 && (mode!=='free' || handles[0]>0 || handles[2]<0))) return;
      if (!insert && (x<=list[i-1]?.x || x>=list[i+1]?.x)) return;
      record={x,y,mode,handles:handles.map(f)};
      if (track) record.selected=old?.selected??false;
    }
    if (!insert) {
      if (JSON.stringify(record)===JSON.stringify(old)) return {unchanged:true};
      list.splice(i,1);
    }
    if (list.some(p=>p.x===x)) return;
    const next=list.findIndex(p=>p.x>x);
    const index=next<0?list.length:next;
    list.splice(index,0,record);
    return {op:insert?2:1,index,list};
  }
  env.__ide_sequence=(rolePtr,key,labelPtr,disabled,metaPtr,buffer,names)=>{
    const m=new Float64Array(memory(),Number(metaPtr),16);
    const role=string(rolePtr), label=string(labelPtr);
    const node={role,label,id:role+':'+(key>>>0).toString(16),disabled:!!disabled,actions:[],sequence:true};
    const timeline=role==='timeline_editor', track=role==='timeline_track';
    const keys=role==='timeline_keys', clips=role==='timeline_clips';
    let data;
    if (timeline) {
      Object.assign(node,{min:m[4],max:m[5],fps:m[6],trackCount:m[0],truncated:m[0]>128});
      if (m[8]) { node.value=m[7]; node.actions.push('set_value'); }
      if (m[9]) { node.range=[m[10],m[11]]; node.actions.push('set_range'); }
      node.actions.push('press');
    } else if (track) {
      Object.assign(node,{id:parent().id+'/track/'+m[0],index:m[0],depth:m[1],group:!!m[2],
        collapsed:!!m[4],muted:!!m[5],locked:!!m[6]});
      if (node.group) node.actions.push('set_collapsed');
      if (m[7]) node.actions.push('set_muted','set_locked');
    } else {
      const count=m[0], n=Math.min(count,128);
      if (keys || clips) Object.assign(node,{id:parent().id+'/'+role,label:parent().label});
      Object.assign(node,{count,min:m[4],max:m[5],truncated:n<count});
      if (!clips) node.capacity=m[1];
      if (!keys && !clips) node.selected=m[2];
      if (role==='curve_editor') Object.assign(node,{yMin:m[6],yMax:m[7]});
      if (role==='event_track') node.step=m[6];
      data=new Float64Array(memory(),Number(buffer),128*8);
      const labels=clips?new BigUint64Array(memory(),Number(names),n):null;
      node.records=Array.from({length:n},(_,i)=>{
        const v=data.subarray(i*8,i*8+8);
        if (clips) return {name:labels[i]?string(labels[i]):'',start:v[0],end:v[1],offset:v[2],selected:!!v[3]};
        if (role==='event_track') return {x:v[0]};
        if (role==='gradient_editor') return {x:v[0],color:'#'+Array.from(v.slice(1,5),b=>b.toString(16).padStart(2,'0')).join('')};
        return {x:v[0],y:v[1],mode:modes[v[2]],handles:Array.from(v.slice(3,7)),...(keys && {selected:!!v[7]})};
      });
      node.disabled ||= !!m[9] || node.truncated;
      if (count) {
        node.actions.push(...(clips?['move_clip','trim_clip']:['edit']));
        if (m[8]) node.actions.push('set_selected');
      }
      if (!clips && count<m[1] && count<128 && !m[10]) node.actions.push('insert');
      if (count>(keys || clips || role==='event_track'?0:2) && !m[11]) node.actions.push('remove');
    }
    add(node,timeline || track);
    if (!command || command.done || command.frame || command.id!==node.id || !command.active() ||
        node.disabled || !node.actions.includes(command.action) ||
        JSON.stringify(node.records)!==JSON.stringify(command.before.records)) return 0;
    const edit=plan(node,command.action,command.value);
    if (!edit?.op) return 0;
    if (timeline) {
      if (edit.range) { m[3]=1; m.set(edit.range,10); }
      if (edit.time!==undefined) m[7]=edit.time;
    } else if (track) m[{collapsed:4,muted:5,locked:6}[edit.field]]=Number(command.value);
    else {
      m[0]=edit.list.length;
      m[2]=edit.op===3?Math.min(edit.index,m[0]-1):edit.index;
      m[3]=edit.index;
      edit.list.forEach((p,i)=>{
        const at=i*8;
        if (clips) data.set([p.start,p.end,p.offset,Number(p.selected)],at);
        else if (p.color) data.set([p.x,...p.color.slice(1).match(/../g).map(b=>parseInt(b,16))],at);
        else if (p.handles) data.set([p.x,p.y,modes.indexOf(p.mode),...p.handles,Number(!!p.selected)],at);
        else data[at]=p.x;
      });
      command.records=edit.list;
      command.index=edit.index;
    }
    command.done=true;
    return edit.op;
  };
  // Only offer structural changes when the app polls for the event.
  // The application owns topology and may veto edits.
  const graphEvents=['connect','disconnect','delete_node'];
  function graphError(editor,action,value,tree) {
    const children=tree.filter(n=>n.editor===editor.id);
    const links=children.filter(n=>n.role==='node_link');
    const unique=(key,id)=>{
      if (!Number.isInteger(id)) return;
      const found=children.filter(n=>n[key]===id);
      if (found.length===1 && !found[0].disabled) return found[0];
    };
    if (editor.role==='board') {
      const remove=action==='disconnect';
      const link=remove && unique('linkId',value);
      if (remove && !link) return 'Expected one enabled Board link ID';
      const pair=remove?[link.from,link.to]:value;
      if (!Array.isArray(pair) || pair.length!==2) return 'Expected [fromItemId,toItemId]';
      const from=unique('itemId',pair[0]), to=unique('itemId',pair[1]);
      if (!from || !to) return 'Expected two visible, enabled Board items';
      if (from===to) return 'Connect different Board items';
      if (from.locked || to.locked) return 'Board item locked';
      if (!remove && children.some(n=>n.role==='board_link' &&
          ((n.from===pair[0] && n.to===pair[1]) || (n.from===pair[1] && n.to===pair[0]))))
        return 'Board items already linked';
      return null;
    }
    if (action==='disconnect') return unique('linkId',value)?null:'Expected one enabled link ID';
    if (action==='delete_node') {
      const card=unique('nodeId',value);
      if (!card) return 'Expected one enabled node ID';
      if (children.some(n=>n.parent===card.id && n.pinId!==undefined &&
          links.some(l=>l.from===n.pinId || l.to===n.pinId))) return 'Disconnect this node first';
      return null;
    }
    if (!Array.isArray(value) || value.length!==2) return 'Expected [outputPinId,inputPinId]';
    const a=unique('pinId',value[0]), b=unique('pinId',value[1]);
    if (a?.role!=='node_output' || b?.role!=='node_input') return 'Expected an enabled output and input in this editor';
    if (a.parent===b.parent) return 'Connect pins on different nodes';
    if (a.pinType>0 && b.pinType>0 && a.pinType!==b.pinType) return 'Incompatible pin types';
    if (links.some(l=>l.to===b.pinId)) return 'Disconnect the occupied input first';
    return null;
  }
  // CUI answers pin queries from the previous frame. Publish connectivity
  // from the same submitted links as the rest of this snapshot.
  let graphStart;
  function finishGraph() {
    const members=nodes.slice(graphStart);
    const connected=new Set();
    for (const n of members) if (n.role==='node_link') {
      connected.add(n.from);
      connected.add(n.to);
    }
    for (const n of members) if (n.pinId!==undefined) n.connected=connected.has(n.pinId);
    graphStart=undefined;
  }
  // CUI reports Board events at begin, before the application submits its
  // items. Request a full frame without changing the model first. Only hand
  // the event to the next poll if the targets are still valid in that frame.
  function boardEvent(action,address,disabled) {
    const board=parents.findLast(n=>n.role==='board');
    if (!board || board.readOnly || board.disabled || disabled ||
        (action==='connect' && board.noConnect)) return 0;
    if (!board.actions.includes(action)) board.actions.push(action);
    if (!command || command.id!==board.id || command.action!==action ||
        command.done || command.error || !command.active()) return 0;
    if (!command.ready) return -1;
    const values=[command.value].flat();
    new Int32Array(memory(),Number(address),values.length).set(values);
    command.done=true;
    return 1;
  }
  function checkBoard() {
    const {id,action,value}=command;
    const boards=nodes.filter(n=>n.id===id);
    if (boards.length!==1 || !allowed(boards[0],action,value) || command.ready)
      return 'Board or event handler changed. Inspect again.';
    const error=graphError(boards[0],action,value,nodes);
    if (error) return error;
    if (action==='disconnect') {
      const link=tree=>tree.find(n=>n.editor===id && n.linkId===value);
      const before=link(snapshot.nodes), current=link(nodes);
      if (before.from!==current.from || before.to!==current.to)
        return 'Board link changed. Inspect again.';
    }
    command.ready=true;
  }
  function graph(node,key,address,a,b,c,count) {
    const {role}=node;
    if (role==='board_connect' || role==='board_disconnect')
      return boardEvent(role==='board_connect'?'connect':'disconnect',address,node.disabled);
    const board=role==='board_item' || role==='board_link';
    const editor=parents.findLast(n=>n.role===(board?'board':'node_editor'));
    const event=graphEvents.includes(role);
    if (event) {
      if (!editor || node.disabled || nodes.length<=graphStart) return 0;
      if (!editor.actions.includes(role)) editor.actions.push(role);
      node=editor;
    } else {
      node.id=role+':'+(key>>>0).toString(16);
      if (role==='canvas') {
        canvases.set(key,node);
        canvasSize(node,a,b);
      } else if (role==='node_editor' || role==='board' || role==='canvas_controls') {
        node.minZoom=a; node.maxZoom=b;
        if (role==='board') Object.assign(node,{readOnly:!!c,noConnect:!!count});
        if (role==='node_editor') graphStart=nodes.length+1;
      } else {
        if (!editor) return 0;
        node.editor=editor.id;
        node.id=editor.id+'/'+role+':'+a;
        if (role==='board_item') Object.assign(node,{itemId:a,selected:!!b,locked:!!c || editor.readOnly});
        else if (role==='node') Object.assign(node,{nodeId:a,selected:!!b});
        else if (role==='node_link' || role==='board_link') Object.assign(node,{linkId:a,from:b,to:c,selected:!!count});
        else Object.assign(node,{pinId:a,pinType:b});
      }
      if (address && role!=='canvas') {
        node.type='vector';
        node.value=Array.from(new Float32Array(memory(),Number(address),role==='node' || role==='board_item'?2:3));
        node.actions=node.locked?[]:['set_value'];
      }
      add(node,['node_editor','node','board','board_item'].includes(role));
    }
    if (!command || command.done || command.frame || !command.active() || command.id!==node.id ||
        command.action!==(event?role:role==='canvas'?'click_at':'set_value') ||
        (event ? node.disabled || graphError(node,role,command.value,nodes) : !allowed(node,command.action,command.value))) return 0;
    const values=[command.value].flat();
    const ArrayType=event?Int32Array:Float32Array;
    new ArrayType(memory(),Number(address),values.length).set(values);
    command.done=true;
    return 1;
  }
  function allowed(node, action, value) {
    if (node.disabled || !node.actions.includes(action)) return false;
    if (graphEvents.includes(action)) return true;
    if (action==='click_at') return Array.isArray(value) && value.length===2 &&
      value.every((v,i)=>Number.isFinite(v) && v>=0 && Math.fround(v)<(i?node.height:node.width));
    if (node.minZoom!==undefined && !(Array.isArray(value) && Number.isFinite(value[2]) &&
        Math.fround(value[2])>=node.minZoom && Math.fround(value[2])<=node.maxZoom)) return false;
    if (node.sequence) return !!plan(node,action,value);
    if (action==='scroll_to') return Number.isFinite(value) && value>=0 && Number.isFinite(Math.fround(value));
    if (['open','dismiss','confirm','cancel','submit','focus'].includes(action)) return value===undefined;
    if (action === 'press') return node.role!=='table_column' || value===undefined;
    if (action==='activate') return Number.isInteger(value) && value>=0 && value<node.markCount;
    if (node.type==='interval') return Array.isArray(value) && value.length===2 && value.every(Number.isFinite) &&
      value[0]>=node.min && value[1]<=node.max && value[0]<=value[1];
    if (action==='set_selected') return typeof value==='boolean';
    if (action==='select') return validSelection(node,value);
    if (node.type==='selection') return Array.isArray(value) && (!node.exclusive || value.length===1) &&
      value.every((v,i)=>Number.isInteger(v) && v>=0 && v<node.items.length && (!i || value[i-1]<v));
    if (node.type==='date') return date(value);
    if (node.type==='dates') return Array.isArray(value) && value.length===2 && value.every(date) && value[0]<=value[1];
    if (node.type==='time') return Array.isArray(value) && value.length===2 && value.every(Number.isInteger) &&
      value[0]>=0 && value[0]<24 && value[1]>=0 && value[1]<60 && value[1]%node.minuteStep===0;
    if (node.type==='range' || node.type==='vector') return Array.isArray(value) && value.length===node.value.length &&
      value.every(v=>Number.isFinite(v) && Number.isFinite(Math.fround(v)) &&
        (node.min===undefined || (v>=node.min && v<=node.max))) && (node.type!=='range' || value[0]<=value[1]);
    if (action==='replace_selection') {
      if (typeof value!=='string' || !validSelection(node,node.selection)) return false;
      value=replacement(node,value);
    }
    if (node.role==='money_input') {
      if (node.focused || !Number.isFinite(value) || value<0) return false;
      // Match CUI's 64-byte grouped display buffer and decimal precision.
      const fixed=value.toFixed(node.decimals);
      const digits=BigInt(Math.trunc(value)).toString().length;
      const suffix=node.decimals ? node.decimals+1 : 0;
      return Number(fixed)===value && digits+Math.floor((digits-1)/3)+suffix<64;
    }
    if (node.type === 'string')
      return typeof value === 'string' && !value.includes('\0') && value.isWellFormed() &&
        encoder.encode(value).length <= node.maxBytes;
    return valid(node,value);
  }
  const grids=[];
  function closeRow(grid) {
    if (grid.cell) parents.pop();
    if (grid.row) parents.pop();
    grid.cell=grid.row=null;
    grid.column=-1;
  }
  // Grid row and cell IDs address the current view. Rows are positional,
  // so clients must inspect again after a sort, filter or scroll.
  function hierarchy(node,kind,key,scope,address,min,max,step,count,cap) {
    const {role,label}=node, grid=grids.at(-1);
    const data=new DataView(memory()), p=Number(address);
    node.actions=[];
    let apply;
    const flag=()=>{
      Object.assign(node,{type:'bool',value:!!data.getUint8(p)});
      node.actions.push('set_value');
      apply=v=>data.setUint8(p,Number(v));
    };
    if (kind==='grid') {
      node.id=role+':'+(key>>>0).toString(16);
      Object.assign(node,{rowCount:step,columns:[]});
      if (role==='data_grid') Object.assign(node,{first:min,lastExclusive:max});
      if (address) {
        Object.assign(node,{type:'int',value:data.getInt32(p,true),min:0,max:step-1});
        node.actions.push('set_value');
        apply=v=>data.setInt32(p,v,true);
      }
      grids.push({node,column:-1,rows:new Map()});
      add(node,true);
    } else if (role==='tree' || role==='tree_cell') {
      node.id=role+':'+(key>>>0).toString(16);
      node.leaf=!address;
      if (address) { flag(); node.expanded=node.value; }
      if (role==='tree') {
        node.selected=!!max;
        if (!address) node.actions.push('press');
      } else node.depth=step;
      add(node,role==='tree' && !!min);
    } else if (kind==='header') {
      const table=role==='table_column';
      const owner=table?parent():grid?.node;
      if (!owner?.columns) return 0;
      node.id=owner.id+'/column/'+min;
      node.column=min;
      owner.columns.push(label);
      if (table) Object.assign(node,{sortable:!!address,descendingFirst:!!step});
      if (address) {
        flag();
        node.sorted=!!max;
        if (table) node.actions.push('press');
        else if (node.sorted) grid.order='/sort/'+min+'/'+Number(node.value);
        if (!max) node.value=null;
      }
      add(node);
    } else if (!grid) return 0;
    else if (role==='grid_row' || role==='tree_row') {
      closeRow(grid);
      node.id=grid.node.id+(role==='grid_row'?grid.order||'':'')+'/row/'+min;
      node.row=min;
      node.actions.push('press');
      if (role==='grid_row' && address) { flag(); node.selected=node.value; }
      if (role==='tree_row') {
        Object.assign(node,{parentRow:max,selected:!!(step&4),loading:!!(step&8),
          leaf:count<0 && !(step&1),expanded:!!(step&2)});
        node.actions.push('set_selected');
        if (!node.loading && count>=0) {
          node.actions.push('set_value');
          node.type='bool';
          node.value=node.expanded;
        }
        grid.column=0;
      }
      add(node,true);
      if (grid.rows.has(max) && role==='tree_row') node.parent=grid.rows.get(max);
      grid.rows.set(min,node.id);
      grid.row=node;
    } else {
      if (!grid.row) return 0;
      if (kind!=='inside') {
        if (grid.cell) parents.pop();
        grid.cell=null;
        grid.column++;
      }
      const column=grid.column;
      Object.assign(node,{row:grid.row.row,column,title:grid.node.columns[column],
        id:grid.row.id+'/cell/'+column+(kind==='inside'?'/edit':'')});
      if (role==='grid_edit') {
        if (kind==='inside' && !grid.cell) return 0;
        Object.assign(node,{label:node.title,type:'string',value:string(address),maxBytes:Number(cap)-1});
        node.actions.push('set_value');
        apply=v=>new Uint8Array(memory(),p,Number(cap)).set(encoder.encode(v+'\0'));
      }
      add(node,kind==='custom');
      if (kind==='custom') grid.cell=node;
    }
    if (!command || command.error || command.done || command.frame || command.id!==node.id ||
        !command.active() || !allowed(node,command.action,command.value)) return 0;
    if (role==='table_column') {
      if (node.label!==command.before.label || node.value!==command.before.value ||
          node.descendingFirst!==command.before.descendingFirst) return 0;
      command.direction=command.action==='press' ?
        (node.sorted ? !node.value : node.descendingFirst) : command.value;
      apply(command.direction);
      command.done=true;
      return 1;
    }
    if (role==='grid_edit' && (node.value!==command.before.value || node.title!==command.before.title)) return 0;
    command.done=true;
    if (command.action==='press') return 2;
    if (command.action==='set_selected') return node.selected===command.value?0:3;
    if (equal(node.value,command.value)) return 0;
    apply?.(command.value);
    return 1;
  }
  // The generated wrapper sends a bounded preview immediately before
  // its widget call. Copy samples now, while the guest arrays are live.
  let plot;
  env.__ide_datum=(kindPtr,namePtr,textPtr,values,count,a,b,c,d,e)=>{
    const kind=string(kindPtr), name=namePtr?string(namePtr):'';
    const chart=plot??={};
    const append=(key,item)=>(chart[key]??=[]).push(item);
    switch (kind) {
      case 'axis': case 'row': case 'column': case 'node':
        append(kind+'Labels',name);
        if (count>64) chart.truncated=true;
        break;
      case 'item': append('items',{name,value:a}); break;
      case 'entry': Object.assign(chart,{time:name,description:textPtr?string(textPtr):''}); break;
      case 'ticker': append('items',{name,text:textPtr?string(textPtr):'',delta:a}); break;
      case 'link': append('links',{from:a,to:b,value:c}); break;
      case 'candle': append('candles',{name,open:a,high:b,low:c,close:d,volume:e}); break;
      case 'point': chart.series.at(-1).points.push({x:a,y:b,size:c}); break;
      case 'scatter': case 'series': {
        const n=Math.min(64,Math.max(0,count));
        if (n<count) chart.truncated=true;
        if (kind==='scatter') append('series',{name,count,points:[]});
        else append('series',{name,count,values:values?
          Array.from(new Float32Array(memory(),Number(values),n)):Array(n).fill(0)});
        break;
      }
    }
  };
  function chartNode(node,kind,address,min,max,step,count) {
    const {role}=node, chart=node.data;
    chart.count=count;
    if (role==='heatmap') Object.assign(chart,{rows:min,columns:max});
    if (role==='calendar_heatmap') chart.start=[min,max,step];
    if (role==='treemap') node.selected=min;
    if (role==='sankey') {
      Object.assign(chart,{nodeCount:min,linkCount:max});
      if (min>64 || max>64) chart.truncated=true;
    } else if (count>(['line_chart','bar_chart','radar_chart','scatter_chart','dot_chart','uptime','time_histogram'].includes(role)?16:64))
      chart.truncated=true;
    if (role==='dot_chart') Object.assign(chart,{xMin:min,xMax:min===max?step-1:max});
    if (['radial_gauge','meter','context_meter'].includes(role)) Object.assign(chart,{min,max});
    if (kind==='interval') Object.assign(chart,{start:min,bucketSeconds:max,buckets:step});
    if (kind==='mark' && count>0) {
      node.actions=['activate'];
      node.markCount=count;
    } else if (kind==='seek' && address && count>0) {
      Object.assign(node,{actions:['set_value'],type:'float',min:0,max:1,
        value:new DataView(memory()).getFloat32(Number(address),true)});
    } else if (kind==='interval' && address && step>0 && max>0) {
      Object.assign(node,{actions:['set_value'],type:'interval',min,max:min+max*step,
        value:Array.from(new Float64Array(memory(),Number(address),2))});
    }
  }
  // A closing CUI layer can still submit its children for animation.
  // Keep them out of the interactive tree until the next real opening.
  let layers=[], openOrder=[];
  const clickTargets=new WeakMap();
  function clickTarget(node,address,hovered) {
    const [x,y,w,h]=new Float32Array(memory(),Number(address),4);
    if (w>0 && h>0) clickTargets.set(node,{x:x+w/2,y:y+h/2,w,h,hovered:!!hovered});
    else if (node.type!=='string') node.actions=[];
  }
  function overlay(node,kind,key,scope,address,a,b,c,items,count) {
    const {role}=node;
    node.id=role+':'+(key>>>0).toString(16);
    const data=new DataView(memory());
    if (kind==='choice') {
      node.checked=!!a;
      node.danger=!!b;
      if (items) node.shortcut=string(items);
      node.actions=['press'];
    } else if (kind==='confirm') {
      const [title,description,confirmLabel,cancelLabel]=[0,1,2,3].map(i=>{
        const ptr=data.getBigUint64(Number(items)+8*i,true);
        return ptr?string(ptr):'';
      });
      Object.assign(node,{open:true,title,description,confirmLabel,cancelLabel,danger:!!a,actions:['confirm','cancel']});
    } else {
      node.open=!!a;
      if (role==='dialog' || role==='sheet') {
        if (items) node.description=string(items);
        node.persistent=!!b;
        node.closeButton=!c;
        if (node.open && !(b && c)) node.actions=['dismiss'];
      } else if (node.open) node.actions=['dismiss'];
      else if (!['popover','dialog','sheet','board_menu','tree_table_menu'].includes(role)) {
        node.actions=['open'];
        if (role==='menu_bar_menu') clickTarget(node,address,count);
      }
    }
    if (node.open || scope) layers.push({node,start:nodes.length});
    add(node,!!scope);
    if (!command || command.done || command.frame || node.id!==command.id ||
        !command.active() || !allowed(node,command.action,command.value)) return 0;
    command.done=true;
    return ['dismiss','cancel'].includes(command.action)?2:1;
  }
  function finishLayer(node) {
    if (node?.open!==undefined) {
      const layer=layers.findLast(l=>l.node===node);
      if (layer) layer.end=nodes.length;
    }
  }
  function restrictLayers() {
    const closing=layers.filter(l=>!l.node.open);
    layers=layers.filter(l=>l.node.open);
    openOrder=openOrder.filter(id=>layers.some(l=>l.node.id===id));
    for (const {node} of layers) if (!openOrder.includes(node.id)) openOrder.push(node.id);
    const top=layers.findLast(l=>l.node.id===openOrder.at(-1));
    if (top) {
      const end=top.end??top.start+1;
      nodes.forEach((n,i)=>{ if (i<top.start || i>=end) n.disabled=true; });
    }
    if (closing.length) nodes=nodes.filter((n,i)=>!closing.some(l=>i>=l.start && i<l.end &&
      (i!==l.start || !n.actions.includes('open'))));
    layers=[];
  }
  async function clickTrigger(node,active) {
    const canvas=document.querySelector('canvas');
    const {x:clientX,y:clientY}=clickTargets.get(node);
    if (!(clientX>=0 && clientY>=0 && clientX<canvas.clientWidth && clientY<canvas.clientHeight))
      return {error:'Trigger outside view'};
    const send=(type,buttons)=>canvas.dispatchEvent(new MouseEvent(type,
      {view:window,bubbles:true,cancelable:true,clientX,clientY,buttons,button:0}));
    // CUI's bar switches menus on hover. Verify the live hit before
    // pressing so an obscured or moved trigger cannot click through.
    const frame=snapshot.frame, until=performance.now()+1500;
    send('mousemove',0);
    wake();
    while (active() && snapshot.frame===frame && performance.now()<until)
      await frameWait(10);
    const current=snapshot.nodes.find(n=>n.id===node.id);
    const hit=clickTargets.get(current);
    // Arming a confirmation animates its width. Require a fresh hover
    // on the same ID with the original point still inside its bounds.
    if (!active() || snapshot.frame===frame || !hit?.hovered || current.disabled ||
        current.label!==node.label || current.confirmLabel!==node.confirmLabel ||
        Math.abs(hit.x-clientX)>=hit.w/2 || Math.abs(hit.y-clientY)>=hit.h/2)
      return {error:'Trigger not reachable'};
    const pressed=snapshot.frame;
    canvas.focus({preventScroll:true});
    send('mousedown',1);
    send('mouseup',0);
    while (active() && performance.now()<until) {
      await frameWait(10);
      const observed=snapshot.nodes.find(n=>n.id===node.id);
      if (node.role==='confirm_button' && snapshot.frame>pressed)
        return {dispatched:true,frame:snapshot.frame,observed};
      if (observed?.focused && snapshot.frame>pressed && document.activeElement===canvas)
        return {delivered:true,frame:snapshot.frame,observed};
      if (observed?.open) return {delivered:true,retained:true,frame:snapshot.frame,observed};
    }
    return {error:'Click unconfirmed. Inspect again.'};
  }
  // Table rows end implicitly at the next row or table end. Group indexes
  // stay stable when expanding a group changes the number of data rows.
  const tableGroups = new WeakMap();
  const canvases = new Map();
  function canvasSize(node,width,height) {
    node.width=width; node.height=height;
    node.actions=width>0 && height>0 ? ['click_at'] : [];
  }
  const tableRow = role => role==='table_row' || role==='table_group_row';
  env.__ide_widget = (rolePtr,key,labelPtr,scope,disabled,address,min,max,step,items,count,cap) => {
    const [role,kind] = string(rolePtr).split(':');
    if (role==='canvas' && kind==='bounds') {
      const node=canvases.get(key);
      if (node) canvasSize(node,min,max);
      return 0;
    }
    if (tableRow(parent()?.role) && (tableRow(role) || (role==='table' && scope<0))) parents.pop();
    if (scope<0 && (role==='data_grid' || role==='tree_table')) {
      const grid=grids.pop();
      if (grid) closeRow(grid);
    }
    if (scope<0 && role==='node_editor') finishGraph();
    if (scope < 0) {
      const closing=parents.pop();
      finishLayer(closing);
      return 0;
    }
    const label = labelPtr ? string(labelPtr) : '';
    const node = {role:kind==='vector'?role+count:role,label,disabled:!!disabled};
    if (['overlay','confirm','choice'].includes(kind))
      return overlay(node,kind,key,scope,address,min,max,step,items,count);
    if (kind==='trigger') {
      Object.assign(node,{id:role+':'+(key>>>0).toString(16),danger:true,confirmLabel:string(items),actions:['confirm']});
      clickTarget(node,address,count);
      add(node);
      return 0;
    }
    if (role==='table') {
      add({...node,id:'table:'+(key>>>0).toString(16),columns:[]},true);
      return 0;
    }
    if (kind==='graph') return graph(node,key,address,min,max,step,count);
    if (['grid','row','header','branch','cell','custom','inside'].includes(kind))
      return hierarchy(node,kind,key,scope,address,min,max,step,count,cap);
    if (!key) { add(node,scope === 1); return 0; }
    node.id = node.role+':'+(key>>>0).toString(16);
    if (role==='table_group_row' && parent()) {
      const index=tableGroups.get(parent()) ?? 0;
      tableGroups.set(parent(),index+1);
      node.id=parent().id+'/group/'+index;
    }
    const list = role === 'item' || role === 'table_row';
    const data = new DataView(memory()), p = Number(address);
    if (list) node.selected = !!data.getUint8(p);
    if (kind==='offset') node.actions=['scroll_to'];
    else if (['plot','mark','seek','interval'].includes(kind)) {
      node.data=plot??{};
      plot=undefined;
      chartNode(node,kind,address,min,max,step,count);
    } else if (role==='radio') {
      node.selected = data.getInt32(p,true)===min;
      node.actions=['press'];
    } else if (!address || list) node.actions = ['press'];
    else {
      node.actions = ['set_value'];
      if (cap) {
        Object.assign(node,{type:'string',value:string(address),maxBytes:Number(cap)-1});
        if (kind==='string' && items) {
          node.focused=!!min;
          clickTarget(node,items,count);
          if (clickTargets.has(node)) node.actions.push('focus');
          if (role==='input' || role==='search') node.actions.push('submit');
        }
        if (kind==='editor' && items) {
          node.selection=Array.from(new Int32Array(memory(),Number(items),2));
          node.actions.push('select','replace_selection');
        }
      } else if (items) {
        node.items=Array.from({length:count},(_,i)=>string(data.getBigUint64(Number(items)+8*i,true)));
        if (kind==='selection') Object.assign(node,{type:kind,exclusive:!!step,
          value:node.items.flatMap((_,i)=>data.getUint8(p+i)?[i]:[])});
        else Object.assign(node,{type:'enum',value:data.getInt32(p,true)});
      } else if (kind==='range' || kind==='vector') {
        node.type=kind;
        node.value=Array.from(new Float32Array(memory(),p,kind==='range'?2:count));
        if (kind==='range' || min || max) Object.assign(node,{min,max});
        if (step) node.step=step;
      } else if (kind==='time') Object.assign(node,{type:kind,value:Array.from(new Int32Array(memory(),p,2)),minuteStep:step});
      else if (kind==='date' || kind==='dates') {
        const readDate = offset => Array.from(new Int32Array(memory(),p+offset,3),
          (v,i)=>String(v).padStart(i?2:4,'0')).join('-');
        Object.assign(node,{type:kind,value:kind==='date'?readDate(0):[readDate(0),readDate(12)]});
      } else if (kind==='color') Object.assign(node,{type:kind,value:'#'+data.getUint32(p).toString(16).padStart(8,'0')});
      else if (role==='money_input') {
        Object.assign(node,{type:'double',value:data.getFloat64(p,true),focused:!!count,
          decimals:step<0?0:Math.min(step || 2,61)});
        if (node.focused) node.actions=[];
      } else if (kind === 'double') Object.assign(node,{type:'double',value:data.getFloat64(p,true),min,max,step});
      else if (kind === 'float') Object.assign(node,{type:'float',value:data.getFloat32(p,true),min,max,step});
      else if (kind === 'int') Object.assign(node,{type:'int',value:data.getInt32(p,true),min,max,step});
      else Object.assign(node,{type:'bool',value:!!data.getUint8(p)});
    }
    if (role==='histogram_slider') { node.data=plot; plot=undefined; }
    add(node,list || role==='table_group_row' || kind==='offset');
    if (!command || command.frame || command.done || node.id !== command.id ||
        !command.active() || !allowed(node,command.action,command.value)) return 0;
    let value = command.value;
    if (command.action==='replace_selection' &&
        (node.value!==command.before.value || !equal(node.selection,command.before.selection))) return 0;
    command.done = true;
    if (command.action==='submit') return 2;
    if (command.action==='scroll_to') { data.setFloat32(p,value,true); return 1; }
    if (command.action==='activate') return value+1;
    if (role==='radio') data.setInt32(p,min,true);
    if (command.action === 'press') return 1;
    if (command.action==='select') {
      new Int32Array(memory(),Number(items),2).set(value);
      return 2;
    }
    if (node.selection) {
      const end = encoder.encode(value).length + (command.action==='replace_selection'?Math.min(...node.selection):0);
      if (command.action==='replace_selection') value=replacement(node,value);
      new Int32Array(memory(),Number(items),2).fill(end);
    }
    if (node.type==='selection') {
      const selected=new Set(value);
      node.items.forEach((_,i)=>data.setUint8(p+i,Number(selected.has(i))));
    } else if (node.type==='interval') new Float64Array(memory(),p,2).set(value);
    else if (node.type==='time') new Int32Array(memory(),p,2).set(value);
    else if (node.type==='date' || node.type==='dates') {
      const parts=[value].flat().flatMap(d=>d.split('-').map(Number));
      new Int32Array(memory(),p,parts.length).set(parts);
    } else if (node.type==='color') data.setUint32(p,parseInt(value.slice(1),16));
    else if (node.type==='vector' || node.type==='range') new Float32Array(memory(),p,value.length).set(value);
    else if (node.value === value) return 0;
    else if (node.type === 'string') new Uint8Array(memory(),p,Number(cap)).set(encoder.encode(value+'\0'));
    else if (node.type === 'double') data.setFloat64(p,value,true);
    else if (node.type === 'float') data.setFloat32(p,value,true);
    else if (node.type === 'bool') data.setUint8(p,Number(value));
    else data.setInt32(p,value,true);
    return 1;
  };
  window.wakeUI = wake;
  window.inspectUI = () => snapshot && {frame:snapshot.frame,nodes:snapshot.nodes};
  window.interactUI = async ({id,action,value}, active) => {
    if (Array.isArray(value)) value=value.slice();
    const matches = () => snapshot.nodes.filter(n=>n.id===id);
    const found = matches(), node = found[0];
    if (!node) return {error:'Component missing. Inspect again.'};
    if (found.length!==1) return {error:'Component ID is ambiguous'};
    if (node.disabled) return {error:'Component disabled'};
    if (node.role==='money_input' && node.focused) return {error:'Money draft active. Move focus first, then reread.'};
    if (!node.actions.includes(action)) return {error:'Unsupported action',actions:node.actions};
    if (!allowed(node,action,value)) return {error:'Invalid value for '+action,node};
    if (graphEvents.includes(action)) {
      const error=graphError(node,action,value,snapshot.nodes);
      if (error) return {error};
    }
    if (node.sequence && plan(node,action,value).unchanged) return {unchanged:true,node};
    if (node.role==='parameter') {
      const result=await window.setParameter({...node,value},active);
      if (result.error) return result;
      if (result.unchanged) return {unchanged:true,node};
      return {frame:result.frame, delivered:true, retained:true, observed:result.parameter};
    }
    if (command) return {error:'Another interaction is pending'};
    if (clickTargets.has(node) && ['focus','open','confirm'].includes(action)) return clickTrigger(node,active);
    const stored=action==='set_value'?storedValue(node,value):value;
    if ((action==='set_selected' && node.selected===value) ||
        (action==='set_value' && (equal(node.value,value) || equal(node.value,stored))))
      return {unchanged:true,node};
    const until=performance.now()+2500;
    command={id,action,value:stored,before:node,active:()=>active() && performance.now()<until};
    try {
      wake();
      while(command.active()) {
        await frameWait(10);
        if (command.error) return {error:command.error,delivered:false};
        if (command.frame && snapshot.frame>command.frame) {
          if (command.ambiguous)
            return {error:"Target became ambiguous during delivery. Inspect the app before retrying.",delivered:true};
          const current=matches();
          const observed=current.length===1 ? current[0] : null;
          if (['open','dismiss','confirm','cancel'].includes(action)) {
            if (action==='open' && !observed?.open) continue;
            return {delivered:true,frame:snapshot.frame,observed,retained:!!observed?.open===(action==='open')};
          }
          if (node.role==='table_column')
            return {delivered:true,frame:snapshot.frame,observed,
              retained:observed?.label===node.label && observed?.value===command.direction};
          if (node.role==='data_grid' && observed?.value===value &&
              (value<observed.first || value>=observed.lastExclusive)) continue;
          if (node.sequence && action!=='press') {
            const field={set_value:'value',set_range:'range',set_locked:'locked',set_muted:'muted',set_collapsed:'collapsed'}[action];
            const retained=field?equal(observed?.[field],action==='set_value'?Math.fround(value):action==='set_range'?value.map(Math.fround):value):
              JSON.stringify(observed?.records)===JSON.stringify(command.records) &&
              (action!=='set_selected' || Array.isArray(value) || observed?.selected===value);
            return {delivered:true,frame:snapshot.frame,observed,retained,index:command.index};
          }
          if (graphEvents.includes(action)) {
            const children=snapshot.nodes.filter(n=>n.editor===id);
            const retained=!!observed && (action==='connect'?children.some(n=>n.from===value[0] && n.to===value[1]):
              !children.some(n=>n[action==='disconnect'?'linkId':'nodeId']===value));
            return {delivered:true,frame:snapshot.frame,observed,retained};
          }
          const expected=action==='replace_selection'?replacement(node,value):
            node.type==='float'?Math.fround(value):['range','vector'].includes(node.type)?value.map(Math.fround):
            node.type==='color'?value.toLowerCase():value;
          return {delivered:true,frame:snapshot.frame,observed,
            ...(action==='press' && {pressedFrame:command.frame}),
            ...(!['press','submit','scroll_to','activate','click_at'].includes(action) && {retained:equal(action==='select'?observed?.selection:action==='set_selected'?observed?.selected:observed?.value,expected)})};
        }
      }
      return {error:'Unconfirmed interaction. Inspect again.',delivered:command.done===true};
    } finally { command=undefined; }
  };

  env.__ide_inspector = (id,key) => {
    if (id) {
      const group={role:"inspector",label:string(id),id:"inspector:"+(key>>>0).toString(16)};
      groups.push(group);
      add(group,true);
    } else { groups.pop(); parents.pop(); }
  };
  env.__ide_property = (kind,label,address,disabled,min,max,step,suffix,items,count,field,key) => {
    if (!groups.length || !label) return 0;
    const type = ['float','int','bool','color','enum'][kind];
    const group=groups.at(-1);
    const row = {inspector:group.label, label:string(label), type, disabled:!!disabled};
    row.field = field ? string(field) : row.label;
    row.keySource = field ? "struct" : "label";
    if (type === 'float' || type === 'int') {
      if (min || max) Object.assign(row,{min,max});
      if (step) row.step = step;
      if (suffix) row.suffix = string(suffix);
    }
    const data = new DataView(memory());
    if (type === 'enum') row.items = Array.from({length:count}, (_,i) =>
      string(data.getBigUint64(Number(items)+8*i,true)));
    const p = Number(address);
    const read = () => type === 'color' ? '#' + data.getUint32(p).toString(16).padStart(8,'0')
      : type === 'bool' ? !!data.getUint8(p) : type === 'float' ? data.getFloat32(p,true)
      : data.getInt32(p,true);
    row.value = read();
    // CUI's field key includes pushed IDs and inspector groups. The field
    // comes from the struct member even when its display label changes.
    row.id='parameter:'+JSON.stringify([group.id,key>>>0,row.field]);
    add({...row,role:'parameter',actions:['set_value']});
    if (!pending || pending.error || pending.applied || !same(row,pending.row) || row.disabled ||
        type !== pending.row.type || !valid(row,pending.value) || !pending.active()) return 0;
    const {value} = pending;
    const before = row.value;
    if (type === 'color') data.setUint32(p,parseInt(value.slice(1),16));
    else if (type === 'bool') data.setUint8(p,Number(value));
    else if (type === 'float') data.setFloat32(p,value,true);
    else data.setInt32(p,value,true);
    row.value = read();
    pending.applied = {before, value:row.value};
    return before !== row.value;
  };
  env.__ide_parameters_done = frame => {
    canvases.clear();
    restrictLayers();
    const ids = new Set();
    const duplicate = new Set();
    for (const node of nodes) {
      if (ids.has(node.id)) duplicate.add(node.id);
      ids.add(node.id);
    }
    for (const [i,node] of nodes.entries()) {
      if (duplicate.has(node.id)) node.disabled=true;
      if (node.disabled) node.actions=[];
    }
    if (command && !command.done && !command.error) {
      if (command.before.role==='board' && graphEvents.includes(command.action))
        command.error=checkBoard();
      if (command.before.role==='table_column')
        command.error="Table header changed or disappeared before delivery. Inspect again.";
    }
    snapshot = {frame,nodes};
    plot=undefined;
    grids.length=0;
    parents=[];
    nodes=[];
    if (command?.done && !command.frame) {
      command.frame=frame;
      command.ambiguous=duplicate.has(command.id);
    }
    groups.length = 0;
    if (pending && !pending.frame) {
      if (!pending.applied) pending.error="Parameter changed or disappeared before delivery. Inspect again.";
      else if (duplicate.has(pending.row.id)) pending.error="Parameter became ambiguous during delivery. Inspect again.";
      pending.frame=frame;
    }
  };
  const parameters = () => snapshot.nodes.filter(n=>n.role==='parameter');
  window.inspectParameters = () => snapshot && {frame:snapshot.frame,parameters:parameters()};
  window.setParameter = async (args, active) => {
    const found = parameters().filter(row => same(row,args));
    if (!found.length) return {error:"Parameter missing. Inspect again."};
    if (found.length !== 1) return {error:"Parameter is ambiguous. Use a unique scoped id."};
    const row = found[0];
    if (row.disabled)
      return {error:"Parameter disabled"};
    if (!valid(row,args.value)) return {error:"Invalid parameter type or range",parameter:row};
    if (pending) return {error:"Parameter edit in progress"};
    const stored=row.type==='color'?args.value.toLowerCase():storedValue(row,args.value);
    if (stored===row.value)
      return {unchanged:true,frame:snapshot.frame,before:row.value,parameter:row};
    const until = performance.now()+2500;
    pending = {row,value:args.value,active:() => performance.now()<until && active()};
    try {
      // A paused app may be blocked in SDL_WaitEvent. The wake carries no data.
      wake();
      while (pending.active()) {
        await frameWait(10);
        if (pending.error) return {error:pending.error,delivered:!!pending.applied};
        // Allow the app to consume the change and render its own state again.
        if (pending.frame && (snapshot.frame > pending.frame ||
            pending.applied.before === pending.applied.value)) {
          const current=parameters().filter(item=>same(item,row));
          if (current.length !== 1 || current[0].value !== pending.applied.value)
            return {error:"Parameter did not retain the edit",delivered:true,retained:false,observed:current};
          return {frame:snapshot.frame,before:pending.applied.before,parameter:current[0]};
        }
      }
      return {error:"Parameter edit unconfirmed. Inspect again.",delivered:!!pending.applied};
    } finally { pending = undefined; }
  };
}
