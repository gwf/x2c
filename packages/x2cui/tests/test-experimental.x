/*  test-experimental.x -- component input, results and borrowed data */

import "x2cui" with Offscreen, TextField, TreeNodes, Ui, voice_resample;

#include "test-support.x"
#include "../../../unittest/test-macros.x"

static char clipboard[64];
static void set_clipboard(void *user, const char *text) {
  snprintf(clipboard, sizeof clipboard, "%s", text);
}
static const char *get_clipboard(void *user) => clipboard;

static void clipboard_uses_platform_hooks(void) {
  Offscreen screen = auto Offscreen.open(200, 100);
  Ui ui = screen.ui();
  cui_platform_iface platform = {
    .set_clipboard = set_clipboard, .get_clipboard = get_clipboard };
  ui.set_platform(platform);
  ui.set_clipboard_text("experimental clipboard");
  String saved = ui.get_clipboard_text();
  EXPECT_STR_EQ(saved, "experimental clipboard");
  ui.set_clipboard_text("changed");
  EXPECT_STR_EQ(saved, "experimental clipboard");
  EXPECT_STR_EQ(ui.get_clipboard_text(), "changed");
  cui_platform_iface empty = {};
  ui.set_platform(empty);
  ui.set_clipboard_text("ignored");
  EXPECT_TRUE(ui.get_clipboard_text().len() == 0);
}

static void voice_resampling_keeps_peaks(void) {
  ArrayFloat levels = [0.1f, 0.8f, 0.2f, 0.6f];
  ArrayFloat peaks = voice_resample(levels, 2);
  EXPECT_INT_EQ(peaks.len(), 2);
  EXPECT_TRUE(peaks[0] == 0.8f && peaks[1] == 0.6f);
  peaks[0] = 0;
  EXPECT_TRUE(levels[1] == 0.8f);
  EXPECT_INT_EQ(voice_resample(levels, 0).len(), 0);
}

static void paint_wheel(Ui ui, cui_rect rect, void *data) {
  ui.wheel_region(*(cui_id *) data, rect);
}

static bool wheel_frame(Offscreen screen, cui_vec2 &delta) {
  screen.begin();
  Ui ui = screen.ui();
  cui_id id = ui.make_id("wheel-region");
  bool taken = ui.wheel_take(id, delta);
  ui.canvas("canvas", 180, 80, paint_wheel, &id, sizeof id);
  screen.end();
  return taken;
}

static void canvas_consumes_both_wheel_axes_once(void) {
  Offscreen screen = auto Offscreen.open(200, 100);
  cui_vec2 delta = {};
  wheel_frame(screen, delta);
  screen.ui().input_mouse_move(50, 40);
  wheel_frame(screen, delta);
  screen.ui().input_scroll(0.5f, -1);
  EXPECT_TRUE(wheel_frame(screen, delta));
  EXPECT_TRUE(delta.x == 0.5f && delta.y == -1);
  EXPECT_FALSE(wheel_frame(screen, delta));
}

static void board_labels_edit_the_callers_field(void) {
  Offscreen screen = auto Offscreen.open(600, 280);
  Ui ui = screen.ui();
  TextField label = TextField.of("Draft", 16);
  cui_node_view view = {};
  cui_rect a = { 40, 40, 100, 60 }, b = { 400, 40, 100, 60 };
  cui_rect far = { 2000, 40, 100, 60 };
  int changed = 0, link = -1;
  for (int i = 0; i < 11; i++) {
    if (i == 3) {
      cui_rect bounds = ui.get_rect(ui.make_id("board"));
      ui.input_mouse_move(bounds.x + 270, bounds.y + 70);
    }
    if (i == 4) ui.input_mouse_button(left, true);
    if (i == 5) ui.input_mouse_button(left, false);
    if (i == 7) ui.input_text("Edited");
    if (i == 8) ui.input_key(enter, true, 0);
    if (i == 9) ui.input_key(enter, false, 0);
    screen.begin();
    ui.board ("board", view, height: 240) {
      if (ui.board_label_changed(link)) changed++;
      ui.board_item (1, a, tone: info) ui.text("First");
      ui.board_item (2, b) ui.text("Last");
      // Only the first frame builds items before the board has bounds.
      ui.board_item (3, far) EXPECT_INT_EQ(i, 0);
      ui.board_link(7, 1, 2, path: straight, label_edit: label);
    }
    screen.end();
  }
  EXPECT_INT_EQ(changed, 1);
  EXPECT_INT_EQ(link, 7);
  EXPECT_STR_EQ(label.text(), "Edited");
}

