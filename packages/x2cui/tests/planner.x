// Exercise both views of the planner without opening an app window.
#include <assert.h>
import "x2cui" with Offscreen, TextField, Ui;
module { "../examples/planner/model.x", "../examples/planner/view.x" }

static void edits(void) {
  sample(false);
  int a = plan.cards[0].id, b = plan.cards[2].id;
  String initial = document();
  assert(!connect_cards(a, a, ""));
  assert(!connect_cards(a, -1, ""));
  remember(0);
  int wire = connect_cards(a, b, "first draft");
  assert(wire && joined(a, b) && !connect_cards(b, a, ""));
  remember(EDIT_LINK);
  edge(wire).label = "proof";
  remember(EDIT_LINK);
  edge(wire).label = "proof copy";
  undo();
  assert(edge(wire).label == "first draft");

  // Removing a card takes all its wires with it in one step.
  int count = plan.edges;
  remove_card(a);
  assert(!card(a) && !edge(wire) && plan.edges == count - 2);
  undo();
  assert(card(a) && edge(wire) && plan.edges == count);
  undo();
  assert(!history && document() == initial);
  for (int i = 0; i < 2 * HISTORY; i++) {
    remember(0);
    card(a).x++;
  }
  assert(history == HISTORY);
  while (history) undo();
  assert(card(a).x == HISTORY);
}

static void files(void) {
  Path dir = Path.temp_dir();
  defer dir.remove_tree();
  Path file = dir.join("test.json");
  sample(true);
  plan.cards[0].note = "Pen & ink\nPaper \"sample\"";
  String original = document();
  assert(save_plan(file));
  plan.cards[0].note = "";
  assert(open_plan(file));
  assert(document() == original);
  assert(!restore("{}"));
  assert(!restore(original.replace("\"group\":0", "\"group\":-1")));
  assert(!restore(original.replace("\"from\":", "\"from\":999")));
  assert(!restore("{"));
  assert(document() == original);
  Path pending = file + ".new";
  pending.write_text("other");
  assert(!save_plan(file));
  assert(pending.read_text() == "other" && file.read_text() == original);
  {
    File bad = auto File.open(file, "wb");
    bad.write_all("a\0b", 3);
  }
  assert(!open_plan(file) && document() == original);
  file.write_text("unfinished");
  assert(!open_plan(file));
  assert(file.read_text() == "unfinished" && document() == original);
  assert(!save_plan(dir.join("missing", "plan.json")));
}

static void frame(Offscreen screen) {
  screen.begin();
  draw(screen.ui());
  screen.end();
  assert(screen.commands() > 0);
}

static void tap(Offscreen screen, float x, float y) {
  Ui ui = screen.ui();
  ui.input_mouse_move(x, y);
  frame(screen);
  ui.input_touch(0, true, x, y);
  ui.input_mouse_button(left, true);
  frame(screen);
  ui.input_touch(0, false, x, y);
  ui.input_mouse_button(left, false);
  frame(screen);
  frame(screen);
}

static void phone(void) {
  Offscreen screen = auto Offscreen.open(390, 800);
  screen.set_threads(1);
  screen.set_incremental(true);
  sample(true);
  Ui ui = screen.ui();
  for (int i = 0; i < 5; i++) frame(screen);
  tap(screen, 318, 34); // Add card
  assert(page == DETAILS && plan.count == 7);
  int added = selected;
  assert(card(added).title == "New card");
  tap(screen, 152, 235); // Title
  ui.input_text(" seven");
  frame(screen);
  ui.input_text("!");
  frame(screen);
  assert(card(added).title == "New card seven!");
  tap(screen, 227, 34); // Undo typing
  assert(card(added).title == "New card");
  tap(screen, 227, 34); // Undo Add card
  assert(plan.count == 6 && !card(added));
  tap(screen, 192, 120); // Groups
  assert(page == GROUPS);
  tap(screen, 83, 262); // Write feature
  assert(page == DETAILS && selected == plan.cards[0].id);
  tap(screen, 156, 598); // Other card
  for (int i = 0; i < 10; i++) frame(screen);
  tap(screen, 92, 454); // Book press
  tap(screen, 109, 667); // Link label
  ui.input_text("stock");
  frame(screen);
  tap(screen, 121, 731); // Link cards
  assert(plan.edges == 6 && plan.links[5].label == "stock");
  assert(joined(selected, plan.cards[2].id));
  tap(screen, 121, 731); // Remove link
  assert(plan.edges == 5 && !joined(selected, plan.cards[2].id));
  tap(screen, 227, 34);
  assert(plan.edges == 6 && plan.links[5].label == "stock");
  tap(screen, 227, 34);
  assert(plan.edges == 5 && !history);
  tap(screen, 72, 120); // Board
  assert(page == BOARD);

  // One continuous drag, one undo.
  float old_x = plan.cards[0].x;
  ui.input_mouse_move(127, 322);
  frame(screen);
  ui.input_mouse_button(left, true);
  frame(screen);
  ui.input_mouse_move(151, 344);
  frame(screen);
  ui.input_mouse_move(173, 368);
  frame(screen);
  ui.input_mouse_button(left, false);
  frame(screen);
  assert(plan.cards[0].x > old_x && history == 1);
  tap(screen, 227, 34);
  assert(plan.cards[0].x == old_x && !history);
}

int main(void) {
  edits();
  files();
  phone();
  Offscreen tiny = auto Offscreen.open(320, 650);
  tiny.set_threads(1);
  sample(true);
  for (int i = 0; i < 5; i++) frame(tiny);
  tap(tiny, 252, 34);
  assert(page == DETAILS && plan.count == 7);
  puts("Planner checks passed");
  return 0;
}
