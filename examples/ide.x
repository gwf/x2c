import "x2cui" with App, Offscreen, TextField, Ui;
#include "ide/host.h"

// Each sample is an independent, single-source project.
typedef struct Document {
  String path, name;
  TextField source;
  bool opened, changed;
} Document;

static Document docs[] = {
  { "examples/foreach.x", "foreach.x" },
  { "examples/power/iterators.x", "iterators.x" },
  { "examples/power/match.x", "match.x" },
  { "examples/magic/fields.x", "fields.x" }
};
enum { COUNT = sizeof docs / sizeof docs[0] };
static int selected, line, column, problem, problem_column;
static bool edited_since_run;
static bool explorer = true, panel = true, busy, jump;
static String status = "Ready";
static cui_terminal_buffer logbook, output;
static char history[65536], transcript[1048576], message[1048577];
static cui_terminal_line entries[512], rows[8192];

static void stop(void) {
  ide_stop();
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
  ide_run(d.path, d.source.buffer);
}

// Matches compiler.mjs. Only a new launch replaces the previous output.
enum { STAGE = 1, OUTPUT, LAUNCH, EXITED, FAILED, LOCATION };

static void receive(void) {
  int event;
  while ((event = ide_poll(message, sizeof message))) {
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
      case EXITED:
        busy = false;
        status = "Finished";
        break;
      case FAILED:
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
  ui.column (width: 190, height: fill, bg: surface, pad: 12, gap: 6) {
    ui.text("EXPLORER", size: 11, color: text_secondary);
    ui.tree ("Basics", basics) files(ui, 0, 1);
    ui.tree ("Power", power) files(ui, 1, 3);
    ui.tree ("Magic", magic) files(ui, 3, COUNT);
  }
}

static void edit(Ui ui) {
  ui.column (width: fill, height: fill, gap: 4) {
    ui.row (gap: 2, align: center, width: fill) {
      for (int i = 0; i < COUNT; i++) if (docs[i].opened) ui.id (i) {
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

static void draw(Ui ui) {
  static float horizontal = 0.63f, vertical = 0.74f;
  receive();
  bool run = ide_available() && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_ENTER);
  bool narrow = ui.viewport_size().x < 940;
  ui.column (width: fill, height: fill, bg: background, gap: 6, pad: 8) {
    ui.row (width: fill, align: center, gap: 12) {
      ui.text("x2c", size: 20, font: medium, color: accent);
      ui.text("Playground", font: medium);
      ui.box (width: fill) ui.text(docs[selected].path, color: text_muted);
      if (ui.button("Restore", icon: rotate_ccw, variant: ghost, size: sm)) {
        docs[selected].source.set(docs[selected].path.open("r").string_close());
        docs[selected].changed = false;
        edited_since_run = true;
        problem = 0;
      }
      if (ui.button(busy ? "Stop" : "Run", variant: primary,
                    disabled: !ide_available(),
                    icon: busy ? CUI_ICON_SQUARE : CUI_ICON_PLAY)) run = true;
    }
    ui.row (width: fill, height: fill, gap: 6) {
      ui.column (gap: 8, justify: start, height: fill) {
        if (ui.icon_button(folder, tooltip: "Explorer")) explorer = !explorer;
        if (ui.icon_button(terminal, tooltip: "Build log")) panel = !panel;
      }
      if (explorer) sidebar(ui);
      ui.split ("output-split", horizontal, vertical: narrow, width: fill, height: fill,
                min_first: 190, min_second: 110) {
        if (panel) {
          ui.split ("build-split", vertical, vertical: true, width: fill, height: fill) {
            edit(ui);
            ui.split_next();
            build_panel(ui);
          }
        } else edit(ui);
        ui.split_next();
        ui.column (width: fill, height: fill, gap: 8) {
          ui.text("OUTPUT", size: 11, color: text_secondary);
          ui.terminal("output", output, height: -1, size: 15, no_input: true);
        }
      }
    }
    ui.row (width: fill, bg: accent_subtle, pad: 5, gap: 16) {
      ui.box (width: fill)
        ui.text(edited_since_run && status == "Finished" ?
                "Edited since last run" : status, size: 12);
      ui.textf("Ln %d, Col %d", line, column);
      ui.text("x2c");
    }
  }
  if (run) play();
  if (busy || jump) ui.request_redraw();
}

int main(int argc, char **argv) {
  for (int i = 0; i < COUNT; i++)
    docs[i].source = TextField.of(docs[i].path.open("r").string_close(), 65536);
  docs[0].opened = true;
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