static void tree_events_and_moves_keep_node_identity(void) {
  Offscreen screen = auto Offscreen.open(320, 240);
  Ui ui = screen.ui();
  TreeNodes nodes = TreeNodes.of([
    {parent: -1, first_child: -1, next_sibling: 1},
    {parent: -1, first_child: -1, next_sibling: -1}]);
  cui_tree_table_events events = { .activated = 9 };
  screen.begin();
  ui.tree_table ("files", [{title: "Name", width: 240}], nodes,
                 draggable: true, events: events) {
    while (ui.tree_table_row() >= 0) ui.tree_table_name("File", file);
  }
  EXPECT_INT_EQ(events.activated, -1);
  EXPECT_INT_EQ(events.drop_count, 0);
  screen.end();

  int moved = 1;
  events = (cui_tree_table_events){
    .dropped = &moved, .drop_count = 1,
    .drop_target = 0, .drop_where = CUI_TREE_DROP_BEFORE };
  EXPECT_INT_EQ(nodes.move(0, events), 1);
  EXPECT_INT_EQ(nodes[1].next_sibling, 0);
  EXPECT_INT_EQ(nodes[0].next_sibling, -1);
}

static void json_selection_distinguishes_a_root_and_empty_text(void) {
  Offscreen screen = auto Offscreen.open(320, 240);
  Ui ui = screen.ui();
  String json = "{\"key\":\"\"}", path = NULL, value = NULL, saved = NULL;
  for (int i = 0; i < 9; i++) {
    if (i == 2 || i == 6) {
      cui_rect box = ui.get_rect(ui.make_id("json"));
      ui.input_mouse_move(box.x + 60, box.y + (i == 2 ? 45 : 21));
    }
    if (i == 3 || i == 7) ui.input_mouse_button(left, true);
    if (i == 4 || i == 8) ui.input_mouse_button(left, false);
    screen.begin();
    ui.json_view("json", json, expand_depth: 2, max_nodes: 8);
    bool has = ui.json_view_selection("json", path, value);
    if (i == 0) EXPECT_FALSE(has);
    if (i == 5) {
      EXPECT_TRUE(has);
      EXPECT_STR_EQ(path, "key");
      EXPECT_TRUE(value.len() == 0);
      saved = path;
    }
    if (i == 8) {
      EXPECT_TRUE(has);
      EXPECT_TRUE(path.len() == 0);
      EXPECT_STR_EQ(value, json);
      EXPECT_STR_EQ(saved, "key");
    }
    screen.end();
  }
}

static void table_headers_take_the_nested_sort_modifier(void) {
  Offscreen screen = auto Offscreen.open(320, 240);
  Ui ui = screen.ui();
  cui_table_sort sort = { .column = -1 };
  bool open = true;
  for (int i = 0; i < 6; i++) {
    if (i == 3) ui.input_mouse_move(185, 19);
    if (i == 4) ui.input_mouse_button(left, true);
    if (i == 5) ui.input_mouse_button(left, false);
    screen.begin();
    ui.table ("orders", sort: &sort,
              columns: {"Name": 120, "Total": right(descending_first(120))}) {
      ui.table_group_row(open);
      ui.cell_text("Subtotal");
      ui.cell_text("26");
      if (open) ui.table_row (row) {
        ui.cell_text("Books");
        ui.cell_text("26");
      }
      ui.table_reveal_row(0);
    }
    screen.end();
  }
  EXPECT_INT_EQ(sort.column, 1);
  EXPECT_TRUE(sort.descending);
}

static void a_palette_query_outlives_the_palette(void) {
  Offscreen screen = auto Offscreen.open(600, 360);
  Ui ui = screen.ui();
  bool open = true;
  String query = NULL;
  for (int i = 0; i < 6; i++) {
    if (i == 3) ui.input_text("Save");
    if (i == 5) ui.input_key(enter, true, 0);
    screen.begin();
    int chosen = ui.command_palette(open, [{title: "Save as"}]);
    if (i == 4) query = ui.command_palette_query();
    if (i == 5) {
      EXPECT_INT_EQ(chosen, 0);
      EXPECT_FALSE(open);
      EXPECT_TRUE(ui.command_palette_query().len() == 0);
    }
    screen.end();
  }
  EXPECT_STR_EQ(query, "Save");
}

static void click_timing_fires_once_and_restores_the_scope(void) {
  Offscreen screen = auto Offscreen.open(220, 100);
  Ui ui = screen.ui();
  int clicks = 0;
  for (int i = 0; i < 5; i++) {
    if (i == 2) ui.input_mouse_move(40, 16);
    if (i == 3) ui.input_mouse_button(left, true);
    if (i == 4) ui.input_mouse_button(left, false);
    screen.begin();
    ui.click_on_press (true) {
      EXPECT_TRUE(ui.is_click_on_press());
      if (ui.button("Press", width: 120)) clicks++;
    }
    EXPECT_FALSE(ui.is_click_on_press());
    if (i == 3) EXPECT_INT_EQ(clicks, 1);
    screen.end();
  }
  EXPECT_INT_EQ(clicks, 1);
}

int main(void) {
  TestHarness_begin();
  $test.run(clipboard_uses_platform_hooks);
  $test.run(voice_resampling_keeps_peaks);
  $test.run(canvas_consumes_both_wheel_axes_once);
  $test.run(board_labels_edit_the_callers_field);
  $test.run(tree_events_and_moves_keep_node_identity);
  $test.run(json_selection_distinguishes_a_root_and_empty_text);
  $test.run(table_headers_take_the_nested_sort_modifier);
  $test.run(a_palette_query_outlives_the_palette);
  $test.run(click_timing_fires_once_and_restores_the_scope);
  return TestHarness_finish();
}
