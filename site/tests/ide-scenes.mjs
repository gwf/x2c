// Optional fixture for a disposable IDE session. Pass the packaged component index.
import assert from "node:assert/strict";

export function sceneSource(c) {
  const scenes = ['slider','switch','select','radio','textarea','tabs','number','chip','knob','fader','scrub',
    'gradient_slider','control_tile','step_slider','toolbar_radio','wheel_picker','ruler_slider','nav_item','toolbar_cycle']
  return `import "x2cui" with Ui, App, TextField;
static TextField bio;
${scenes.map(name=>'static void scene_'+name+'(Ui ui) {\n'+c[name].example+'\n}').join('\n')}
int main(void) {
  App app = auto App.open(title: "Scene checks",width:620,height:800);
  bio = TextField.new(64);
  TextField secret=TextField.new(20);
  while (app.frame()) {
    Ui ui=app.ui();
    ui.scroll (id:"tests",width: fill,height: fill) {
      ${scenes.map(name=>'scene_'+name+'(ui);').join('\n')}
      static int stars, group;
      static bool linked, listed, menu, status;
      ui.rating("score", stars, 5);
      ui.radio_group("group", %("A" "B" "C"), group);
      if (ui.link("Details")) linked = true;
      if (ui.list_item("First")) listed = true;
      ui.status_bar ("bar") {
        if (ui.status_bar_item("Ready")) status = true;
      }
      if (ui.menu_item("Sort")) menu = true;
      if (linked) ui.label("link OK");
      if (listed) ui.label("list_item OK");
      if (status) ui.label("status_bar_item OK");
      if (menu) ui.label("menu_item OK");
      ui.input("private",secret,password:true);
      ui.input("locked",secret,read_only:true);
    }
  }
  return 0;
}`;
}

export async function checkScenes(use, active, snapshot) {
  assert(!snapshot.nodes.some(n => n.label === "private"));
  assert(snapshot.nodes.find(n => n.label === "locked").disabled);
  const cases = {
    slider:55, switch:false, select:3, radio:null, textarea:"caf\u00e9", tabs:1,
    number:7, chip:false, knob:3000, fader:-15, scrub:53, gradient_slider:120,
    control_tile:false, step_slider:2, toolbar_radio:1, wheel_picker:5,
    ruler_slider:180, nav_item:null, toolbar_cycle:2, rating:4, radio_group:2,
    link:null, list_item:null, status_bar_item:null, menu_item:null
  };
  for (const [role,value] of Object.entries(cases)) {
    const node = snapshot.nodes.find(n => n.role===role && !n.disabled);
    assert(node,role);
    const target = {...active,id:node.id};
    const action = value===null ? {action:"press"} : {action:"set_value",value};
    const result = await use("interact",{...target,...action});
    assert(result.delivered,role);
    const read = await use("read_component",target);
    if (role==="radio") assert(read.node.selected);
    else if (value===null) {
      if (role!=="nav_item")
        assert((await use("inspect_ui",active)).nodes.some(n=>n.label===role+" OK"),role);
    } else if (read.node.type==="float")
      assert(Math.abs(read.node.value-value)<=Math.max(1,Math.abs(value))*2**-23);
    else assert.equal(read.node.value,value);
    console.log("CHECK",role,JSON.stringify(result));
  }
}
