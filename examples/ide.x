import "x2cui" with App, Offscreen, TextField, Ui;
#include "ide/host.h"

// Each sample is an independent, single-source project.
typedef struct Document {
  String path, name, original;
  TextField source;
  bool shown, changed;
} Document;

static Document samples[] = {
  { "examples/foreach.x", "foreach.x" },
  { "examples/power/iterators.x", "iterators.x" },
  { "examples/power/match.x", "match.x" },
  { "examples/magic/fields.x", "fields.x" },
  { "wasm/terminal/hello.x", "hello.x" }
};
enum { CONSOLE_COUNT = sizeof samples / sizeof samples[0] };
static Document *docs;
static int count, graphics_start;
static bool live, expanded, waiting;
static TextField input, filter;
static Array visits = [];
static int visit;
static bool reveal, toggle_sidebar, hide_output;
static String timing = "";
static int selected, line, column, problem, problem_column;
static bool edited_since_run;
static bool explorer = true, panel = true, busy, jump;
static String status = "Ready";
static cui_terminal_buffer logbook, output;
static char history[65536], transcript[1048576], message[1048577];
static cui_terminal_line entries[512], rows[8192];

static void stop(void) {
  ide_stop();
  waiting = false;
  input.set("");
  live = expanded = false;
  busy = false;
  logbook.printf("Stopped\n");
  status = "Stopped";
}

static void choose(int index) {
  if (selected == index) return;
  stop();
  selected = index;
  if (!docs[index].shown) {
    filter.set("");
    for (int i = 0; i < count; i++) docs[i].shown = true;
  }
  reveal = true;
  cui_terminal_clear(&output);
  cui_terminal_clear(&logbook);
  status = "Ready";
  problem = 0;
  jump = edited_since_run = false;
}

static void play(void) {
  if (busy) {
    stop();
    return;
  }
  Document d = docs[selected];
  busy = true;
  edited_since_run = false;
  problem = 0;
  hide_output = false;
  timing = "";
  status = "Building";
  cui_terminal_clear(&logbook);
  logbook.printf("Run %s\n", d.path);
  ide_run(d.path, d.source.buffer, selected >= CONSOLE_COUNT);
}

// Matches compiler.mjs. Only a new launch replaces the previous output.
enum { STAGE = 1, OUTPUT, LAUNCH, EXITED, FAILED, LOCATION, READY, CLOSED, INPUT, TOGGLE_SIZE };

static void receive(void) {
  int event;
  while ((event = ide_poll(message, sizeof message))) {
    if (event == TOGGLE_SIZE) {
      expanded = !expanded;
      continue;
    }
    if (event == INPUT) {
      waiting = true;
      status = "Waiting for input";
      continue;
    }
    if (event == OUTPUT) {
      cui_terminal_write(&output, message, -1);
      continue;
    }
    if (event == LOCATION) {
      if (!edited_since_run) sscanf(message, "%d:%d", &problem, &problem_column);
      continue;
    }
    logbook.printf("%s\n", message);
    switch (event) {
      case STAGE:
        if (!strncmp(message, "Built in ", 9) || !strcmp(message, "Reused executable"))
          timing = String.new(message);
        break;
      case LAUNCH:
        cui_terminal_clear(&output);
        status = "Running";
        break;
      case READY:
        live = true;
        busy = false;
        status = "Running";
        break;
      case CLOSED:
        live = expanded = false;
        if (!busy) status = "Closed";
        break;
      case EXITED:
        busy = false;
        status = "Finished";
        break;
      case FAILED:
        expanded = false;
        busy = false;
        panel = true;
        status = "Failed";
        break;
    }
  }
}

static void navigate(Ui ui) {
  if (ui.icon_button(panel_left, size: sm, variant: ghost,
                     tooltip: explorer ? "Hide sidebar" : "Show sidebar"))
    toggle_sidebar = true;
  bool back = visit > 0, forward = visit + 1 < visits.len();
  if (ui.icon_button(arrow_left, size: sm, variant: ghost, disabled: !back,
                     tooltip: back ? docs[(int)visits[visit - 1]].name : "Back"))
    choose(visits[--visit]);
  if (ui.icon_button(arrow_right, size: sm, variant: ghost, disabled: !forward,
                     tooltip: forward ? docs[(int)visits[visit + 1]].name : "Forward"))
    choose(visits[++visit]);
}

