// Project planner. The IDE builds these three files as one unit.
import "x2cui" with App, Offscreen, TextField, Ui;
module { "model.x", "view.x" }

static int shot(String path, bool phone) {
  Offscreen screen = auto Offscreen.open(phone ? 390 : 1180,
                                          phone ? 800 : 784);
  screen.ui().set_accent(violet);
  sample(phone);
  for (int i = 0; i < 8; i++) {
    screen.begin();
    draw(screen.ui());
    screen.end();
  }
  screen.write_png(path);
  return screen.commands() ? 0 : 1;
}

int main(int argc, char **argv) {
  if (argc == 3 && !strcmp(argv[1], "--shot")) return shot(argv[2], false);
  if (argc == 3 && !strcmp(argv[1], "--phone")) return shot(argv[2], true);
  Path file = argc > 1 ? argv[1] : "planner.json";
  App app = auto App.open(title: "Project planner", width: 1180, height: 784,
                          min_width: 320, min_height: 360);
  Ui ui = app.ui();
  ui.set_accent(violet);
  bool first = true;
  while (app.frame()) {
    if (first) {
      sample(ui.viewport_size().x < 600);
      unreadable = !open_plan(file);
      first = false;
    }
    draw(ui);
    if (changed && (unreadable || !ui.mouse_down(left))) {
      write_failed = !unreadable && !save_plan(file);
      changed = false;
    }
  }
  if (changed && !unreadable) save_plan(file);
  return 0;
}
