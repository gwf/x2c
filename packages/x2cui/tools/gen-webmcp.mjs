// CUI's grid rows and cells have implicit ends. Keep the borrowed model
// pointers in the guest, only between matching begin/end calls.
const hierarchy = {
  board_begin: ['board','graph',`
    if (r) {
      float low=a3 && a3->min_zoom>0?a3->min_zoom:0.1f;
      float high=a3 && a3->max_zoom>=low?a3->max_zoom:(low>4?low:4);
      ide_view(u,"board:graph",a1?a1:"board",a2,low,high,a3 && a3->read_only,a3 && a3->no_connect);
    }`],
  board_item_begin: ['board_item','graph',`
    if (r) {
      float xy[]={a2->x,a2->y};
      if (ide_action(u,"board_item:graph","item",0,0,xy,a1,cui_board_selected(u,a1),
                     a3 && a3->locked,0,0,0)) { a2->x=xy[0]; a2->y=xy[1]; }
    }`],
  board_link: ['board_link','link',`
    const char *label=a4?(a4->label_edit?a4->label_edit:a4->label):0;
    ide_action(u,"board_link:graph","link",label,0,0,a1,a2,a3,0,r,0);`],
  // Board events are polled before the app draws its items. A negative
  // result requests a redraw to validate them without delivering an edit.
  board_link_created: ['board','event',`
    int pair[2];
    if (!r && a1 && a2 && ide_action(u,"board_connect:graph","wire",0,0,pair,0,0,0,0,0,0)>0) {
      *a1=pair[0]; *a2=pair[1]; r=1;
    }`],
  board_link_removed: ['board','event',`
    if (!r && a1 && ide_action(u,"board_disconnect:graph","unlink",0,0,a1,0,0,0,0,0,0)>0) r=1;`],
  table_group_row: ['table_group_row','bool',`
    if (ide_action(u,"table_group_row:bool","group",0,!a1 || (a2 && a2->disabled),
                   a1,0,0,0,0,0,0)) r=1;`],
  node_editor_begin: ['node_editor','graph',`
    if (r) {
      float low=a3 && a3->min_zoom>0?a3->min_zoom:0.25f;
      float high=a3 && a3->max_zoom>low?a3->max_zoom:(low>2?low:2);
      ide_view(u,"node_editor:graph",a1?a1:"node-editor",a2,low,high,0,0);
    }`],
  node_begin: ['node','graph',`
    if (a2 && a3) {
      float xy[]={*a2,*a3};
      if (ide_action(u,"node:graph","node",a4,0,xy,a1,r,0,0,0,0)) { *a2=xy[0]; *a3=xy[1]; }
    } else ide_node(u,"node",a4,1);`],
  node_input: ['node_input','pin','ide_action(u,"node_input:graph","in",a2,0,0,a1,a3?a3->type:0,0,0,0,0);'],
  node_output: ['node_output','pin','ide_action(u,"node_output:graph","out",a2,0,0,a1,a3?a3->type:0,0,0,0,0);'],
  node_link: ['node_link','link','ide_action(u,"node_link:graph","link",0,0,0,a1,a2,a3,0,r,0);'],
  node_link_created: ['node_editor','event',`
    int pair[2];
    if (!r && a1 && a2 && ide_action(u,"connect:graph","wire",0,0,pair,0,0,0,0,0,0)) {
      *a1=pair[0]; *a2=pair[1]; r=1;
    }`],
  node_link_removed: ['node_editor','event','if (!r && a1 && ide_action(u,"disconnect:graph","unlink",0,0,a1,0,0,0,0,0,0)) r=1;'],
  node_deleted: ['node_editor','event','if (!r && a1 && ide_action(u,"delete_node:graph","delete",0,0,a1,0,0,0,0,0,0)) r=1;'],
  canvas: ['canvas','surface',`
    struct ide_canvas *c=cui_frame_alloc(u,sizeof *c);
    if (c) {
      *c=(struct ide_canvas){cui_last_id(u),ide_canvases};
      ide_canvases=c;
    }
    float point[2];
    if (ide_action(u,"canvas:graph",a1?a1:"canvas",a1,0,point,r.rect.w,r.rect.h,0,0,0,0)) {
      r.hovered=r.clicked=1; r.mouse.x=point[0]; r.mouse.y=point[1];
    }`],
  canvas_controls: ['canvas_controls','graph',`
    if (a2) {
      const float *steps=a3 && a3->step_count>0?a3->steps:0;
      float zoom=a2->zoom;
      if (ide_view(u,"canvas_controls:graph",a1,a2,steps?steps[0]:0.25f,steps?steps[a3->step_count-1]:4,0,0)
          && zoom!=a2->zoom) r|=CUI_CANVAS_ZOOMED;
    }`],

  tree_begin: ['tree','branch',`
    int action=__ide_widget("tree:branch",tree_key,a1,0,cui_is_disabled(u),a3 && a3->leaf ? 0 : a2,
      r,a3 && a3->selected,0,0,0,0);
    ide_tree_click=action==2;
    if (action) cui_request_redraw(u);`],
  tree_clicked: ['tree','click','if (ide_tree_click) r=1;'],
  tree_cell: ['tree_cell','branch',`
    if (ide_action(u,"tree_cell:branch",a1,a1,0,a3?a4:0,0,0,a2,0,0,0)) r=1;`],
  data_grid_begin: ['data_grid','grid',`
    if (r) ide_grid_begin(u,"data_grid:grid",a1,a2,a3,a4,*a5,*a6,
      a7?a7->selected:0,0,a7?a7->sort:0,a7?a7->cursor:0);`],
  tree_table_begin: ['tree_table','grid',`
    ide_grid_begin(u,"tree_table:grid",a1,a2,a3,a5,0,0,0,a4,a6?a6->sort:0,0);`],
  data_grid_end: ['data_grid','end','ide_grid_end(u,"data_grid");'],
  tree_table_end: ['tree_table','end',`
    struct ide_grid *g=ide_grid_end(u,"tree_table");
    if (g) {
      if (g->activated>=0) r.activated=g->activated;
      if (g->opened>=0) r.expanded=g->opened;
      if (g->closed>=0) r.collapsed=g->closed;
      if (g->selection>=0) r.selection_changed=1;
      if (g->sorted) r.sort_changed=1;
    }`],
  data_grid_row: ['grid_row','row',`
    struct ide_grid *g=ide_current_grid();
    if (g && a1>=0 && a1<g->count &&
        ide_action(u,"grid_row:row","row",0,0,g->selected?g->selected+a1:0,a1,0,0,0,0,0)==2) r=1;`],
  tree_table_row: ['tree_row','row',`
    struct ide_grid *g=ide_current_grid();
    if (g) g->row=r;`],
  tree_table_name: ['tree_row','branch',`
    struct ide_grid *g=ide_current_grid();
    if (g && g->nodes && g->row>=0 && g->row<g->count) {
      cui_tree_node *n=g->nodes+g->row;
      int action=ide_action(u,"tree_row:branch","node",a1,0,0,g->row,n->parent,n->flags,0,n->first_child,0);
      if (action==1) {
        n->flags^=CUI_TREE_OPEN;
        if (n->flags&CUI_TREE_OPEN) g->opened=g->row;
        else g->closed=g->row;
      }
      if (action==2) g->activated=g->row;
      if (action==3) { g->selection=g->row; g->select=!(n->flags&CUI_TREE_SELECTED); }
    }`],
  data_grid_cell: ['grid_cell','cell','ide_node(u,"grid_cell:custom",0,0);'],
  data_grid_cell_text: ['data_grid_cell_text','cell','ide_node(u,"data_grid_cell_text:cell",a1,0);'],
  data_grid_cell_edit: ['grid_edit','editor',`
    if (a1 && a2 && ide_action(u,"grid_edit:cell","edit",0,0,a1,0,0,0,0,0,a2)) r=1;`],
  data_grid_edit: ['grid_edit','editor',`
    if (a1 && a2 && ide_action(u,"grid_edit:inside","edit",0,0,a1,0,0,0,0,0,a2)) r=1;`]
};