static void open_file(int index) {
  if (index == selected) return;
  visits.resize(++visit);
  visits.push(index);
  choose(index);
}

typedef struct Group {
  String title;
  int first, end;
  bool open;
} Group;

static void files(Ui ui, Group group) {
  for (int i = group.first; i < group.end; i++) {
    if (!docs[i].shown) continue;
    ui.tree (docs[i].name, NULL, leaf: true, selected: selected == i, icon: code) {}
    if (ui.tree_clicked()) open_file(i);
  }
}

static void sidebar(Ui ui, float width) {
  ui.column (width: width, height: fill, bg: surface) {
    int action;
    bool clear = ui.focused_id() == ui.make_id("filter") && ui.key_pressed(CUI_KEY_ESCAPE);
    ui.row (width: fill, height: 52, pad_x: 6, gap: 2, align: center, bg: surface_muted) {
      navigate(ui);
      action = ui.input("filter", filter, placeholder: "Filter", size: sm,
                        icon: search, width: fill);
    }
    if (clear) {
      filter.set("");
      action |= CUI_CHANGED;
    }
    if (action & CUI_CHANGED) {
      String needle = filter.text().lower();
      for (int i = 0; i < count; i++)
        docs[i].shown = filter.empty() || docs[i].name.lower().contains(needle);
      ui.scroll_to("projects", 0);
    }
    static bool folded[6];
    Group groups[] = {
      {"Beauty of Nature", CONSOLE_COUNT, graphics_start},
      {"Basics", 0, 1}, {"Power", 1, 3}, {"Magic", 3, 4},
      {"Terminal", 4, CONSOLE_COUNT}, {"Graphics", graphics_start, count}
    };
    ui.scroll (id: "projects", height: fill, width: fill, gap: 3, pad: 7) {
      bool found = false;
      for (int i = 0; i < 6; i++) {
        Group group = groups[i];
        int first = group.first;
        while (first < group.end && !docs[first].shown) first++;
        if (first == group.end) continue;
        if (!found && (action & CUI_SUBMITTED)) open_file(first);
        found = true;
        if (reveal && selected >= group.first && selected < group.end)
          folded[i] = false;
        group.open = !folded[i] || !filter.empty();
        ui.tree (group.title, group.open) files(ui, group);
        if (filter.empty()) folded[i] = !group.open;
      }
      if (!found) ui.text("No matching files", size: 13, color: text_secondary);
    }
    reveal = false;
    if (ide_available()) ui.box (height: 36) {}
  }
}

static bool run;
static void execution(Ui ui) {
  bool stop_app = busy || (live && !edited_since_run);
  if (ui.button(stop_app ? "Stop" : edited_since_run ? "Run changes" : "Run",
                variant: stop_app ? CUI_BUTTON_SECONDARY : CUI_BUTTON_PRIMARY,
                disabled: !ide_available(), icon: stop_app ? CUI_ICON_SQUARE : CUI_ICON_PLAY))
    run = true;
}

