/* Disposable patch bay. The app owns every wire and draws the canvas. */
import "x2cui" with App, Ui;

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  cui_vec2 dot = *(cui_vec2 *)data;
  ui.draw_rect(area, (cui_corners){0}, (cui_color){12, 27, 48, 255});
  ui.draw_circle((cui_vec2){area.x + dot.x, area.y + dot.y}, 8,
    (cui_color){80, 224, 192, 255});
}

int main(void) {
  App app = auto App.open(title: "Patch bay", width: 760, height: 720);
  static cui_node_view view = {0, 0, 1};
  static float x[3] = {20, 255, 490}, y[3] = {35, 70, 105};
  static float gain = 0.5f;
  static bool first = true, second, spare = true;
  static int created, removed, deleted, clicks, zooms;
  static cui_vec2 dot = {40, 40};
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "patch", width: fill, height: fill) {
      ui.label(%"Created $created Removed $removed Deleted $deleted Zooms $zooms");
      ui.label("Only the spare can be deleted. Only signal wires are accepted.");
      ui.node_editor ("Signal", view, height: 340) {
        ui.node (0, x[0], y[0], "Source") {
          ui.node_output(10, "Signal", type: 1);
          ui.node_output(11, "Clock", type: 2);
        }
        ui.node (1, x[1], y[1], "Gain") {
          ui.node_input(20, "Signal", type: 1);
          ui.node_content () ui.slider("Level", gain, 0, 1);
          ui.node_output(21, "Signal", type: 1);
        }
        if (spare) ui.node (2, x[2], y[2], "Spare") {
          ui.node_input(30, "Signal", type: 1);
          ui.node_input(31, "Clock", type: 2);
        }
        if (first) ui.node_link(100, 10, 20);
        if (second) ui.node_link(101, 21, 30);
        int a, b;
        while (ui.node_link_created(a, b)) {
          created++;
          if (a == 10 && b == 20) first = true;
          if (a == 21 && b == 30) second = true;
        }
        while (ui.node_link_removed(a)) {
          removed++;
          if (a == 100) first = false;
          if (a == 101) second = false;
        }
        while (ui.node_deleted(a)) {
          deleted++;
          if (a == 2) spare = false;
        }
      }
      if (ui.canvas_controls("View", view) & CUI_CANVAS_ZOOMED) zooms++;
      ui.label(%"Clicks $clicks Dot $(dot.x) $(dot.y)");
      cui_canvas_result pad = ui.canvas("Pad", fill, 160, paint, &dot, sizeof dot);
      if (pad.clicked) {
        clicks++;
        dot = pad.mouse;
      }
    }
  }
  return 0;
}
