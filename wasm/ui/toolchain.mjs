import {archive, compileUnits, decode, sysroot, tools} from '../engine.mjs';

// The translator reads x2c sources. Both C compilations use the package
// headers, but only the final application links against SDL and WebGL.
export async function headers(usePackaged = false) {
  const {units, headers, cui, stamp, chrome} = await archive('ui/headers.gz');
  return {
    stamp,
    packaged:usePackaged && packagedHelper,
    extend(includes) {
      includes.sys.cui = cui;
      Object.assign(includes.runtime, headers);
      for (const [name, value] of Object.entries(units))
        if (name.endsWith('.h')) includes.runtime[name] = value;
    },
    mount(fs) {
      function add(dir, entries) {
        fs.mkdirTree(dir);
        for (const [name, data] of Object.entries(entries)) fs.writeFile(dir + '/' + name, data);
      }
      add('/include/cui', cui);
      add('packages/x2cui/src', units);
      // Nature programs name this file relative to their own directory.
      for (const dir of ["examples/cbn", "local"]) add(dir, {"chrome.x":chrome});
      return ['--package-dir', 'packages', '--x-include-dir', 'packages/x2cui/src',
        '-I', '/include', '--x-include-dir', 'packages/x2cui/examples'];
    }
  };
}

// A missing or stale package only costs a helper rebuild. x2c still
// checks the manifest against the actual inputs in its new filesystem.
async function packagedHelper(stamp) {
  try {
    const item = await archive('ui/helper.gz');
    if (item.stamp !== stamp || !item.dir) return null;
    const binary = decode(item.binary);
    return {dir:item.dir, stamp, manifest:decode(item.manifest),
      module:new WebAssembly.Module(binary), bytes:binary.length};
  } catch {
    return null;
  }
}