static void edit(Ui ui) {
  ui.column (width: fill, height: fill) {
    ui.row (width: fill, height: 52, pad_x: 6, gap: 6, align: center, bg: surface_muted) {
      if (!explorer) {
        ui.row (gap: 2, align: center) navigate(ui);
        ui.text("|", color: text_secondary);
      }
      Document d = docs[selected];
      ui.icon(code, 16, accent);
      ui.box (width: fill) ui.text(d.name, font: medium, nowrap: true);
      if (d.changed && ui.icon_button(rotate_ccw, size: sm, variant: ghost,
                                     tooltip: "Restore original")) {
        d.source.set(d.original);
        docs[selected].changed = false;
        edited_since_run = live && status != "Failed";
        problem = 0;
      }
      if (ui.viewport_size().x > 700)
        ui.text(%"Ln $line, Col $column", size: 13, color: text_secondary);
      if (hide_output && ui.icon_button(chevron_left, size: sm, variant: ghost,
                                       tooltip: "Show output")) hide_output = false;
      execution(ui);
    }
    Document d = docs[selected];
    if (jump) {
      ui.code_editor_goto(d.path, problem, problem_column);
      jump = false;
    }
    cui_code_editor_result result = ui.code_editor(
      d.path, d.source, lang: "c", height: -1, size: 15);
    line = result.line;
    column = result.column;
    if (result.changed) {
      edited_since_run = true;
      docs[selected].changed = strcmp(d.source.buffer, d.original) != 0;
      problem = 0;
    }
    if (result.refused) status = "Edit exceeds file capacity";
  }
}

static void build_panel(Ui ui) {
  ui.row (width: fill, height: 46, pad_x: 6, gap: 10, align: center, bg: surface_muted) {
    if (ui.button("Build", size: sm, variant: ghost,
                  icon: panel ? CUI_ICON_CHEVRON_DOWN : CUI_ICON_CHEVRON_RIGHT))
      panel = !panel;
    if ((status == "Running" || status == "Finished") && timing != "")
      ui.text(timing, size: 13, color: text_secondary);
    ui.text(status, size: 13, color: text_secondary);
    if (problem && ui.button(%"Go to line $problem", size: sm)) jump = true;
  }
  if (panel) ui.terminal("build", logbook, height: -1, size: 13, no_input: true);
}

static void output_toggle(Ui ui) {
  if (!expanded && ui.icon_button(chevron_right, size: sm, variant: ghost,
                                  tooltip: "Hide output")) hide_output = true;
}

static void result_pane(Ui ui) {
  ui.column (width: fill, height: fill) {
    if (live) {
      bool footer = docs[selected].path == "examples/cbn/hp.x";
      ui.row (width: fill, align: center, height: 52, pad_x: 12, gap: 10, bg: surface_muted) {
        output_toggle(ui);
        ui.text(footer ? "Hodgepodge" : docs[selected].name, font: medium);
        ui.box (width: fill) ui.text(edited_since_run || busy || status == "Failed" ?
            "Previous build" : "Running", size: 13, color: text_secondary);
        if (expanded) execution(ui);
        if (ui.button("Install", icon: download, variant: primary)) ide_host();
        if (!footer && ui.button(expanded ? "Split" : "Expand", size: sm, variant: ghost))
          expanded = !expanded;
      }
      ui.box (id: "guest", width: fill, height: fill) {}
      cui_rect r = ui.get_rect(ui.make_id("guest"));
      cui_vec2 view = ui.viewport_size();
      if (view.x > 0 && view.y > 0)
        ide_place(r.x / view.x, r.y / view.y, r.w / view.x, r.h / view.y,
                  footer ? expanded : -1);
    } else {
      ui.row (width: fill, height: 52, align: center, pad_x: 12, gap: 10, bg: surface_muted) {
        output_toggle(ui);
        ui.text("Output", font: medium);
      }
      ui.terminal("output", output, height: -1, size: 15, no_input: true);
      if (waiting) ui.row (width: fill, gap: 4) {
        int typed = ui.input("stdin", input, placeholder: "Enter a line", width: fill);
        bool send = ui.button("Send", size: sm, variant: primary);
        bool eof = ui.button("EOF", size: sm);
        if (send || eof || (typed & CUI_SUBMITTED)) {
          ide_send(eof ? NULL : input.buffer);
          if (!eof) output.printf("%s\n", input.buffer);
          input.set("");
          waiting = false;
          status = "Running";
        }
      }
    }
  }
}

// A dedicated strip keeps the hit area outside both the editor and the live iframe.
typedef struct Divider {
  bool horizontal;
  cui_id id;
} Divider;

