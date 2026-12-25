#pragma once

/*  board.x -- the gallery's Board page */

#include "state.x"

class Step {
  cui_rect rect;
  TextField title;
  cui_tone tone;
  bool done;
} *;

void Step.init(Step step, float x, float y, String title, cui_tone tone) {
  step.rect = (cui_rect){ x, y, 176, 0 };
  step.title = TextField.of(title, 64);
  step.tone = tone;
}

class Arrow {
  int from, to;
  TextField label;
  bool dashed, elbow;
} *;

void Arrow.init(Arrow line, int from, int to, String label) {
  line.from = from;
  line.to = to;
  line.label = TextField.of(label, 48);
}

// The board reports ids even after the steps have moved or been removed.
static int next_step, next_line;
static Map steps, lines;
static cui_node_view view;
static float initial_width;

static int add_step(float x, float y, String title, cui_tone tone) {
  int id = ++next_step;
  Scope owner = steps;
  auto (&owner) steps[id] = Step.new(x, y, title, tone);
  return id;
}

static void connect_steps(int from, int to, String label) {
  Scope owner = lines;
  auto (&owner) lines[++next_line] = Arrow.new(from, to, label);
}

static void start_over(bool narrow) {
  steps.cleanup();
  lines.cleanup();
  steps = {};
  lines = {};
  view = (cui_node_view){ 0, 0, 1 };
  // Work from top to bottom on phones, left to right on wider screens.
  initial_width = narrow ? 404 : 712;
  int collect = add_step(narrow ? 114 : 24, narrow ? 24 : 154,
                         "Collect samples", CUI_TONE_INFO);
  int write = add_step(narrow ? 16 : 268, narrow ? 166 : 32,
                       "Write chapters", CUI_TONE_VIOLET);
  int draw = add_step(narrow ? 212 : 268, narrow ? 166 : 276,
                      "Draw figures", CUI_TONE_TEAL);
  int print = add_step(narrow ? 114 : 512, narrow ? 308 : 154,
                       "Send to print", CUI_TONE_WARNING);
  connect_steps(collect, write, "notes");
  connect_steps(collect, draw, "photos");
  connect_steps(write, print, "text");
  connect_steps(draw, print, "art");
}

// Changes come from the previous frame. Removing a step also reports
// each of its lines, so the two maps can be updated independently.
static void edit_plan(Ui ui) {
  int id, from, to;
  float x, y;
  while (ui.board_item_deleted(id)) steps.del(id);
  while (ui.board_link_removed(id)) lines.del(id);
  while (ui.board_link_created(from, to)) connect_steps(from, to, "");
  while (ui.board_link_dropped(from, x, y)) {
    int step = add_step(x - 88, y - 35, "New step", CUI_TONE_ACCENT);
    connect_steps(from, step, "");
  }
  while (ui.board_activated(id, x, y))
    if (id < 0) add_step(x - 88, y - 35, "New step", CUI_TONE_ACCENT);
  while (ui.board_label_changed(id)) ui.toast("Label updated");
}

static void board_menu(Ui ui) {
  cui_board_target target;
  ui.board_menu ("plan", target) {
    // A menu can still be fading out after Start over.
    if (steps.contains(target.item)) {
      Step step = steps[target.item];
      if (ui.menu_item("Done", checked: step.done)) step.done = !step.done;
    } else if (lines.contains(target.link)) {
      Arrow line = lines[target.link];
      if (ui.menu_item("Dashed line", checked: line.dashed))
        line.dashed = !line.dashed;
      if (ui.menu_item("Right angles", checked: line.elbow))
        line.elbow = !line.elbow;
    } else if (target.item < 0 && target.link < 0 &&
               ui.menu_item("New step here", icon: plus))
      add_step(target.x - 88, target.y - 35, "New step", CUI_TONE_ACCENT);
  }
}

void page_board(Ui ui) {
  section(ui, "Field guide",
          "Drag a card to move it or pull a handle to connect it. "
          "Double-click the canvas to add a step. Click a title or a "
          "line label to edit it.");
  float width = ui.get_rect(ui.make_id("plan")).w;
  ui.title_bar ("project", icon: notebook_pen, title: "Publishing plan") {
    ui.spacer();
    if (ui.button("Start over", icon: rotate_ccw, size: sm) || !next_step)
      start_over((width > 0 ? width : ui.viewport_size().x) < 600);
  }
  // Fit the initial plan once the board has a width. Leave later zooms
  // alone so the user can work on just one step.
  if (initial_width && width > 0) {
    if (width < initial_width) view.zoom = width / initial_width;
    else view.x = (width - initial_width) / 2;
    initial_width = 0;
  }
  ui.board ("plan", view, height: 420, snap: 8, minimap: width >= 600) {
    edit_plan(ui);
    foreach ((int id, Step step) in steps)
      ui.board_item (id, step.rect, tone: step.tone) {
        ui.inline_edit("##title", step.title, width: fill);
        ui.checkbox("Done", step.done);
      }
    foreach ((int id, Arrow line) in lines)
      ui.board_link(id, line.from, line.to, label_edit: line.label,
                    path: line.elbow ? elbow : straight,
                    dash: line.dashed ? dashed : solid,
                    start_cap: dot, end_cap: arrow, tone: info);
  }
  board_menu(ui);
  ui.secondary("Right-click for actions. Delete removes the selection. "
               "Drag the canvas to pan, scroll to zoom and press F to fit.");
}
