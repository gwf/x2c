import "x2cui" with App, Offscreen, TextField, Ui;
#include "ide/host.h"

// Each sample is an independent, single-source project.
typedef struct Document {
  String path, name, original;
  TextField source;
  bool opened, changed;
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
static bool live, expanded, waiting, footer;
static TextField input;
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
  docs[index].opened = true;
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
  status = "Building";
  cui_terminal_clear(&logbook);
  logbook.printf("Run %s\n", d.path);
  ide_run(d.path, d.source.buffer, selected >= CONSOLE_COUNT);
}

// Matches compiler.mjs. Only a new launch replaces the previous output.
enum { STAGE = 1, OUTPUT, LAUNCH, EXITED, FAILED, LOCATION, READY, CLOSED, INPUT, TOGGLE_SIZE, FOOTER_READY };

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
      case LAUNCH:
        cui_terminal_clear(&output);
        status = "Running";
        break;
      case READY:
      case FOOTER_READY:
        footer = event == FOOTER_READY;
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

static void files(Ui ui, int first, int end) {
  for (int i = first; i < end; i++) {
    ui.tree (docs[i].name, NULL, leaf: true, selected: selected == i, icon: code) {}
    if (ui.tree_clicked()) choose(i);
  }
}

static void sidebar(Ui ui) {
  static bool basics = true, power = true, magic = true;
  static bool terminal = true, nature = true, graphics = true;
  ui.column (width: 190, height: fill, bg: surface, pad: 12, gap: 6) {
    ui.text("EXPLORER", size: 11, color: text_secondary);
    ui.scroll (id: "projects", height: fill, width: fill, gap: 6) {
      if (graphics_start > CONSOLE_COUNT)
        ui.tree ("Beauty of Nature", nature) files(ui, CONSOLE_COUNT, graphics_start);
      ui.tree ("Basics", basics) files(ui, 0, 1);
      ui.tree ("Power", power) files(ui, 1, 3);
      ui.tree ("Magic", magic) files(ui, 3, 4);
      ui.tree ("Terminal", terminal) files(ui, 4, CONSOLE_COUNT);
      if (count > graphics_start)
        ui.tree ("Graphics", graphics) files(ui, graphics_start, count);
    }
  }
}

static void edit(Ui ui) {
  ui.column (width: fill, height: fill, gap: 4) {
    ui.row (gap: 2, wrap: true, align: center, width: fill) {
      for (int i = 0; i < count; i++) if (docs[i].opened) ui.id (i) {
        if (ui.button(docs[i].name, size: sm, variant: i == selected ?
                      CUI_BUTTON_SECONDARY : CUI_BUTTON_GHOST)) choose(i);
        if (docs[i].changed) ui.text("*", color: accent);
      }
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
      docs[selected].changed = true;
      problem = 0;
    }
    if (result.refused) status = "Edit exceeds file capacity";
  }
}

static void build_panel(Ui ui) {
  ui.column (width: fill, height: fill, gap: 4) {
    ui.row (align: center, gap: 12) {
      ui.text("BUILD", size: 11, color: text_secondary);
      if (problem && ui.button(%"Go to line $problem", size: sm))
        jump = true;
    }
    ui.terminal("build", logbook, height: -1, size: 13, no_input: true);
  }
}

static void result_pane(Ui ui) {
  ui.column (width: fill, height: fill, gap: 8) {
    if (live) {
      ui.row (width: fill, align: center) {
        ui.box (width: fill) ui.text("OUTPUT", size: 11, color: text_secondary);
        if (ui.button("Install", size: sm)) ide_host();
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
      ui.text("OUTPUT", size: 11, color: text_secondary);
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

static void navigation(Ui ui) {
  ui.column (gap: 8, justify: start, height: fill) {
    if (ui.icon_button(folder, tooltip: "Explorer")) explorer = !explorer;
    if (ui.icon_button(terminal, tooltip: "Build log")) panel = !panel;
  }
  if (explorer) sidebar(ui);
}

static void workspace(Ui ui, bool compact) {
  static float vertical = 0.74f;
  if (panel) {
    ui.split ("build-split", vertical, vertical: true, width: fill, height: fill,
              min_first: compact ? 68 : 120, min_second: compact ? 54 : 120) {
      edit(ui);
      ui.split_next();
      build_panel(ui);
    }
  } else edit(ui);
}

static void draw(Ui ui) {
  static float horizontal = 0.63f;
  receive();
  bool run = ide_available() && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_ENTER);
  cui_vec2 view = ui.viewport_size();
  bool simulation = live && footer;
  bool landscape = simulation && view.y < 580 && view.x >= 580;
  bool narrow = view.x < 940 && !landscape;
  ui.column (width: fill, height: fill, bg: background, gap: 6, pad: 8) {
    ui.row (width: fill, align: center, gap: 12) {
      ui.text("x2c", size: 20, font: medium, color: accent);
      ui.text("Playground", font: medium);
      ui.box (width: fill) ui.text(docs[selected].path, color: text_muted);
      if (ui.button("Restore", icon: rotate_ccw, variant: ghost, size: sm)) {
        docs[selected].source.set(docs[selected].original);
        docs[selected].changed = false;
        edited_since_run = true;
        problem = 0;
      }
      if (live && !busy && ui.button("Stop", icon: square, variant: ghost)) stop();
      if (ui.button(busy ? "Stop" : "Run", variant: primary,
                    disabled: !ide_available(),
                    icon: busy ? CUI_ICON_SQUARE : CUI_ICON_PLAY)) run = true;
    }
    if (expanded) result_pane(ui);
    else ui.row (width: fill, height: fill, gap: 6) {
      // On small screens keep the explorer beside the editor.
      // The simulation needs the full width below them.
      bool stacked = narrow && simulation;
      bool beside_editor = stacked || landscape;
      if (!beside_editor) navigation(ui);
      ui.split ("output-split", horizontal, vertical: narrow, width: fill, height: fill,
                min_first: stacked ? 100 : 190, min_second: stacked ? 278 : simulation ? 320 : 110) {
        if (beside_editor) ui.row (width: fill, height: fill, gap: 6) {
          navigation(ui);
          workspace(ui, stacked);
        }
        else workspace(ui, false);
        ui.split_next();
        result_pane(ui);
      }
    }
    ui.row (width: fill, bg: accent_subtle, pad: 5, gap: 16) {
      ui.box (width: fill)
        ui.text(edited_since_run && (status == "Finished" || status == "Running") ?
                "Edited since last run" : status, size: 12);
      ui.textf("Ln %d, Col %d", line, column);
      ui.text("x2c");
    }
  }
  if (run) play();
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
    docs[i].name = strrchr(docs[i].path, '/') + 1;
    docs[i].original = argv[arg++];
  }
  for (int i = 0; i < count; i++)
    docs[i].source = TextField.of(docs[i].original, 65536);
  graphics_start = CONSOLE_COUNT;
  while (graphics_start < count && docs[graphics_start].path.startswith("examples/cbn/"))
    graphics_start++;
  if (graphics_start > CONSOLE_COUNT) selected = CONSOLE_COUNT;
  docs[selected].opened = true;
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
