// Optional. Run with node site/tests/ide-actions.mjs <browser SDK directory>.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { guest } from "./ide-guest.mjs";

const inspect = page => page.evaluate(() => window.inspectUI().nodes);
const act = (page, node, action, value) => page.evaluate(
  request => window.interactUI(request, () => true), { id: node.id, action, value });

const orders = new URL("../../packages/x2cui/examples/orders.x", import.meta.url);
await guest(readFileSync(orders, "utf8"), async page => {
  await page.waitForFunction(() => window.inspectUI?.()?.nodes.some(n => n.role === "table_row"));
  const nodes = await inspect(page);
  const column = title => nodes.find(n => n.role === "table_column" && n.label === title);
  const date = column("Date"), amount = column("Amount");
  assert.deepEqual(date.actions, []);
  assert.ok((await act(page, date, "press")).error);

  // The selected order moves to a different position on each sort.
  const cell = nodes.find(n => n.role === "cell_text" && n.label === "#3018");
  const row = nodes.find(n => n.id === cell.parent);
  assert.ok((await act(page, row, "press")).delivered);
  const byAmount = ["#3020", "#3018", "#3021", "#3019", "#3017", "#3016"];
  for (const descending of [false, true]) {
    const result = await act(page, amount, "press");
    assert.ok(result.retained, JSON.stringify(result));
    assert.equal(result.observed.value, descending);
    const current = await inspect(page);
    const ids = current.filter(n => n.role === "cell_text" && n.label.startsWith("#"));
    assert.deepEqual(ids.map(n => n.label), descending ? byAmount.toReversed() : byAmount);
    assert.deepEqual(current.filter(n => n.role === "table_row" && n.selected).map(n => n.id), [row.id]);
  }
  console.log("PASS Orders header sorting and selection");
}, { input: "local/orders.x" });

const cards = `
import "x2cui" with App, Ui;
typedef struct Knob { int speed; } Knob;

int main(void) {
  App app = auto App.open(title: "Plan", width: 760, height: 560);
  Ui ui = app.ui();
  cui_node_view view = {0,0,1};
  cui_rect draft = {20,30,150,90}, review = {300,80,150,90};
  Knob knobs[2] = {{3},{5}};
  cui_table_sort sort = {-1, false};
  bool linked = false, locked = false, reverse = false;
  while (app.frame()) {
    ui.board ("plan", view, height: 230) {
      int from, to, id;
      while (ui.board_link_created(from, to))
        if (from == 1 && to == 2) linked = true;
      while (ui.board_link_removed(id))
        if (id == 7) linked = false;
      ui.board_item (1, draft) ui.text("Draft");
      ui.board_item (2, review, locked: locked) ui.text("Review");
      if (linked) ui.board_link(7, 1, 2, label: "Done");
    }
    if (ui.button("Lock")) locked = !locked;
    ui.table ("totals", sort: &sort, columns: {"Total": descending_first(right(100))}) {
      ui.table_row (row) ui.cell_text("12");
    }
    if (ui.button("Reverse")) reverse = !reverse;
    for (int i = 0; i < 2; i++) {
      int j = reverse ? 1 - i : i;
      ui.id (j) {
        ui.parameters("controls", knobs[j], speed: {label: "Speed", min: 0, max: 30});
      }
    }
  }
  return 0;
}`;
await guest(cards, async page => {
  await page.waitForFunction(() => window.inspectParameters?.()?.parameters.length === 2);
  const nodes = await inspect(page);
  const button = label => nodes.find(n => n.role === "button" && n.label === label);
  const [one, two] = nodes.filter(n => n.role === "parameter");
  assert.notEqual(one.id, two.id);
  const set = request => page.evaluate(args => window.setParameter(args, () => true), request);
  assert.ok((await set({ inspector: "controls", field: "speed", value: 7 })).error);
  assert.equal((await set({ id: two.id, value: 9 })).parameter.value, 9);
  assert.ok((await act(page, button("Reverse"), "press")).delivered);
  const rows = await page.evaluate(() => window.inspectParameters().parameters);
  assert.deepEqual(rows.map(r => [r.id, r.value]), [[two.id, 9], [one.id, 3]]);

  const total = nodes.find(n => n.role === "table_column");
  assert.equal((await act(page, total, "press")).observed.value, true);
  assert.equal((await act(page, total, "press")).observed.value, false);

  const board = nodes.find(n => n.role === "board");
  const connect = (from, to) => act(page, board, "connect", [from, to]);
  const veto = await connect(2, 1);
  assert.ok(veto.delivered && !veto.retained);
  assert.ok((await connect(1, 2)).retained);
  assert.ok((await connect(2, 1)).error);
  const links = async () => (await inspect(page)).filter(n => n.role === "board_link");
  const [link] = await links();
  assert.deepEqual([link.linkId, link.from, link.to], [7, 1, 2]);
  assert.ok((await act(page, button("Lock"), "press")).delivered);
  assert.match((await act(page, board, "disconnect", link.linkId)).error, /locked/i);
  assert.ok((await act(page, button("Lock"), "press")).delivered);
  assert.ok((await act(page, board, "disconnect", link.linkId)).retained);
  assert.deepEqual(await links(), []);
  console.log("PASS scoped parameters, descending-first sort and Board link events");
}, { input: "local/plan.x" });
