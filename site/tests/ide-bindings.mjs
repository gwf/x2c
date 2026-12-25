// Optional. Run with node site/tests/ide-bindings.mjs <packaged IDE directory>.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {gunzipSync} from 'node:zlib';
import {generateWebMCP} from '../../packages/x2cui/tools/gen-webmcp.mjs';

const archive = name => JSON.parse(gunzipSync(readFileSync(join(process.argv[2],'ui',name+'.gz'))));
const {adapters} = archive('libraries');
const {cui,units} = archive('headers');
const bindings = readFileSync(new URL('../../packages/x2cui/builds/x2cui.c',import.meta.url),'utf8');
const generate = source => generateWebMCP(source,cui['cui.h'],units['x2cui-generate.x']);
assert.deepEqual(adapters,generate(bindings));
assert.equal(new Set(adapters.map(a=>a.fn)).size,adapters.length);
const lookup = fn => adapters.find(a=>a.fn==='cui_'+fn);
for (const [fn,mode] of Object.entries({
  money_input_ex:'double',scroll_begin:'scope',checkbox_ex:'bool',number_ex:'double',gradient_slider_ex:'float',step_slider_ex:'int',
  wheel_picker_ex:'enum',input_ex:'string',button_ex:'press',prop_enum_ex:'property',
  banner_ex:'observe',code_editor_ex:'editor',line_chart_ex:'plot',heatmap_ex:'mark',waveform_ex:'seek',time_histogram_ex:'interval',prop_text_ex:'editor',
  menu_begin:'overlay',context_menu_begin:'overlay',user_menu_begin:'overlay',
  menu_bar_menu_begin:'overlay',popover_begin:'overlay',dialog_begin:'overlay',
  sheet_begin:'overlay',menu_item_ex:'press',confirm_popover_ex:'confirm',confirm_button_ex:'trigger',
  board_begin_ex:'graph',board_item_begin_ex:'graph',board_link_ex:'link',
  board_menu_begin:'overlay',tree_table_menu_begin:'overlay',title_bar_begin:'scope',
  board_link_created:'event',board_link_removed:'event',table_begin_ex:'scope',
  table_group_row_ex:'bool',board_end:'end',board_item_end:'end',
  node_editor_begin_ex:'graph',node_begin_ex:'graph',node_link:'link',node_input_ex:'pin',
  node_link_created:'event',node_link_removed:'event',node_deleted:'event',
  canvas:'surface',canvas_ex:'surface',canvas_controls_ex:'graph',
  curve_editor_ex:'sequence',gradient_editor_ex:'sequence',event_track_ex:'sequence',
  timeline_editor_ex:'sequence',timeline_item_ex:'plot',
  tree_begin:'branch',tree_table_begin_ex:'grid',tree_table_name:'branch',
  data_grid_row:'row',data_grid_cell_edit:'editor',data_grid_edit:'editor',
  toggle_group_ex:'selection',multi_select_ex:'selection',prop_vec_ex:'vector',
  time_picker_ex:'time',date_range_picker_ex:'dates',histogram_slider_ex:'range'
})) assert.equal(lookup(fn)?.mode,mode,fn);
for (const fn of ['inspector_group','password_strength','otp_input','set_clipboard_text'])
  assert.equal(lookup(fn),undefined,fn);
for (const flag of ['password','read_only','disabled']) assert(lookup('input_ex').code.includes('->'+flag));
assert.match(lookup('input_ex').code,/CUI_SUBMITTED/);
assert.match(lookup('dialog_begin').code,/if \(r\)/);
assert.doesNotMatch(lookup('card_begin').code,/if \(r\)/);
for (const a of adapters.filter(a=>a.mode==='scope')) {
  const role = ['row','column'].includes(a.role)?'box':a.role;
  assert(adapters.some(b=>b.role===role && b.mode==='end'),role);
}
// A new signature-compatible slider must need no role entry in the host.
const probe = bindings.replace('cui_slider_ex(', 'cui_probe_ex(');
assert.equal(generate(probe).find(a=>a.role==='probe').mode,'float');
console.log('PASS',adapters.length,'SDK wrappers, policies and synthetic slider');
