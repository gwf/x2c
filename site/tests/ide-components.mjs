// Optional WebMCP regression check. The caller opens a disposable example,
// builds it and passes execute(toolName, arguments) and its current target.
import assert from "node:assert/strict";
import {setTimeout as delay} from "node:timers/promises";

export async function checkComponents(execute, target) {
  const use = (tool,args={}) => execute(tool,{...target,...args});
  const find = async role => (await use("find_component",{role})).nodes;
  async function one(role,label) {
    const matches = (await find(role)).filter(n => !label || n.label===label);
    assert.equal(matches.length,1,label || role);
    return matches[0];
  }
  const press = node => use("interact",{id:node.id,action:"press"});
  const set = (node,value) => use("interact",{id:node.id,action:"set_value",value});
  const read = async node => (await use("read_component",{id:node.id})).node;
  const tree = async id => (await use("inspect_ui",id ? {id} : {})).nodes;
  const initial = await tree();
  assert(initial.length>0);
  assert((await use("inspect_ui",{revision:"stale"})).error);
  assert((await use("read_component",{id:"missing"})).error);
  switch(target.file.split("/").at(-1)) {
    case "counter.x":
      assert((await press(await one("text"))).error);
      assert((await press(await one("button"))).delivered);
      assert.match((await one("text")).label,/Clicked 1 times/);
      break;
    case "todo.x": {
      const input = await one("input"), add = await one("button","Add");
      assert((await press(add)).error);
      assert((await set(input,"X".repeat(input.maxBytes+1))).error);
      assert((await set(input,"Verify")).retained);
      await press(add);
      assert((await set(await one("checkbox","Verify"),true)).retained);
      await set(await one("segmented"),1);
      assert.equal((await find("checkbox")).length,0);
      await set(await one("segmented"),2);
      assert.equal((await one("checkbox")).value,true);
      await press(await one("button","Clear done"));
      await delay(400);
      const modal = await one("dialog");
      assert((await tree(modal.id)).some(n=>n.label==="Clear"));
      assert((await set(input,"hidden")).error);
      await press(await one("button","Clear"));
      await delay(400);
      assert.equal((await find("checkbox")).length,0);
      await set(await one("segmented"),0);
      await set(input,"Delete me");
      await press(add);
      await press(await one("icon_button","Delete"));
      assert.equal((await find("checkbox")).length,0);
      break;
    }
    case "mail.x": {
      const prior = await find("item");
      await set(await one("search"),"Invoice");
      const item = await one("item");
      assert((await tree(item.id)).some(n=>/invoice/i.test(n.label)));
      assert((await press(prior.find(n=>n.id!==item.id))).error);
      await press(item);
      assert((await read(item)).selected);
      break;
    }
    case "orders.x": {
      const rows = await find("table_row");
      assert.equal(rows.length,6);
      const row = rows.find(n=>!n.selected);
      assert((await tree(row.id)).some(n=>n.role==="cell_text"));
      await press(row);
      assert((await read(row)).selected);
      const page = await one("pagination");
      assert((await set(page,215)).error);
      assert((await set(page,214)).retained);
      assert.equal((await read(page)).value,214);
      break;
    }
    case "particle-studio.x": {
      assert((await press(await one("canvas"))).error);
      await press(await one("button","Pause"));
      await delay(700);
      const count = (await find("parameter")).find(n=>n.field==="stars");
      assert((await set(count,1001)).error);
      assert((await set(count,730)).retained);
      assert.equal((await read(count)).value,730);
      assert((await find("text")).some(n=>n.label.includes("730 particles")));
      await press(await one("button","Undo"));
      assert.equal((await read(count)).value,count.value);
      await press(await one("button","Hide controls"));
      assert((await set(count,730)).error);
      break;
    }
    default: throw Error("Unexpected example");
  }
}