static void paint_divider(Ui ui, cui_rect area, void *user) {
  Divider *bar = user;
  float x = area.x + area.w / 2, y = area.y + area.h / 2;
  cui_rect line = bar.horizontal ? (cui_rect){area.x, y, area.w, 1}
                                 : (cui_rect){x, area.y, 1, area.h};
  cui_rect grip = bar.horizontal ? (cui_rect){x - 18, y - 2, 36, 4}
                                 : (cui_rect){x - 2, y - 18, 4, 36};
  ui.draw_rect(line, (cui_corners){0}, ui.color_of(border));
  cui_vec2 mouse = ui.mouse_pos();
  bool hot = ui.focused_id() == bar.id || (mouse.x >= area.x && mouse.x < area.x + area.w &&
             mouse.y >= area.y && mouse.y < area.y + area.h);
  ui.draw_rect(grip, (cui_corners){2,2,2,2},
               ui.color_of(hot ? CUI_COLOR_ACCENT : CUI_COLOR_TEXT_MUTED));
}

static float divider(Ui ui, String name, bool horizontal, float reset) {
  static cui_id dragging, clicked;
  static double when;
  static float last;
  cui_id id = ui.make_id(name);
  Divider bar = {horizontal, id};
  cui_canvas_result hit = ui.canvas_input(name,
    horizontal ? CUI_FILL : CUI_PX(8), horizontal ? CUI_PX(8) : CUI_FILL,
    paint_divider, &bar, sizeof bar);
  float pos = horizontal ? ui.mouse_pos().y : ui.mouse_pos().x;
  if (hit.pressed && ui.mouse_clicked(CUI_MOUSE_LEFT)) {
    dragging = id;
    last = pos;
  }

  if (hit.clicked) {
    if (clicked == id && ui.time() - when < .35) {
      clicked = dragging = 0;
      ui.request_redraw();
      return reset;
    }
    clicked = id;
    when = ui.time();
  }
  if (hit.hovered || dragging == id)
    ui.set_cursor(horizontal ? CUI_CURSOR_RESIZE_NS : CUI_CURSOR_RESIZE_EW);
  if (dragging == id) {
    if (!ui.mouse_down(CUI_MOUSE_LEFT)) dragging = 0;
    float delta = pos - last;
    last = pos;
    if (delta) ui.request_redraw();
    return delta;
  }
  if (ui.component_has_input(id)) {
    if (ui.key_pressed(CUI_KEY_HOME)) return reset;
    if (ui.key_pressed(horizontal ? CUI_KEY_UP : CUI_KEY_LEFT)) return -10;
    if (ui.key_pressed(horizontal ? CUI_KEY_DOWN : CUI_KEY_RIGHT)) return 10;
  }
  return 0;
}

enum { SIDEBAR = 202, OUTPUT_WIDTH = 538, OUTPUT_HEIGHT = 360, LOG_HEIGHT = 164 };
static float sidebar_width = SIDEBAR, app_width = OUTPUT_WIDTH;
static float app_height = OUTPUT_HEIGHT, log_height = LOG_HEIGHT;

static void source_pane(Ui ui, float height) {
  float size = panel ? fminf(log_height, height * .55f) : 46;
  ui.column (width: fill, height: fill) {
    edit(ui);
    if (panel) {
      float delta = divider(ui, "build-size", true, size - LOG_HEIGHT);
      if (delta) log_height = fmaxf(96, fminf(size - delta, height * .55f));
    }
    ui.column (width: fill, height: size) build_panel(ui);
  }
}