// Use C member access for CUI records. Copy chart data during the call;
// no host object retains an address into the app. Bound work per frame.
function plot(role,shape,ret) {
  const rows=(count,body,limit=64)=>`for (int i=0;i<${count} && i<${limit};i++) { ${body} }`;
  const series=(name,values,count)=>`__ide_datum("series",${name},0,${values},${count},0,0,0,0,0);`;
  const labels=(axis,items,n)=>`if (${items}) ${rows(n,`__ide_datum("${axis}",${items}[i],0,0,${n},0,0,0,0,0);`)}`;
  const item=(name,value)=>`__ide_datum("item",${name},0,0,0,${value},0,0,0,0);`;
  const finish=(n,mode='plot',addr='0',metadata='0,0,0',id='a1')=>
    `ide_action(u,"${role}:${mode}",${id},${id},0,${addr},${metadata},0,${n},0)`;
  const inspect=(body,n,metadata)=>['plot',body+'\n'+finish(n,'plot','0',metadata)+';'];
  const marks=(body,n,metadata,after='')=>['mark',`${body}
    int hit=${finish(n,'mark','0',metadata)};
    if (hit) { r=hit-1; ${after} }`];
  if (shape==='const cui_viz_item *,int' && ret==='int') {
    const tree=role==='treemap';
    return marks(rows('a3',item('a2[i].label','a2[i].value')),'a3',
      tree?'a4 && a4->selected ? *a4->selected : -1,0,0':undefined,
      tree?'if (a4 && a4->selected) *a4->selected=(*a4->selected==r?-1:r);':'');
  }
  switch (role) {
    case 'line_chart': case 'bar_chart': case 'radar_chart': {
      const axis=role==='radar_chart'?labels('axis','a4','a5'):
        `if (a4 && a3>0) { int n=a4->label_count?a4->label_count:a2[0].count; ${labels('axis','a4->labels','n')} }`;
      return inspect(axis+rows('a3',series('a2[i].name','a2[i].values','a2[i].count'),16),'a3');
    }
    case 'donut_chart':
      return inspect(rows('a4',item('a3?a3[i]:0','a2[i]')),'a4');
    case 'heatmap':
      return marks(`if (a5) { ${labels('row','a5->row_labels','a3')} ${labels('column','a5->col_labels','a4')} }
        ${series('0','a2','a3*a4')}`,'a3*a4','a3,a4,0');
    case 'calendar_heatmap':
      return marks(series('0','a3','a4'),'a4','a2.year,a2.month,a2.day');
    case 'sankey':
      return marks(labels('node','a2','a3')+
        rows('a5','__ide_datum("link",0,0,0,0,a4[i].from,a4[i].to,a4[i].value,0,0);'),
        'a3+a5','a3,a5,0');
    case 'scatter_chart':
      return inspect(rows('a3',`
        const cui_scatter_series *s=a2+i;
        __ide_datum("scatter",s->name,0,0,s->count,0,0,0,0,0);
        for (int j=0;j<s->count && j<64;j++)
          __ide_datum("point",0,0,0,0,s->points[j].x,s->points[j].y,s->sizes?s->sizes[j]:0,0,0);`,16),'a3');
    case 'candlestick':
      return inspect(rows('a3',`const cui_candle *c=a2+i;
        __ide_datum("candle",a4 && a4->labels?a4->labels[i]:0,0,0,0,c->open,c->high,c->low,c->close,c->volume);`),'a3');
    case 'timeline_item':
      return inspect('__ide_datum("entry",a2?a2->time:0,a2?a2->description:0,0,0,0,0,0,0,0);','1');
    case 'ticker':
      return inspect(rows('a3','__ide_datum("ticker",a2[i].label,a2[i].value,0,0,a2[i].delta,0,0,0,0);'),'a3');
    case 'pattern_meter':
      return inspect(rows('a3',item('a2[i].name','a2[i].value')),'a3');
    case 'uptime':
      return inspect(rows('a3',series('a2[i].name','a2[i].days','a2[i].day_count'),16),'a3');
    case 'dot_chart':
      return inspect(rows('a3',series('a2[i].name','a2[i].values','a4'),16),'a3',
        'a5?a5->x_min:0,a5?a5->x_max:0,a4');
    case 'time_histogram':
      return ['interval',`${rows('a6',series('a5[i].name','a5[i].counts','a4'),16)}
        double interval[2]={a7?*a7:0,a8?*a8:0};
        if (${finish('a6','interval','a7 && a8 ? interval : 0','a2,a3,a4')}) {
          *a7=interval[0]; *a8=interval[1]; r.selection_changed=1;
        }`];
    case 'waveform':
      return ['seek',`${series('0','a2','a3')} if (${finish('a3','seek','a4')}) r=1;`];
    case 'level_meter':
      return inspect(series('0','a2','a3'),'a3');
    case 'sparkline':
      return ['plot',series('0','a1','a2')+finish('a2','plot','0','0,0,0','"sparkline"')+';'];
    case 'radial_gauge':
      return inspect(item('a5?a5->label:0','a2'),'1','a3,a4,0');
    case 'counter': case 'countdown': case 'progress_ring': case 'gauge':
      return inspect(item('a1','a2'),'1');
    case 'meter': case 'context_meter':
      return inspect(item('a1','a2'),'1','0,a3,0');
    case 'progress': case 'status_bar_progress':
      return ['plot',item('0','a1')+finish('1','plot','0','0,1,0','"progress"')+';'];
  }
}