function instrumentation(adapters) {
  return `
// IDE inspection. Route approved actions through real component results.
static int ide_depth;
// Pinned CUI overlay operations. Named menu triggers use private popup IDs.
extern void cui__popup_set(cui_ctx *,unsigned,_Bool);
extern void cui__close_all_popups(cui_ctx *);
extern void __ide_datum(const char *,const char *,const char *,const float *,int,double,double,double,double,double);
extern int __ide_widget(const char *,unsigned,const char *,int,int,void *,double,double,double,const void *,int,size_t);
static void ide_node(cui_ctx *u,const char *role,const char *label,int scope) {
  __ide_widget(role,0,label,scope,cui_is_disabled(u),0,0,0,0,0,0,0);
}
static int ide_action(cui_ctx *u,const char *role,const char *key,const char *label,int disabled,
    void *value,double low,double high,double step,const void *items,int count,size_t cap) {
  int result = key ? __ide_widget(role,cui_make_id(u,key),label,0,disabled || cui_is_disabled(u),
                    value,low,high,step,items,count,cap) : 0;
  if (result) cui_request_redraw(u);
  return result;
}
static int ide_view(cui_ctx *u,const char *role,const char *id,cui_node_view *view,float low,float high,int read_only,int no_connect) {
  float xyz[]={view->x,view->y,view->zoom>0?view->zoom:1};
  if (!ide_action(u,role,id,id,0,xyz,low,high,read_only,0,no_connect,0)) return 0;
  view->x=xyz[0]; view->y=xyz[1]; view->zoom=xyz[2];
  return 1;
}
// Editors use a bounded, synchronous exchange. The app owns the typed
// arrays. Copy records back only for a validated edit in this frame.
enum { IDE_LIMIT=128, IDE_CHANGE=1, IDE_INSERT, IDE_REMOVE, IDE_SELECT, IDE_PLAY };
typedef double ide_record[8];
extern int __ide_sequence(const char *,unsigned,const char *,int,double *,ide_record *,const char **);
static int ide_seq(cui_ctx *u,const char *role,const char *id,double *meta,ide_record *data,const char **names) {
  int op=__ide_sequence(role,cui_make_id(u,id),id,cui_is_disabled(u),meta,data,names);
  if (op) cui_request_redraw(u);
  return op;
}
// meta[0..3] = count, capacity, selected index, result index.
// meta[4..7] = bounds, meta[8..] = component options.
static int ide_keys(cui_ctx *u,const char *role,const char *id,double *meta,cui_curve_key *keys,_Bool *selection) {
  ide_record data[IDE_LIMIT];
  for (int i=0;i<meta[0] && i<IDE_LIMIT;i++) {
    cui_curve_key *k=keys+i;
    double *v=data[i];
    v[0]=k->x; v[1]=k->y; v[2]=k->mode;
    v[3]=k->in_dx; v[4]=k->in_dy; v[5]=k->out_dx; v[6]=k->out_dy;
    v[7]=selection && selection[i];
  }
  int op=ide_seq(u,role,id,meta,data,0);
  if (op) for (int i=0;i<meta[0];i++) {
    double *v=data[i];
    if (op!=IDE_SELECT) keys[i]=(cui_curve_key){v[0],v[1],v[3],v[4],v[5],v[6],(uint8_t)v[2]};
    if (selection) selection[i]=v[7]!=0;
  }
  return op;
}
static void ide_timeline(cui_ctx *u,const char *id,cui_timeline_track *tracks,int count,
    float *time,const cui_timeline_editor_opts *o,cui_timeline_editor_result *r) {
  double start=o?o->start:0,end=o?o->end:0;
  if (!start && !end) end=10;
  int range=o && o->in && o->out;
  double top[16]={count,0,0,0,start,end,o && o->fps>0?o->fps:30,time?*time:0,
    time!=0,range,range?*o->in:0,range?*o->out:0};
  int op=ide_seq(u,"timeline_editor",id,top,0,0);
  if (op==IDE_PLAY) r->play_toggled=1;
  if (op==IDE_CHANGE) {
    if (top[3]==1 && range) { *o->in=top[10]; *o->out=top[11]; r->changed=1; }
    else if (time) { *time=top[7]; r->time_changed=1; }
  }
  int hidden=-1;
  for (int i=0;i<count && i<IDE_LIMIT;i++) {
    cui_timeline_track *t=tracks+i;
    if (hidden>=0 && t->depth>hidden) continue;
    hidden=-1;
    int group=i+1<count && tracks[i+1].depth>t->depth;
    double flags[16]={i,t->depth,group,0,t->collapsed,t->muted,t->locked,o && o->toggles};
    if (ide_seq(u,"timeline_track",t->name?t->name:"",flags,0,0)) {
      t->collapsed=flags[4]; t->muted=flags[5]; t->locked=flags[6];
      r->changed=1; r->toggled=i;
    }
    if (group && t->collapsed) hidden=t->depth;
    if (t->keys) {
      double m[16]={t->key_count,t->key_capacity,-1,0,start,end,0,0,t->key_selected!=0,t->locked};
      int k=ide_keys(u,"timeline_keys",id,m,t->keys,t->key_selected);
      if (k) {
        t->key_count=(int)m[0];
        int at=(int)m[3];
        if (k==IDE_SELECT) r->selection_changed=1;
        else r->changed=1;
        if (k==IDE_INSERT) { r->added_track=i; r->added_key=at; }
        if (k==IDE_REMOVE) r->removed_keys++;
        if (k==IDE_CHANGE) r->keys_moved=1;
        r->current_track=k==IDE_REMOVE?-1:i;
        r->current_key=k==IDE_REMOVE?-1:at;
        if (o && o->current_track) *o->current_track=r->current_track;
        if (o && o->current_key) *o->current_key=r->current_key;
      }
    }
    if (t->clips && t->clip_count>0) {
      double m[16]={t->clip_count,0,-1,0,start,end,0,0,1,t->locked};
      ide_record data[IDE_LIMIT];
      const char *names[IDE_LIMIT];
      for (int j=0;j<t->clip_count && j<IDE_LIMIT;j++) {
        cui_timeline_clip *c=t->clips+j;
        names[j]=c->name;
        data[j][0]=c->start; data[j][1]=c->end; data[j][2]=c->offset; data[j][3]=c->selected;
      }
      int k=ide_seq(u,"timeline_clips",id,m,data,names);
      if (k) {
        int at=(int)m[3];
        cui_timeline_clip *c=t->clips+at;
        if (k==IDE_SELECT) { c->selected=data[at][3]; r->selection_changed=1; }
        else {
          r->changed=1;
          if (k==IDE_REMOVE) {
            t->clip_count--;
            __builtin_memmove(c,c+1,(t->clip_count-at)*sizeof(*c));
            r->removed_clips++;
          } else {
            c->start=data[at][0]; c->end=data[at][1]; c->offset=data[at][2];
            r->clip_track=i; r->clip=at;
          }
        }
      }
    }
    ide_node(u,"timeline_track",0,-1);
  }
  ide_node(u,"timeline_editor",0,-1);
}
static int ide_tree_click;
struct ide_grid {
  _Bool *selected;
  cui_tree_node *nodes;
  int count, row, activated, opened, closed, selection, select, sorted;
};
static struct ide_grid ide_grids[16];
static unsigned ide_grid_depth;
static struct ide_grid *ide_current_grid(void) {
  return ide_grid_depth && ide_grid_depth<=16 ? &ide_grids[ide_grid_depth-1] : 0;
}
static void ide_grid_begin(cui_ctx *u,const char *role,const char *id,
    const cui_grid_column *cols,int columns,int rows,int first,int last,
    _Bool *selected,cui_tree_node *nodes,cui_table_sort *sort,int *cursor) {
  ide_grid_depth++;
  struct ide_grid *g=ide_current_grid();
  if (!g) return;
  *g=(struct ide_grid){selected,nodes,rows,-1,-1,-1,-1,-1,0,0};
  ide_action(u,role,id,id,0,rows>0?cursor:0,first,last,rows,0,columns,0);
  for (int i=0;i<columns;i++) {
    _Bool direction=sort && sort->descending;
    if (ide_action(u,"grid_column:header","column",cols[i].title,0,
        sort && cols[i].sortable?&direction:0,i,sort && sort->column==i,0,0,0,0)) {
      sort->column=i;
      sort->descending=direction;
      g->sorted=1;
    }
  }
}
static struct ide_grid *ide_grid_end(cui_ctx *u,const char *role) {
  struct ide_grid *g=ide_current_grid();
  if (ide_grid_depth) ide_grid_depth--;
  if (g) {
    // The real tree_table_end copies its selection back into node flags.
    if (g->selection>=0) {
      cui_tree_node *node=g->nodes+g->selection;
      if (g->select) node->flags|=CUI_TREE_SELECTED;
      else node->flags&=~CUI_TREE_SELECTED;
    }
    g->selected=0;
    g->nodes=0;
    ide_node(u,role,0,-1);
  }
  return g;
}
struct ide_item { int kind; cui_rect rect; char label[256]; };
struct {
  unsigned frame, count, pressed_frame;
  char pressed_label[256];
  struct ide_item items[64];
} ide_snapshot;
// Input uses the previous layout. Publish the new layout after end_frame.
struct ide_canvas { cui_id id; struct ide_canvas *next; };
static struct ide_canvas *ide_canvases;
void __real_cui_begin_frame(cui_ctx *, float);
void __wrap_cui_begin_frame(cui_ctx *u, float dt) {
  __real_cui_begin_frame(u, dt);
  ide_tree_click=0;
  ide_grid_depth=0;
  ide_canvases=0;
  ide_snapshot.frame++;
  ide_snapshot.count = 0;
}
static void ide_item(cui_ctx *u, int kind, const char *text) {
  if (!text || ide_snapshot.count == 64 || __builtin_strlen(text) >= 256) return;
  struct ide_item *item = &ide_snapshot.items[ide_snapshot.count++];
  item->kind = kind;
  item->rect = cui_last_rect(u);
  __builtin_strcpy(item->label, text);
}
static void ide_button(cui_ctx *u, const char *label, int disabled, int pressed) {
  ide_item(u, disabled ? 2 : 1, label);
  if (pressed && label && __builtin_strlen(label) < sizeof ide_snapshot.pressed_label) {
    ide_snapshot.pressed_frame = ide_snapshot.frame;
    __builtin_strcpy(ide_snapshot.pressed_label, label);
    // The display may precede the button in layout order.
    cui_request_redraw(u);
  }
}
// Observe property rows only during their inspector's lifetime. Pointers
// to editable values are valid only for the synchronous host call.
// Wake SDL_WaitEvent without synthesizing keyboard or pointer input.
// SDL_UserEvent starts with its 32-bit event type. Reserve aligned
// storage for the full wasm64 SDL_Event union.
extern int SDL_PushEvent(void *);
__attribute__((no_sanitize("coverage")))
void ide_wake(void) {
  unsigned event[32] __attribute__((aligned(8))) = {0x8000};
  SDL_PushEvent(event);
}
static const char *ide_field;
void x2cui_parameter_field(const char *name) { ide_field = name; }
extern void __ide_inspector(const char *,unsigned);
extern void __ide_parameters_done(unsigned);
extern int __ide_property(int, const char *, void *, int, float, float, float,
                          const char *, const char *const *, int, const char *,unsigned);
_Bool __real_cui_inspector_begin_ex(cui_ctx *, const char *, const cui_inspector_opts *);
_Bool __wrap_cui_inspector_begin_ex(cui_ctx *u, const char *id, const cui_inspector_opts *opts) {
  unsigned key=cui_make_id(u,id);
  if (!__real_cui_inspector_begin_ex(u,id,opts)) return 0;
  __ide_inspector(id,key);
  return 1;
}
void __real_cui_inspector_end(cui_ctx *);
void __wrap_cui_inspector_end(cui_ctx *u) {
  __real_cui_inspector_end(u);
  __ide_inspector(0,0);
}
void __real_cui_end_frame(cui_ctx *);
void __wrap_cui_end_frame(cui_ctx *u) {
  __real_cui_end_frame(u);
  for (struct ide_canvas *c=ide_canvases; c; c=c->next) {
    cui_rect r=cui_get_rect(u,c->id);
    __ide_widget("canvas:bounds",c->id,0,0,0,0,r.w,r.h,0,0,0,0);
  }
  __ide_parameters_done(ide_snapshot.frame);
}
${adapters.map(a=>a.code).join('\n')}
`;
}