static void draw(Ui ui) {
  static bool classic = true;
  static bool first = true;
  if (first) {
    explorer = ui.viewport_size().x >= 680;
    first = false;
  }
  receive();
  run = ide_available() && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_ENTER);
  cui_vec2 view = ui.viewport_size();
  bool narrow = view.x < 940;
  if (ui.shortcut(CUI_MOD_PRIMARY | CUI_MOD_SHIFT, CUI_KEY_0)) {
    sidebar_width = SIDEBAR;
    app_width = OUTPUT_WIDTH;
    app_height = OUTPUT_HEIGHT;
    log_height = LOG_HEIGHT;
    explorer = panel = true;
    hide_output = false;
  }
  bool show = explorer && !expanded;
  if (classic != show) {
    classic = show;
    ide_sidebar(show);
  }
  float left = show ? fminf(sidebar_width, view.x * .32f) : 0;
  ui.row (width: fill, height: fill, bg: background) {
    if (expanded) result_pane(ui);
    else {
      if (show) {
        sidebar(ui, left);
        float delta = divider(ui, "sidebar-size", false, SIDEBAR - left);
        if (delta) sidebar_width = fmaxf(196, fminf(left + delta, view.x * .32f));
      }
      if (hide_output) {
        source_pane(ui, view.y);
        if (live) ide_place(0, 0, 0, 0, -1);
      } else if (narrow) {
        float size = fminf(app_height, view.y * .5f);
        ui.column (width: fill, height: fill) {
          source_pane(ui, view.y - size - 8);
          float delta = divider(ui, "stack-size", true, size - OUTPUT_HEIGHT);
          if (delta) app_height = fmaxf(110, fminf(size - delta, view.y * .5f));
          ui.column (height: size, width: fill) result_pane(ui);
        }
      } else {
        float maximum = view.x - left - 456;
        float size = fminf(app_width, maximum);
        source_pane(ui, view.y);
        float delta = divider(ui, "output-size", false, size - OUTPUT_WIDTH);
        if (delta) app_width = fmaxf(360, fminf(size - delta, maximum));
        ui.column (width: size, height: fill) result_pane(ui);
      }
    }
  }
  if (toggle_sidebar) {
    explorer = !explorer;
    toggle_sidebar = false;
    ui.request_redraw();
  }
  if (run) {
    if (live && !edited_since_run) stop();
    else play();
  }
  if (busy || jump) ui.request_redraw();
  else if (live) ui.request_wakeup(0.1f);
}

int main(int argc, char **argv) {
  // The web host supplies path/source pairs from the site's graphical catalog.
  count = CONSOLE_COUNT + (ide_available() ? (argc - 1) / 2 : 0);
  docs = xcalloc(count, sizeof *docs);
  for (int i = 0; i < CONSOLE_COUNT; i++) {
    docs[i] = samples[i];
    docs[i].original = docs[i].path.open("r").string_close();
  }
  for (int i = CONSOLE_COUNT, arg = 1; i < count; i++) {
    docs[i].path = argv[arg++];
    docs[i].name = String.new(strrchr(docs[i].path, '/') + 1);
    docs[i].original = argv[arg++];
  }
  for (int i = 0; i < count; i++)
    docs[i].source = TextField.of(docs[i].original, 65536);
  graphics_start = CONSOLE_COUNT;
  while (graphics_start < count && docs[graphics_start].path.startswith("examples/cbn/"))
    graphics_start++;
  if (graphics_start > CONSOLE_COUNT) selected = CONSOLE_COUNT;
  visits.push(selected);
  filter = TextField.of("", 128);
  for (int i = 0; i < count; i++) docs[i].shown = true;
  input = TextField.of("", 4096);
  cui_terminal_init(&logbook, history, sizeof history, entries, 512);
  cui_terminal_init(&output, transcript, sizeof transcript, rows, 8192);
  logbook.printf(ide_available() ? "Press Run to build the selected example.\n" :
                 "Open the browser version to compile and run.\n");
  if (argc == 3 && !strcmp(argv[1], "--shot")) {
    Offscreen screen = auto Offscreen.open(1280, 800);
    screen.ui().set_theme(CUI_THEME_DARK);
    screen.ui().set_accent(CUI_ACCENT_BLUE);
    for (int i = 0; i < 20; i++) {
      screen.begin();
      draw(screen.ui());
      screen.end();
    }
    screen.write_png(argv[2]);
    return 0;
  }
  App app = auto App.open(title: "x2c Playground", width: 1280, height: 800);
  app.follow_system_theme(false);
  app.ui().set_theme(CUI_THEME_DARK);
  app.ui().set_accent(CUI_ACCENT_BLUE);
  while (app.frame()) draw(app.ui());
  return 0;
}