// CUI publishes count and selection through the call, then the x2c
// binding sets the collection length from that count.
function sequence(role) {
  if (role==='timeline_editor') return 'ide_timeline(u,a1,a2,a3,a4,a5,&r);';
  const curve=role==='curve_editor', event=role==='event_track';
  if (!curve && !event && role!=='gradient_editor') return;
  const o=event?'a7':'a5';
  const bounds=curve?'a5?a5->x_min:0,a5?a5->x_max:0,a5?a5->y_min:0,a5?a5->y_max:0':
    event?'a5,a6,a7?a7->step:0,0':'0,1,0,0';
  return `
    int *selected=${o}?${o}->selected:0;
    double m[16]={*a3,a4,r.selected,0,${bounds},selected!=0,0,
      ${event?'a7 && a7->no_add,a7 && a7->no_remove':'0,0'}};
    ${curve?`if (!m[4] && !m[5]) m[5]=1;
    if (!m[6] && !m[7]) m[7]=1;
    int op=ide_keys(u,"curve_editor",a1,m,a2,0);`:`
    ide_record data[IDE_LIMIT];
    for (int i=0;i<*a3 && i<IDE_LIMIT;i++) {
      ${event?'data[i][0]=a2[i];':`cui_color c=a2[i].color;
      data[i][0]=a2[i].pos;
      data[i][1]=c.r; data[i][2]=c.g; data[i][3]=c.b; data[i][4]=c.a;`}
    }
    int op=ide_seq(u,"${role}",a1,m,data,0);
    if (op && op!=IDE_SELECT) for (int i=0;i<m[0];i++) {
      ${event?'a2[i]=data[i][0];':`double *v=data[i];
      a2[i]=(cui_gradient_stop){v[0],{(uint8_t)v[1],(uint8_t)v[2],(uint8_t)v[3],(uint8_t)v[4]}};`}
    }`}
    if (op) {
      *a3=(int)m[0];
      if (op!=IDE_SELECT) r.changed=1;
      if (op==IDE_INSERT) r.added=(int)m[3];
      if (op==IDE_REMOVE) r.removed=(int)m[3];
      if (selected) *selected=r.selected=(int)m[2];
    }`;
}