// Clang emits calls even in empty loops with coverage pruning disabled.
// Count in Wasm so tight loops only cross into JS occasionally.
const checkpoint = `
extern int __ide_poll(void);
extern void __ide_yield(void);
__attribute__((no_sanitize("coverage")))
void __sanitizer_cov_trace_pc(void) {
  static unsigned ticks;
  if (!(++ticks & 16383) && __ide_poll()) __ide_yield();
}
`;

export async function prepareUI() {
  const {includes, runLLVM} = await sysroot((await headers()).extend);
  const sdk = await archive('ui/libraries.gz');
  const {archives, libraries, imports, exports, offset, adapters} = sdk;
  for (const [name, data] of Object.entries(archives)) archives[name] = decode(data);
  const asm = decode(sdk.asm);
  const library = {};
  return (files, sources, reactor, progress, interruptible, inspect = false, checks) => {
    const [source] = sources;
    const {llvm, executable} = tools(runLLVM);
    // x2cui's web archives use Emscripten longjmp. The project helper
    // and ordinary console programs use Wasm exceptions.
    progress('Compiling C');
    const coverage = interruptible ? [
      '-fsanitize-coverage-type=3', '-fsanitize-coverage-trace-pc', '-fsanitize-coverage-no-prune'
    ] : [];
    if (inspect) coverage.push('-DX2C_IDE_PARAMETERS');
    // Every unit gets coverage calls. The entry owns their definitions once.
    if (interruptible) {
      const hooks = inspect ? '#include "x2cui.h"\n' + instrumentation(adapters) : '';
      files = {...files, [source]:files[source] + '\n' + checkpoint + hooks};
    }
    const objects = compileUnits(llvm, [
      'clang', '-cc1', '-triple', 'wasm64-unknown-emscripten', '-Os', '-emit-obj',
      '-target-feature', '+multivalue', '-target-feature', '+reference-types',
      '-mllvm', '-enable-emscripten-sjlj', '-fgnuc-version=4.2.1',
      ...coverage,
      '-iquote', 'runtime', '-isystem', 'builtin', '-isystem', 'sys',
      '-ferror-limit', '6', '-x', 'c'
    ], includes, files, sources, checks, library);
    progress('Linking');
    const allowed = interruptible ? [...imports, '__ide_poll', '__ide_yield'] : imports;
    if (inspect) allowed.push('__ide_sequence', '__ide_datum', '__ide_widget', '__ide_inspector', '__ide_parameters_done', '__ide_property');
    const linked = llvm([
      'wasm-ld', '-mwasm64', '-o', 'app.wasm', '--allow-undefined-file=imports.txt',
      '--strip-debug', '--export-table', '-z', 'stack-size=8388608', '--max-memory=1073741824',
      '--initial-memory=67108864', '--no-entry', '--stack-first', '--table-base=1',
      '--extra-features=extended-const', '-mllvm', '-enable-emscripten-sjlj',
      '--export-if-defined=main', '--export-if-defined=__main_argc_argv',
      '--export-if-defined=x2c_embed_keys',
      ...(inspect ? ['--export=ide_snapshot', '--export=ide_wake', '--wrap=cui_begin_frame',
        '--wrap=cui_end_frame', '--wrap=cui_inspector_begin_ex', '--wrap=cui_inspector_end',
        ...adapters.map(a => `--wrap=${a.fn}`)] : []),
      ...exports.filter(name => name !== 'main').map(name => '--export=' + name),
      ...Object.keys(objects), 'libx2cui.a', '--whole-archive', 'libx2c.a', '--no-whole-archive',
      'libcui.a', ...libraries
    ], {...archives, 'imports.txt':allowed.join('\n'), ...objects})['app.wasm'];
    // WebAssembly.Module has no API to recover bytes for a later export.
    return {...executable(linked), binary:linked, offset, asm, inspect};
  };
}