// Second pass over x2cui's generated ABI. Consume the compiler's normalized
// declarations, not C macros or the spelling of calls in example programs.
// CUI pushes an ID scope during begin. Capture the trigger key before
// that call so the closed and open states share one WebMCP identity.
const overlays = {
  menu: ['0x3E40u','0'],
  context_menu: ['0xC7Cu','0'],
  board_menu: ['0xB3E9Au','0'],
  tree_table_menu: ['0x3E7Eu','0'],
  user_menu: ['0x05E4u ^ 0x3E40u','0'],
  menu_bar_menu: ['0x3E40B4u','a2 && a2->disabled'],
  popover: ['0','0'],
  dialog: ['0','0'],
  sheet: ['0','0']
};
function overlay(role) {
  const modal=role==='dialog' || role==='sheet';
  // Target-dependent menus only have a valid item after CUI opens them.
  const targeted=role==='board_menu' || role==='tree_table_menu';
  const [salt,disabled]=overlays[role];
  const opts=role==='dialog'?'a3 && a3->persistent, a3 && a3->no_close_button':'0,0';
  const description=modal?'a3?a3->description:0':'0';
  return `
    if (${modal || targeted || role==='popover'?'r':'1'}) {
      cui_rect rect=cui_last_rect(u);
      int op=__ide_widget("${role}:overlay",trigger,a1,r,trigger_disabled || (${disabled}),
        &rect,${modal?'a2 && *a2':'r && !cui_is_disabled(u)'},${opts},${description},${role==='menu_bar_menu'?'cui_last_hovered(u)':'0'},0);
      if (op) {
        ${modal?'if (a2) *a2=0;':`cui__popup_set(u,trigger ^ (${salt}),op==1);`}
        cui_request_redraw(u);
      }
    }`;
}

export function generateWebMCP(bindings, cui, generator) {
  const adapters = [];
  // Reuse the binding generator's block contracts. A bool result alone
  // cannot distinguish a click on a card from an open dialog.
  function blocks(name) {
    const list = generator.match(new RegExp(name+' = %[(]([^)]+)[)]'));
    if (!list) throw Error('Missing x2cui block list '+name);
    return new Set(Array.from(list[1].matchAll(/"(\w+)"/g), m=>m[1]));
  }
  const scopes = blocks('_scopes'), openings = blocks('_openings');
  openings.add('table');
  for (const name of ['card_stack','kanban','kanban_column','kanban_card','swipe_item','reorder'])
    scopes.add(name);
  const fields = new Map();
  for (const [,name,body] of cui.replace(/\/\*[\s\S]*?\*\//g,'').matchAll(
    /typedef struct (cui_\w+_opts)\s*\{([^}]*)\}/g))
    fields.set(name, new Set(Array.from(body.matchAll(/\b(\w+)\s*;/g), m => m[1])));

  function emit(fn, role, mode, result, types, body, before = "") {
    const args = types.map((_,i) => i ? 'a'+i : 'u');
    const params = types.map((t,i) => t+' '+args[i]).join(', ').replace(/\bbool\b/g,'_Bool');
    // Suppress implementation details when one widget draws another.
    adapters.push({fn, role, mode, code:`
${result} __real_${fn}(${params});
${result} __wrap_${fn}(${params}) {
  ${mode==='overlay'?'unsigned trigger=cui_make_id(u,a1); int trigger_disabled=cui_is_disabled(u);':''}
  ${fn==='cui_tree_begin'?'unsigned tree_key=cui_make_id(u,a1);':''}
  ${mode==='property'?'const char *field = ide_field; ide_field = 0;':''}
  ${before}
  ide_depth++;
  ${result === 'void' ? '' : result+' r = '}__real_${fn}(${args.join(',')});
  if (!--ide_depth) { ${body} }
  ${result === 'void' ? '' : 'return r;'}
}`});
  }

  for (const [,ret,fn,name,params] of bindings.matchAll(
    /^(\w+|const char \*) (cui_(\w+))\((cui_ctx \*[^()]*)\);$/gm)) {
    const types = params.split(', ');
    const role = name.replace(/_ex$/, '').replace(/^table_cell_text$/, 'cell_text');
    const bind = (mode,body,before) => emit(fn,role,mode,ret==='bool'?'_Bool':ret,types,body,before);
    if (role==='inspector_begin' || role==='inspector_end') continue;
    const opts = types.at(-1).match(/^const (cui_\w+_opts) \*$/)?.[1];
    const o = 'a'+(types.length-1);
    const has = key => fields.get(opts)?.has(key);
    const label = types[1]==='const char *' ? 'a1' : '0';
    if (Object.hasOwn(hierarchy,role)) {
      const [node,mode,body]=hierarchy[role];
      emit(fn,node,mode,ret==='bool'?'_Bool':ret,types,body);
      continue;
    }
    const scope = role.replace(/_(begin|end)$/, '');
    if (role.endsWith('_begin') && Object.hasOwn(overlays,scope)) {
      emit(fn,scope,'overlay','_Bool',types,overlay(scope));
      continue;
    }
    if (role==='confirm_button') {
      // Let CUI handle both clicks, timeout, cancellation and the return value.
      bind('trigger',`cui_rect rect=cui_last_rect(u);
        __ide_widget("confirm_button:trigger",cui_make_id(u,a1),a1,0,cui_is_disabled(u),
          &rect,0,0,0,a2 && a2->confirm_label?a2->confirm_label:"Click to confirm",cui_last_hovered(u),0);`);
      continue;
    }
    if (role==='confirm_popover') {
      bind('confirm',`if (cui_popover_is_open(u,a1)) {
        const char *labels[]={a2?a2->title:0,a2?a2->description:0,
          a2 && a2->confirm_label?a2->confirm_label:"Confirm",
          a2 && a2->cancel_label?a2->cancel_label:"Cancel"};
        int op=ide_action(u,"confirm_popover:confirm",a1,a1,0,0,a2 && a2->danger,0,0,labels,4,0);
        if (op) { cui_popover_close(u,a1); r=op==1; }
      }`);
      continue;
    }
    if (role==='menu_item') {
      bind('press',`if (ide_action(u,"menu_item:choice",a1,a1,a2 && a2->disabled,0,
          a2 && a2->checked,a2 && a2->danger,0,a2?a2->shortcut:0,0,0)) {
        cui__close_all_popups(u);
        r=1;
      }`);
      continue;
    }
    if (role==='table_begin') {
      // The caller owns both the sort key and the selected row. Mirror a
      // header click by changing only the key before the app resumes.
      emit(fn,'table','scope','_Bool',types,`if (r) {
        cui_table_sort *sort=a4?a4->sort:0;
        __ide_widget("table",table_key,a1,1,cui_is_disabled(u),0,0,0,0,0,0,0);
        for (int i=0;i<a3;i++) {
          _Bool direction=sort && sort->descending;
          if (ide_action(u,"table_column:header","column",a2[i].title,0,
              sort && a2[i].sortable?&direction:0,i,sort && sort->column==i,
              a2[i].descending_first,0,0,0)) {
            sort->column=i;
            sort->descending=direction;
          }
        }
      }`, 'unsigned table_key=cui_make_id(u,a1);');
      continue;
    }
    if (role==='scroll_begin') {
      // Resolve the target before CUI pushes the scroll area's ID scope.
      emit(fn,scope,'scope',ret,types,'',`if (!ide_depth) {
        const char *id = a1 ? a1->id : 0;
        float y=0;
        if (__ide_widget("scroll:offset",id && *id ? cui_make_id(u,id) : 0,id,1,cui_is_disabled(u),
                         &y,0,0,0,0,0,0)) {
          cui_scroll_to(u,id,y);
          cui_request_redraw(u);
        }
      }`);
      continue;
    }
    if (scope !== role) {
      if (!scopes.has(scope) && !openings.has(scope)) continue;
      const end = role.endsWith('_end');
      const guard = !end && openings.has(scope) ? 'if (r) ' : '';
      emit(fn,scope,end?'end':'scope',ret==='bool'?'_Bool':ret,types,
        guard+`ide_node(u,"${scope}",${label},${end?-1:1});`);
      continue;
    }
    const shape = types.slice(2,opts?-1:undefined).join(',');
    const editor=sequence(role);
    if (editor) {
      bind('sequence',editor);
      continue;
    }
    const chart=plot(role,shape,ret);
    if (chart) {
      bind(...chart);
      continue;
    }
    if (role.startsWith('prop_') && !['prop_text','prop_vec'].includes(role)) {
      const type = role.slice(5);
      const index = ['float','int','bool','color','enum'].indexOf(type);
      if (index<0) {
        bind('observe',`ide_node(u,"${role}",a1,0);`);
        continue;
      }
      const choice = type==='enum';
      const expected = choice ? 'const char * const *,int,int *' : (type==='color'?'cui_color':type)+' *';
      if (shape!==expected || opts!=='cui_prop_opts' || ret!=='bool') throw Error('Unexpected property '+fn);
      bind('property',`if (a1 && __ide_property(${index},a1,${choice?'a4':'a2'},cui_is_disabled(u) || (${o} && ${o}->disabled),
        ${o} ? ${o}->min : 0, ${o} ? ${o}->max : 0, ${o} ? ${o}->step : 0,
        ${o} ? ${o}->suffix : 0, ${choice?'a2,a3':'0,0'}, field,cui_make_id(u,field?field:a1))) {
        cui_request_redraw(u);
        r=1;
      }`);
      continue;
    }
    const press = ['button','icon_button','link','nav_item','list_item','status_bar_item'].includes(role);
    let kind, info = '0,0,0,0,0,0', value = 'a2', guard = '', title = label;
    let changed = 'r=1;';
    if (label !== '0' && ret==='bool') {
      // A focused money field owns a private draft until blur. Do not
      // overwrite the backing double while that draft can replace it.
      if (role==='money_input' && shape==='double *') {
        kind='double';
        title='a3 && a3->label ? a3->label : a1';
        info='0,0,a3 ? a3->decimals : 0,0,cui_focused_id(u)==cui_make_id(u,a1),0';
      }
      if (shape==='bool *' && !['banner','inspector_group'].includes(role)) kind='bool';
      if (shape==='const char * const *,int,int *') {
        kind='enum'; value='a4'; info='0,0,0,a2,a3,0'; guard='a2 && a3>0';
        if (has('labels')) info=`0,0,0,${o} && ${o}->labels ? ${o}->labels : a2,a3,0`;
      }
      if (shape==='int *,int' && role==='radio') { kind='radio'; info='a3,0,0,0,0,0'; }
      if (shape==='int *,int' && ['rating','pagination'].includes(role)) {
        kind='int'; info=role==='rating'?'0,a3,1,0,0,0':'0,a3-1,1,0,0,0'; guard='a3>0';
      }
      if (!shape && press) {
        kind='press'; value='0';
        if (role==='icon_button') title=`${o} ? ${o}->tooltip : 0`;
      }
    }
    if (label !== '0' && (ret==='bool' || (ret==='int' && ['gradient_slider','step_slider'].includes(role)))) {
      const numeric = shape.match(/^(float|double|int) \*,\1,\1$/);
      if (numeric) {
        kind=numeric[1];
        info=`a3,a4,${has('step')?o+' ? '+o+'->step : 0':kind==='int'?1:0},0,0,0`;
        if (ret==='int') changed='r |= CUI_WELL_CHANGED;';
      }
    }
    if (ret==='int' && label !== '0' && shape==='char *,size_t' && opts==='cui_input_opts') {
      kind='string';
      guard=`a3 && !(${o} && ${o}->password)`;
      title=`${o} && ${o}->label ? ${o}->label : a1`;
      bind(kind,`if (a2 && ${guard}) {
        cui_rect rect=cui_last_rect(u);
        int edit=ide_action(u,"${role}:string",a1,${title},${o} && (${o}->disabled || ${o}->read_only),
          a2,cui_focused_id(u)==cui_make_id(u,a1),0,0,&rect,cui_last_hovered(u),a3);
        if (edit) r |= edit==2 ? CUI_SUBMITTED : CUI_CHANGED;
      }`);
      continue;
    }
    // Collection bindings own one bool per item. Never treat this as an int index.
    if (ret==='bool' && shape==='const char * const *,int,bool *') {
      kind='selection'; value='a4'; guard='a2 && a3>0';
      info=`0,0,${has('exclusive')?o+' && '+o+'->exclusive':0},a2,a3,0`;
    }
    // Pair arguments need not be adjacent in guest memory. Stage both
    // values and commit them together only after validation.
    if (ret==='bool' && ['range_slider','histogram_slider','time_picker','time_dial'].includes(role)) {
      const time = role.startsWith('time_');
      const i = role==='histogram_slider'?4:2;
      const limits = time ? '0,0,'+(has('minute_step')?o+' && '+o+'->minute_step>0 ? '+o+'->minute_step : 5':'1')
        : 'a'+(i+2)+',a'+(i+3)+',0';
      const type = time?'time':'range';
      bind(type,`if (a${i} && a${i+1}) {
        ${role==='histogram_slider'?'__ide_datum("series",0,0,a2,a3,0,0,0,0,0);':''}
        ${time?'int':'float'} pair[2] = {*a${i},*a${i+1}};
        if (ide_action(u,"${role}:${type}",a1,a1,0,pair,${limits},0,0,0)) {
          *a${i}=pair[0]; *a${i+1}=pair[1]; r=1;
        }
      }`);
      continue;
    }
    if (ret==='bool' && ['date_picker','calendar'].includes(role)) kind='date';
    if (ret==='bool' && ['date_range_picker','range_calendar'].includes(role)) kind='dates';
    if (ret==='bool' && role==='color_picker') kind='color';
    if (role==='prop_vec') {
      kind='vector'; guard='a3>=2 && a3<=4';
      info='a4?a4->min:0,a4?a4->max:0,a4?a4->step:0,0,a3,0';
    }
    if (shape==='char *,size_t' && ['inline_edit','prop_text','chat_composer'].includes(role)) {
      kind='editor'; guard='a3'; info='0,0,0,0,0,a3';
      // Editing a draft must never send, submit, or attach anything.
      if (role==='chat_composer') changed='(void)0;';
      if (role==='inline_edit') changed='r |= CUI_CHANGED;';
    }
    if (role==='code_editor' && shape==='char *,size_t') {
      bind('editor',`if (a2 && a3) {
        int selection[2]={r.anchor,r.cursor};
        int edit=ide_action(u,"code_editor:editor",a1,a1,a4 && a4->read_only,a2,0,0,0,selection,2,a3);
        if (edit==1) r.changed=1;
        if (edit) cui_code_editor_select(u,a1,selection[0],selection[1]);
      }`);
      continue;
    }
    if (kind) {
      if (opts && !fields.has(opts)) throw Error('Missing options for '+fn);
      const flags = ['disabled','read_only','loading'].filter(has).map(k=>o+'->'+k);
      const disabled = flags.length ? o+' && ('+flags.join(' || ')+')' : '0';
      const checks = [guard,value==='0'?'':value].filter(Boolean);
      const hook = role==='button' ? `ide_button(u,a1,${disabled},r);` : '';
      const action = `${checks.map(c=>c+' && ').join('')}ide_action(u,"${role}:${kind}",a1,${title},${disabled},${value},${info})`;
      // CUI computes color_out while drawing. Supply the edited value first.
      if (role==='gradient_slider')
        bind(kind,`if (edited) ${changed}`,`int edited = !ide_depth && ${action};`);
      else bind(kind,`if (${action}) ${changed} ${hook}`);
    } else if (name.endsWith('_ex') || ['heading','label','secondary','muted','code','kbd','icon',
      'cell_text','data_grid_cell_text','nav_section','menu_label','gauge','meter','progress_ring',
      'range_slider','calendar','color_picker','time_dial','range_calendar','stepper','breadcrumb'].includes(role)) {
      // Opaque controls expose presence only. Never copy a buffer or payload.
      const hook = role==='text' ? 'ide_item(u,0,a1);' : '';
      bind('observe',`ide_node(u,"${role}",${label},0); ${hook}`);
    }
  }
  for (const role of ['item','table_row'])
    emit('x2cui__Ui_'+role+'_begin',role,'row','x2cui__RowState',['cui_ctx *','x2cui__RowOptions'],
      `if (ide_action(u,"${role}","${role}",0,0,&a1.selected,0,0,0,0,0,0)) r.clicked=1;`);
  if (!adapters.some(a=>a.mode==='string')) throw Error('Missing x2cui input bindings');
  return adapters;
}
