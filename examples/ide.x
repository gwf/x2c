import "x2cui" with App, AppMenu, Offscreen, TextField, Ui;
#include "ide/host.h"
#include <ctype.h>
#include <strings.h>

// Each sample is an independent, single-source project.
typedef struct Document {
  String path, name, original;
  TextField source;
  bool shown, changed, unsaved;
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
static int count, graphics_start, local_start;
static bool creating, saved_run;
static String create_app(String name);
static void new_app(void) {
  creating = true;
  ide_name(true, NULL);
}
static bool live, expanded, waiting, footer;
static TextField input, filter;
static Array visits = [];
static int visit;
static bool reveal, toggle_sidebar, hide_output;
static String timing = "";
static int selected, line, column;
static Block problems;
static int target_line, target_column;
static cui_diagnostic *problem_at(int i) => &((cui_diagnostic *)problems.bytes)[i];
static bool show_problems, jump;
enum { SOURCE, GENERATED_C, HEADER };
static int view_kind, loaded;
static String generated_c, generated_h;
static TextField generated;
static bool outdated, hide_numbers, reset_layout;
static int tab_width = 4;
static cui_code_editor_result caret;
static TextField query, replacement, line_number;
enum { CLOSED_BAR, FIND, REPLACE, GO };
enum { CODE_VIEW, OUTPUT_VIEW, BUILD_VIEW };
static int bar, page;
static bool editing, replace_pending;
static int match_start, match_end;

static void change_view(int kind) {
  page = CODE_VIEW;
  match_end = 0;
  replace_pending = false;
  view_kind = kind;
  caret = (cui_code_editor_result){};
  bar = CLOSED_BAR;
  jump = false;
}

static int revision, attempt, launched;
static bool building, console_running, terminal_result, previous;
static bool short_panel, explorer = true, drawer, panel = true;
static String status = "Ready";
static cui_terminal_buffer output;
static cui_log_buffer logbook;
static char history[65536], transcript[1048576], message[1048577];
static cui_log_line entries[512];
static cui_terminal_line rows[8192];

static void stop(void) {
  ide_stop();
  waiting = false;
  input.set("");
  live = expanded = false;
  if (!terminal_result) previous = false;
  building = console_running = false;
  logbook.append(CUI_LOG_INFO, "Stopped");
  status = "Stopped";
}

static void choose(int index) {
  drawer = false;
  page = CODE_VIEW;
  if (selected == index) return;
  stop();
  ide_forget();
  generated_c = generated_h = NULL;
  if (generated.capacity > 1) {
    generated.buffer = xrealloc(generated.buffer, 1);
    generated.capacity = 1;
    generated.buffer[0] = 0;
  }
  loaded = SOURCE;
  change_view(SOURCE);
  revision++;
  attempt = launched = 0;
  selected = index;
  if (!docs[index].shown) {
    filter.set("");
    for (int i = 0; i < count; i++) docs[i].shown = true;
  }
  reveal = true;
  cui_terminal_clear(&output);
  cui_log_clear(&logbook);
  status = "Ready";
  problems.clear();
  jump = terminal_result = previous = false;
}

static void compare_output(void) {
  previous = (live || terminal_result) && !ide_matches(docs[selected].source.buffer, false);
}

static void cancel(void) {
  ide_cancel();
  building = false;
  status = "Cancelled";
  logbook.append(CUI_LOG_INFO, live ? "Cancelled. Running app kept." : "Cancelled");
}

static void play(bool saved) {
  Document d = docs[selected];
  attempt++;
  building = true;
  problems.clear();
  hide_output = false;
  if (saved) page = OUTPUT_VIEW;
  timing = "";
  status = "Building";
  cui_log_clear(&logbook);
  logbook.append(CUI_LOG_INFO, "Run %s", d.path);
  ide_run(d.path, d.source.buffer, selected >= CONSOLE_COUNT, saved);
}

// Matches compiler.mjs. Only a new launch replaces the previous output.
enum { STAGE = 1, OUTPUT, LAUNCH, EXITED, FAILED, LOCATION, READY, CLOSED, INPUT, TOGGLE_SIZE, FOOTER_READY, PHASE, TRANSLATED, APP_NAME };

static void diagnostic(void) {
  (String file, String row, String col, String kind, String text) = String.new(message).split("\n");
  cui_diagnostic issue = {
    .file = file, .line = atoi(row), .column = atoi(col),
    .message = text, .severity = kind == "warning" ? CUI_SEVERITY_WARNING :
      kind == "note" ? CUI_SEVERITY_INFO : CUI_SEVERITY_ERROR
  };
  problems.append(&issue, 1);
  show_problems = true;
}

static void go_to_problem(int index);

static void receive(bool single) {
  bool stale = false;
  int event;
  while ((event = ide_poll(message, sizeof message))) {
    if (event == APP_NAME) {
      String error = message[0] ? create_app(String.new(message).lower()) : "";
      creating = error.len() != 0;
      ide_name(creating, error);
      continue;
    }
    if (event == TRANSLATED) {
      generated_c = %"$(String.new(message)).c";
      generated_h = %"$(String.new(message)).h";
      loaded = SOURCE;
      outdated = !ide_current(docs[selected].source.buffer);
      continue;
    }
    if (event == PHASE) {
      status = String.new(message);
      continue;
    }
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
      if (stale) continue;
      diagnostic();
      if (single && page == BUILD_VIEW && problems.length)
        go_to_problem((int)problems.length - 1);
      continue;
    }
    foreach (String row in String.new(message).split("\n")) {
      if (row.len())
        cui_log_append_text(&logbook, event == FAILED ? CUI_LOG_ERROR : CUI_LOG_INFO, 0, row, -1);
    }
    switch (event) {
      case STAGE:
        if (!strncmp(message, "Built in ", 9) || !strcmp(message, "Reused executable"))
          timing = String.new(message);
        break;
      case LAUNCH:
      case READY:
      case FOOTER_READY:
        building = false;
        footer = event == FOOTER_READY;
        live = event != LAUNCH;
        console_running = terminal_result = !live;
        launched = attempt;
        if (console_running) cui_terminal_clear(&output);
        compare_output();
        if (!previous) page = OUTPUT_VIEW;
        status = "Running";
        break;
      case CLOSED:
        live = expanded = previous = false;
        if (!building) status = "Closed";
        break;
      case EXITED:
        console_running = false;
        status = "Finished";
        break;
      case FAILED:
        stale = !ide_matches(docs[selected].source.buffer, true);
        building = console_running = waiting = false;
        status = stale ? "Earlier build failed" : "Failed";
        if (stale) {
          logbook.append(CUI_LOG_INFO, "Build failed for an earlier draft");
        } else {
          page = BUILD_VIEW;
          expanded = false;
          short_panel = panel = true;
        }
        if (live) logbook.append(CUI_LOG_INFO, "Previous build still running");
        break;
    }
  }
}

static void navigate(Ui ui, bool visible, bool filtering) {
  if (ui.toolbar_button(panel_left,
                     tooltip: visible ? "Hide sidebar" : "Show sidebar"))
    toggle_sidebar = true;
  if (filtering) return;
  bool back = visit > 0, forward = visit + 1 < visits.len();
  if (ui.toolbar_button(arrow_left, disabled: !back,
                     tooltip: back ? docs[(int)visits[visit - 1]].name : "Back"))
    choose(visits[--visit]);
  if (ui.toolbar_button(arrow_right, disabled: !forward,
                     tooltip: forward ? docs[(int)visits[visit + 1]].name : "Forward"))
    choose(visits[++visit]);
}

static void open_file(int index) {
  drawer = false;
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

static void files(Ui ui, Group group, cui_rect *row) {
  for (int i = group.first; i < group.end; i++) {
    if (!docs[i].shown) continue;
    ui.tree (docs[i].name, NULL, leaf: true, selected: selected == i, icon: code) {}
    if (ui.tree_clicked()) open_file(i);
    if (i == selected) *row = ui.last_rect();
  }
}

static void sidebar(Ui ui, float width) {
  ui.column (width: width, height: fill, bg: surface) {
    int action;
    bool clear;
    ui.toolbar ("files") {
      bool focused = ui.focused_id() == ui.make_id("filter");
      clear = focused && ui.key_pressed(CUI_KEY_ESCAPE);
      navigate(ui, true, focused && width < 280);
      cui_theme *theme = ui.theme_get();
      cui_color edge = theme.colors[CUI_TOKEN_BORDER_STRONG];
      defer theme.colors[CUI_TOKEN_BORDER_STRONG] = edge;
      theme.colors[CUI_TOKEN_BORDER_STRONG] = theme.colors[CUI_TOKEN_BORDER];
      action = ui.search("filter", filter, placeholder: "Filter", size: sm, width: fill);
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
    if (local_start > CONSOLE_COUNT) ui.toolbar ("local-tools") {
      if (ui.toolbar_button(plus, label: "New app")) new_app();
      ui.spacer();
      if (ui.toolbar_button(download, label: "Offline")) ide_offline();
    }
    static bool folded[7];
    Group groups[] = {
      {"My apps", local_start, count},
      {width >= 320 ? "The Computational Beauty of Nature###cbn" : "CBN###cbn",
       CONSOLE_COUNT, graphics_start},
      {"Basics", 0, 1}, {"Power", 1, 3}, {"Magic", 3, 4},
      {"Terminal", 4, CONSOLE_COUNT}, {"Graphics", graphics_start, local_start}
    };
    static bool position;
    cui_rect row = {};
    ui.scroll (id: "projects", height: fill, width: fill, pad: 7)
    ui.column (id: "file-list", width: fill, gap: 3) {
      bool found = false;
      for (int i = 0; i < 7; i++) {
        Group group = groups[i];
        int first = group.first;
        while (first < group.end && !docs[first].shown) first++;
        if (first == group.end) continue;
        if (!found && (action & CUI_SUBMITTED)) open_file(first);
        found = true;
        if (reveal && selected >= group.first && selected < group.end)
          folded[i] = false;
        group.open = !folded[i] || !filter.empty();
        ui.tree (group.title, group.open) files(ui, group, &row);
        if (filter.empty()) folded[i] = !group.open;
      }
      if (!found) ui.text("No matching files", size: 13, color: text_secondary);
    }
    // CUI reports last frame's geometry. Wait for the group to unfold.
    if (position && row.h > 0) {
      cui_rect view = ui.get_rect(ui.make_id("projects"));
      cui_rect list = ui.get_rect(ui.make_id("file-list"));
      if (row.y < view.y || row.y + row.h > view.y + view.h)
        ui.scroll_to("projects", row.y - list.y - (view.h - row.h) / 2);
    }
    position = reveal || ((action & CUI_CHANGED) && filter.empty());
    if (position) ui.request_redraw();
    reveal = false;
  }
}

static bool run, halt;
static void execution(Ui ui, bool compact) {
  bool narrow = compact || ui.viewport_size().x < 390;
  if (building) {
    if (ui.viewport_size().x < 360) {
      if (ui.toolbar_button(CUI_ICON_X, tooltip: "Cancel build")) run = true;
    } else if (ui.button("Cancel", size: sm, variant: ghost, icon: narrow ? NULL : CUI_ICON_X,
                         width: narrow ? 64 : 84)) run = true;
  } else if (console_running || (live && !previous)) {
    if (ui.toolbar_button(narrow ? NULL : CUI_ICON_SQUARE, label: "Stop")) halt = true;
  } else if (ui.toolbar_primary(narrow ? NULL : CUI_ICON_PLAY,
                                label: status == "Failed" && !problems.length ? "Retry" :
                                       previous && !compact ? "Run changes" : "Run",
                                disabled: !ide_available())) run = true;
}

static void draft_changed(void) {
  revision++;
  if (status == "Failed") status = "Earlier build failed";
  Document d = docs[selected];
  if (generated_c) outdated = !ide_current(d.source.buffer);
  if (selected >= local_start) {
    docs[selected].unsaved = !ide_save(d.path, d.source.buffer, false);
  } else docs[selected].changed = strcmp(d.source.buffer, d.original) != 0;
  compare_output();
  problems.clear();
}

static void restore(Ui ui, bool single) {
  Document d = docs[selected];
  if (!d.changed) return;
  if (single ? ui.icon_button(rotate_ccw, size: sm, variant: ghost, tooltip: "Restore original") :
               ui.toolbar_button(rotate_ccw, tooltip: "Restore original")) {
    d.source.set(d.original);
    draft_changed();
  }
}

enum { DEFAULT_FONT_SIZE = 15 };
static int font_size = DEFAULT_FONT_SIZE;

static void font_control(Ui ui) {
  ui.row (gap: 0, align: center) {
    if (ui.icon_button(minus, variant: ghost, size: sm, disabled: font_size <= 10,
                       tooltip: "Decrease editor font size")) font_size--;
    if (ui.button(%"$font_size###font-size", variant: ghost, size: sm,
                  tooltip: "Reset editor font size to 15 px") ||
        ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_0)) font_size = DEFAULT_FONT_SIZE;
    if (ui.icon_button(plus, variant: ghost, size: sm, disabled: font_size >= 32,
                       tooltip: "Increase editor font size")) font_size++;
  }
}

static bool exact_case, whole_word, opening, refocus, shortcuts, run_key, mac;
static int search_session;
static cui_key_combo edit_command;

static void press_key(Ui ui, cui_key key, int mods) {
  ui.input_key(key, true, mods);
  ui.input_key(key, false, 0);
}

static void open_bar(int mode) {
  page = CODE_VIEW;
  bar = mode;
  opening = true;
  search_session++;
}

// Route only editor shortcuts. Leave the guest, filter and terminal alone.
static bool editor_key(Ui ui, const cui_input_event *event, void *user) {
  if (!editing || shortcuts || event.kind != CUI_INPUT_KEY || !event.down) return false;
  // A browser edit command can arrive and release its modifier between frames.
  int primary = event.mods & ~CUI_MOD_SHIFT;
  if (ide_available() && (primary == CUI_MOD_CTRL || primary == CUI_MOD_SUPER) &&
      (event.key == CUI_KEY_0 || event.key == CUI_KEY_PERIOD ||
       event.key == CUI_KEY_A || event.key == CUI_KEY_Z || event.key == CUI_KEY_Y ||
       event.key == CUI_KEY_C || event.key == CUI_KEY_X || event.key == CUI_KEY_V)) {
    edit_command.key = event.key;
    edit_command.mods = CUI_MOD_PRIMARY | (event.mods & CUI_MOD_SHIFT);
    return true;
  }
  if (event.mods == (CUI_MOD_SUPER | CUI_MOD_ALT) && event.key == CUI_KEY_F && !view_kind)
    open_bar(REPLACE);
  else if (event.mods != CUI_MOD_CTRL && event.mods != CUI_MOD_SUPER) return false;
  else if (event.key == CUI_KEY_ENTER) run_key = true;
  else if (event.key == CUI_KEY_F) open_bar(FIND);
  else if (event.key == CUI_KEY_G) open_bar(GO);
  else if (event.key == CUI_KEY_H && !view_kind && event.mods == CUI_MOD_CTRL) open_bar(REPLACE);
  else return false;
  return true;
}

static void editor_menu(Ui ui, float width) {
  String name = view_kind == SOURCE ? docs[selected].name : view_kind == HEADER ? generated_h : generated_c;
  ui.box (width: fill, clip: true) {
    if (ui.button(name, variant: ghost, size: sm, icon: width < 410 ? NULL : view_kind ? CUI_ICON_LOCK : CUI_ICON_CODE,
                  icon_right: chevron_down, tooltip: ui.popover_is_open("editor-menu") ? NULL : "Files and editor commands"))
      ui.popover_toggle("editor-menu");
    ui.popover ("editor-menu", placement: bottom_start, width: 232, pad: 5)
    ui.scroll (id: "commands", width: fill, height: fminf(ui.viewport_size().y - 60, (generated_c ? 338 : 302) + (local_start > CONSOLE_COUNT ? 90 : 0) + (live ? 32 : 0)))
    ui.column (width: fill, gap: 0) {
      if (local_start > CONSOLE_COUNT) {
        if (ui.menu_item("New app", icon: plus)) new_app();
        if (ui.menu_item("Offline tools", icon: download)) ide_offline();
        if (selected >= local_start && ui.menu_item("Run last build", icon: CUI_ICON_PLAY, disabled: building))
          saved_run = true;
        ui.menu_separator();
      }
      if (ui.menu_item(docs[selected].name, icon: code, checked: view_kind == SOURCE)) change_view(SOURCE);
      if (generated_c) {
        if (ui.menu_item(generated_c, icon: lock, checked: view_kind == GENERATED_C)) change_view(GENERATED_C);
        if (ui.menu_item(generated_h, icon: lock, checked: view_kind == HEADER)) change_view(HEADER);
      } else ui.menu_label("Run to generate C and header");
      if (live && ui.menu_item(previous ? "Install running build" : "Install", icon: download))
        ide_host(previous, status == "Failed");
      ui.menu_separator();
      if (ui.menu_item("Find", icon: search, shortcut: mac ? "Cmd+F" : "Ctrl+F")) open_bar(FIND);
      if (ui.menu_item("Replace", icon: pencil, shortcut: mac ? "Cmd+Opt+F" : "Ctrl+H", disabled: view_kind != SOURCE))
        open_bar(REPLACE);
      if (ui.menu_item("Go to line", icon: hash, shortcut: mac ? "Cmd+G" : "Ctrl+G")) open_bar(GO);
      ui.menu_separator();
      if (ui.menu_item("Line numbers", icon: list, checked: !hide_numbers)) hide_numbers = !hide_numbers;
      if (ui.menu_item(%"Tab width: $tab_width spaces", icon: align_left))
        tab_width = tab_width == 4 ? 2 : 4;
      if (ui.menu_item("Reset layout", icon: rotate_ccw)) reset_layout = true;
      if (ui.menu_item("Keyboard shortcuts", icon: keyboard)) shortcuts = true;
    }
  }
  if (width >= 470 && ui.toolbar_button(search, tooltip: bar ? NULL : "Find in file")) open_bar(FIND);
}

static void binding(Ui ui, String command, String keys) {
  ui.row (width: fill, align: center) {
    ui.text(command, size: 13);
    ui.spacer();
    ui.text(keys, size: 12, color: text_secondary);
  }
}

static String create_app(String name) {
  if (!isalpha(name[0])) return "Start with a letter.";
  for (int i = 1; i < name.len(); i++)
    if (!isalnum(name[i]) && name[i] != '_') return "Use letters, digits and underscores.";
  String file = %"$(name).x";
  for (int i = 0; i < count; i++)
    if (docs[i].name.lower() == file) return "That filename is already in use.";
  String path = %"local/$file";
  String source = %"import \"x2cui\" with App, Ui;

int main(void) {
  App app = auto App.open(title: \"$name\", width: 360, height: 480);
  int count = 0;
  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (pad: 16, gap: 12) {
      ui.heading(\"Hello, $name!\", 2);
      if (ui.button(\"Add one\", variant: primary))
        count++;
      ui.text(%\"Count: $$count\");
    }
  }
  return 0;
}
";
  if (!ide_save(path, source, true)) return "Name already saved or storage unavailable.";
  docs = xrealloc(docs, (count + 1) * sizeof *docs);
  docs[count] = (Document){path, file, source, TextField.of(source, 65536)};
  count++;
  open_file(count - 1);
  return "";
}

static void keyboard_help(Ui ui) {
  ui.dialog ("Keyboard shortcuts", shortcuts, width: 310) {
    ui.scroll (id: "bindings", width: fill, height: fminf(190, ui.viewport_size().y - 144))
    ui.column (width: fill, gap: 10) {
      binding(ui, "Run / stop", mac ? "Cmd+Enter / Cmd+." : "Ctrl+Enter / Ctrl+.");
      binding(ui, "Find", mac ? "Cmd+F" : "Ctrl+F");
      binding(ui, "Replace", mac ? "Cmd+Opt+F" : "Ctrl+H");
      binding(ui, "Go to line", mac ? "Cmd+G" : "Ctrl+G");
      binding(ui, "Next / previous", "Enter / Shift+Enter");
      binding(ui, "Undo / redo", mac ? "Cmd+Z / Cmd+Shift+Z" : "Ctrl+Z / Ctrl+Shift+Z");
      binding(ui, "Indent / outdent", "Tab / Shift+Tab");
    }
    ui.dialog_footer () {
      if (ui.button("Done", size: sm)) shortcuts = false;
    }
  }
}

static bool word_byte(unsigned char c) => isalnum(c) || c == '_' || c >= 128;

static void editor_tools(Ui ui, String id, TextField field) {
  if (!bar) return;
  int a = caret.anchor < caret.cursor ? caret.anchor : caret.cursor;
  int b = caret.anchor > caret.cursor ? caret.anchor : caret.cursor;
  if (opening && !refocus && bar != GO && b > a && b - a < (int)query.capacity &&
      b <= (int)strlen(field.buffer) && !memchr(field.buffer + a, '\n', b - a)) {
    memcpy(query.buffer, field.buffer + a, b - a);
    query.buffer[b - a] = 0;
  }
  bool close = ui.key_pressed(CUI_KEY_ESCAPE);
  bool next = false, prev = false, apply = false;
  int total = 0, index = 0, first = -1, last = -1, before = -1, after = -1;
  ui.row (width: fill, height: 36, pad_x: 2, gap: 0, align: center, bg: surface_muted) {
    if (bar == GO) {
      if (opening) line_number.set("");
      int flags = ui.input(%"line-$search_session", line_number, placeholder: "Line number", size: sm, autofocus: true, width: fill);
      int lines = 1;
      for (const char *p = field.buffer; *p; p++) if (*p == '\n') lines++;
      char *end;
      long n = strtol(line_number.buffer, &end, 10);
      bool valid = n >= 1 && n <= lines && !*end && isdigit((unsigned char)line_number.buffer[0]);
      ui.box (pad_x: 6) {
        if (valid || line_number.empty()) ui.text(%"1-$lines", size: 12, color: text_secondary);
        else ui.text(%"1-$lines", size: 12, color: danger);
      }
      if (ui.button("Go", size: sm, variant: ghost, disabled: !valid) || (valid && (flags & CUI_SUBMITTED))) {
        target_line = n;
        target_column = 1;
        jump = true;
        bar = CLOSED_BAR;
      }
    } else {
      if (!view_kind && ui.icon_button(bar == REPLACE ? CUI_ICON_CHEVRON_DOWN : CUI_ICON_CHEVRON_RIGHT,
                                      variant: ghost, size: sm, tooltip: "Toggle replace"))
        bar = bar == REPLACE ? FIND : REPLACE;
      // Select the prefilled query so the first keystroke replaces it.
      if (opening && !query.empty()) press_key(ui, CUI_KEY_A, CUI_MOD_PRIMARY);
      int flags = ui.search(%"find-$search_session", query, placeholder: "Find", size: sm, autofocus: true, width: fill);
      if (ui.button("Aa", size: sm, variant: ghost, selected: exact_case, tooltip: "Match case"))
        exact_case = !exact_case;
      if (ui.button("ab", size: sm, variant: ghost, selected: whole_word, tooltip: "Whole word"))
        whole_word = !whole_word;
      const char *text = field.buffer;
      int n = strlen(text), m = strlen(query.buffer);
      for (int i = 0; m && i <= n - m; i++) {
        if (whole_word && ((i && word_byte(text[i - 1])) || word_byte(text[i + m]))) continue;
        if (exact_case ? strncmp(text + i, query.buffer, m) : strncasecmp(text + i, query.buffer, m)) continue;
        total++;
        if (first < 0) first = i;
        if (i < a) before = i;
        if (i == a && b == a + m) index = total;
        if (i >= b && after < 0) after = i;
        last = i;
        i += m - 1;
      }
      if (query.empty()) ui.box (width: 24) {}
      else if (!total) ui.text("None", size: 12, color: text_secondary);
      else ui.text(index ? %"$index/$total" : %"$total", size: 12, nowrap: true);
      prev = ui.icon_button(chevron_up, size: sm, variant: ghost, disabled: !total, tooltip: "Previous");
      next = ui.icon_button(chevron_down, size: sm, variant: ghost, disabled: !total, tooltip: "Next");
      if (flags & CUI_SUBMITTED) {
        if (ui.key_mods() & CUI_MOD_SHIFT) prev = true;
        else next = true;
      }
    }
    if (ui.icon_button(CUI_ICON_X, size: sm, variant: ghost, tooltip: "Close")) close = true;
  }
  opening = refocus = false;
  if (bar == REPLACE) ui.row (width: fill, height: 36, gap: 4, pad_x: 6, align: center, bg: surface_muted) {
    int flags = ui.input("replacement", replacement, placeholder: "Replace with", size: sm, width: fill);
    apply = ui.button("Replace", size: sm, variant: ghost, disabled: !total) || (flags & CUI_SUBMITTED);
  }
  if (close) {
    bar = CLOSED_BAR;
    ui.code_editor_select(id, caret.anchor, caret.cursor);
  } else if (total && (next || prev || apply)) {
    int pos = prev ? (before < 0 ? last : before) : (after < 0 ? first : after);
    if (apply && index) pos = a;
    match_start = pos;
    match_end = pos + strlen(query.buffer);
    replace_pending = apply;
    ui.request_redraw();
  }
}

static void edit(Ui ui, float width, bool sidebar_visible, bool single) {
  bool compact = !sidebar_visible && width < 480;
  ui.column (width: fill, height: fill) {
    ui.toolbar ("source") {
      if (!sidebar_visible) {
        navigate(ui, false, false);
        if (!compact) ui.toolbar_separator();
      }
      editor_menu(ui, width);
      if (!single) restore(ui, false);
      font_control(ui);
      if (!compact) ui.toolbar_separator();
      if (!single && hide_output && ui.toolbar_button(chevron_left, tooltip: "Show output"))
        hide_output = false;
      execution(ui, compact);
    }
    Document d = docs[selected];
    if (d.unsaved) ui.row (width: fill, height: 32, align: center, pad_x: 8, gap: 6, bg: surface_muted) {
      ui.icon(circle_alert, 14, text_secondary);
      ui.text("Draft not saved on this device", size: 13);
      if (ui.button("Retry", size: sm, variant: ghost))
        docs[selected].unsaved = !ide_save(d.path, d.source.buffer, false);
    }
    String id = view_kind == SOURCE ? d.path : view_kind == HEADER ? generated_h : generated_c;
    TextField field = d.source;
    bool back = false;
    if (view_kind != SOURCE) {
      if (loaded != view_kind) {
        int size = ide_generated(view_kind == HEADER, NULL, 0);
        generated.buffer = xrealloc(generated.buffer, size);
        generated.capacity = size;
        ide_generated(view_kind == HEADER, generated.buffer, size);
        loaded = view_kind;
      }
      field = generated;
      ui.row (width: fill, height: 26, align: center, pad_x: 8, gap: 6, bg: surface_muted) {
        ui.icon(lock, 14, text_secondary);
        ui.text(outdated ? "Previous translation" : "Read-only", size: 12);
        ui.spacer();
        back = ui.button("Back to source", size: sm, variant: ghost);
      }
    }
    // CUI uses the last frame's editor geometry to reveal the selection.
    static float viewport_height;
    static bool reveal_caret;
    float height = ui.viewport_size().y;
    if (reveal_caret && caret.focused && !jump && !bar)
      ui.code_editor_select(id, caret.anchor, caret.cursor);
    reveal_caret = height < viewport_height && caret.focused;
    viewport_height = height;
    if (reveal_caret) ui.request_redraw();
    if (jump) {
      ui.code_editor_goto(id, target_line, target_column);
      jump = false;
    }
    // Let CUI finish the input field's Enter before focusing the editor.
    // Apply one ordinary editor edit so Undo restores the whole match.
    int end = match_end, start = match_start;
    bool apply = replace_pending;
    match_end = 0;
    replace_pending = false;
    editor_tools(ui, id, field);
    if (end) {
      ui.code_editor_select(id, start, end);
      if (!apply) {
        // Selection gives the editor focus. Return it to Find on the next frame.
        refocus = true;
        open_bar(bar);
        ui.request_redraw();
      } else if (field == d.source) {
        if (replacement.empty()) press_key(ui, CUI_KEY_DELETE, 0);
        else ui.input_text(replacement.buffer);
      }
    }
    cui_theme *theme = ui.theme_get();
    float radius = theme.radius_control;
    defer theme.radius_control = radius;
    theme.radius_control = 0;
    cui_code_editor_result result = ui.code_editor(
      id, field, lang: "c", height: -1, size: font_size, tab_size: tab_width,
      read_only: field != d.source, no_line_numbers: hide_numbers);
    editing = result.focused || (bar && (ui.focused_id() == ui.make_id(%"find-$search_session") ||
              ui.focused_id() == ui.make_id(%"line-$search_session") || ui.focused_id() == ui.make_id("replacement")));
    caret = result;
    line = result.line;
    column = result.column;
    if (result.changed) {
      if (!d.changed && selected >= CONSOLE_COUNT) ide_prepare(d.path, true);
      draft_changed();
    }
    if (back) change_view(SOURCE);
    if (result.refused) status = "Edit exceeds file capacity";
  }
}

static int problem_view(int index) {
  const char *file = problem_at(index).file;
  if (!strcmp(file, docs[selected].path)) return SOURCE;
  if (generated_c && !outdated) {
    if (!strcmp(file, generated_c)) return GENERATED_C;
    if (!strcmp(file, generated_h)) return HEADER;
  }
  return -1;
}

static void go_to_problem(int index) {
  if (index < 0 || problem_view(index) < 0) return;
  change_view(problem_view(index));
  target_line = problem_at(index).line;
  target_column = problem_at(index).column;
  jump = true;
}

// Allow for the status bar, two rows of filters and CUI's 80 px list minimum.
enum { BUILD_MIN = 112, FILTERED_MIN = 188 };
static void build_panel(Ui ui, bool single, bool compact, float height) {
  bool open = compact ? short_panel : panel;
  int problem_count = (int)problems.length;
  bool issues = problem_count && show_problems && (single || open);
  ui.box (width: fill, bg: surface_muted)
  ui.status_bar ("build-tools") {
    if (single) ui.status_bar_text("Build");
    else if (ui.status_bar_item("Build", icon: open ? CUI_ICON_CHEVRON_DOWN : CUI_ICON_CHEVRON_RIGHT,
                                tooltip: open ? "Hide build details" : "Show build details")) {
      if (compact) short_panel = !open;
      else panel = !open;
    }
    if (problem_count) {
      if (ui.status_bar_item(issues ? "Log" : %"Problems ($problem_count)",
                             icon: issues ? CUI_ICON_LIST : CUI_ICON_CIRCLE_ALERT,
                             tooltip: issues ? "Show build log" : "Show problems")) {
        show_problems = !issues;
        if (compact) short_panel = true;
        else panel = true;
      }
      if (issues) {
        int index = 0;
        while (index < problem_count && problem_view(index) < 0) index++;
        if (index < problem_count && ui.status_bar_item(%"Go to line $(problem_at(index).line)###jump",
                                                        icon: arrow_right, tooltip: "Go to diagnostic")) {
          go_to_problem(index);
        }
      }
    }
    if (status == "Failed") ui.status_bar_text(status, icon: circle_x, tone: danger);
    else if ((status == "Running" || status == "Finished") && timing != "")
      ui.status_bar_text(timing, icon: check, tone: success);
    else ui.status_bar_text(status);
    if (!single) {
      ui.status_bar_spacer();
      ui.status_bar_text(%"Ln $line, Col $column");
    }
  }
  if (!single && !open) return;
  if (issues) {
    bool brief = height < FILTERED_MIN - 1;
    cui_problems_result result = ui.problems(brief ? "brief" : "problems", problems,
                                             height: -1, no_toolbar: brief);
    go_to_problem(result.activated);
  } else {
    cui_theme *theme = ui.theme_get();
    float radius = theme.radius_control;
    defer theme.radius_control = radius;
    theme.radius_control = 0;
    ui.log_view("build", logbook, height: -1, no_toolbar: true, size: 12);
  }
}

static void result_pane(Ui ui, float width, bool single, bool stacked) {
  ui.column (width: fill, height: fill) {
    ui.toolbar ("output-tools") {
      if (!expanded && !single && ui.toolbar_button(chevron_right, tooltip: "Hide output"))
        hide_output = true;
      bool alone = expanded || single;
      ui.box (width: fill, clip: true) ui.text(
        !live ? (previous ? "Previous output" : "Output") :
        alone && building && width < 480 ? "Output" :
        docs[selected].path == "examples/cbn/hp.x" ? "Hodgepodge" : docs[selected].name,
        font: medium, nowrap: true);
      if (alone && (building || console_running)) execution(ui, true);
      if (live) {
        if (alone || previous || building) {
          if (ui.toolbar_button(square, label: width < 380 && building ? NULL : "Stop",
                                tooltip: "Stop the running app and any build")) halt = true;
          ui.toolbar_separator();
        }
        if (previous ? ui.toolbar_button(download,
                                         label: width < 390 ? "Install previous" : "Install running build",
                                         tooltip: "Install the running version without the latest edits") :
                       ui.toolbar_primary(download, label: "Install")) ide_host(previous, status == "Failed");
        if (!footer && ui.toolbar_button(expanded ? CUI_ICON_MINIMIZE_2 : CUI_ICON_MAXIMIZE_2,
                                         tooltip: expanded ? "Split" : "Expand"))
          expanded = !expanded;
      }
    }
    if (live) {
      // Keep the iframe out of the four points of the split target on its side.
      float inset = single || stacked || expanded ? 0 : 4;
      ui.box (width: fill, height: fill, pad_left: inset)
        ui.box (id: "guest", width: fill, height: fill) {}
      cui_rect r = ui.get_rect(ui.make_id("guest"));
      cui_vec2 view = ui.viewport_size();
      if (!shortcuts && view.x > 0 && view.y > 0)
        ide_place(r.x / view.x, r.y / view.y, r.w / view.x, r.h / view.y,
                  footer ? expanded : -1);
    } else {
      {
        cui_theme *theme = ui.theme_get();
        float radius = theme.radius_control;
        defer theme.radius_control = radius;
        theme.radius_control = 0;
        ui.terminal("output", output, height: -1, size: 15, no_input: true);
      }
      if (waiting) ui.row (width: fill, gap: 4, align: center) {
        int typed = ui.input("stdin", input, placeholder: "Enter a line", size: sm, width: fill);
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

enum { SIDEBAR = 202, OUTPUT_WIDTH = 542, OUTPUT_HEIGHT = 360, LOG_HEIGHT = 164,
       SOURCE_MIN = 400, OUTPUT_MIN = 364, SIDEBAR_MIN = 196 };
static float sidebar_width = SIDEBAR, app_width = OUTPUT_WIDTH;
static float app_height = OUTPUT_HEIGHT, log_height = LOG_HEIGHT;

// CUI handles drag and hover. Keep the IDE's reset and arrow keys on the
// last clicked divider until another control takes focus.
static float divider_keys(Ui ui, String name, bool vertical, float first,
                          float minimum, float maximum, float initial) {
  static cui_id active;
  static double pressed;
  static bool reset;
  cui_id id = ui.make_id(name);
  if (ui.mouse_clicked(CUI_MOUSE_LEFT)) {
    cui_rect r = ui.get_rect(id);
    cui_vec2 m = ui.mouse_pos();
    float along = vertical ? m.y - r.y : m.x - r.x;
    float across = vertical ? m.x - r.x : m.y - r.y;
    if (across >= 0 && across < (vertical ? r.w : r.h) && fabsf(along - first - .5f) <= 4.5f) {
      reset = active == id && ui.time() - pressed < .35;
      active = id;
      pressed = ui.time();
    } else if (active == id) active = 0;
  }
  if (active != id || ui.mouse_down(CUI_MOUSE_LEFT)) return first;
  if (ui.focused_id() || !ui.window_focused()) {
    active = 0;
    return first;
  }
  if (reset || ui.key_pressed(CUI_KEY_HOME)) {
    reset = false;
    first = initial;
  } else if (ui.key_pressed(vertical ? CUI_KEY_UP : CUI_KEY_LEFT)) first -= 10;
  else if (ui.key_pressed(vertical ? CUI_KEY_DOWN : CUI_KEY_RIGHT)) first += 10;
  else return first;
  ui.request_redraw();
  return fmaxf(minimum, fminf(first, maximum));
}

static void source_pane(Ui ui, float width, float height, bool visible) {
  bool compact = height < 460;
  if (!(compact ? short_panel : panel)) {
    ui.column (width: fill, height: fill) {
      edit(ui, width, visible, false);
      build_panel(ui, false, compact, 0);
    }
    return;
  }
  float available = height - 1;
  float minimum = problems.length && show_problems && available >= 2 * FILTERED_MIN
                ? FILTERED_MIN : BUILD_MIN;
  float size = fminf(fmaxf(log_height, minimum), available * .5f);
  float ratio = 1 - size / available;
  float before = ratio;
  ui.split ("build-size", ratio, vertical: true, width: fill, height: height,
            min_first: available * .5f, min_second: minimum) {
    edit(ui, width, visible, false);
    ui.split_next();
    build_panel(ui, false, compact, (1 - ratio) * available);
  }
  float first = divider_keys(ui, "build-size", true, ratio * available,
                             available * .5f, available - minimum, available - LOG_HEIGHT);
  if (first != before * available) log_height = available - first;
}

static void workspace(Ui ui, float width, float height, bool visible, bool stacked) {
  if (hide_output) {
    source_pane(ui, width, height, visible);
    return;
  }
  float available = (stacked ? height : width) - 1;
  float minimum = stacked ? 280 : SOURCE_MIN;
  float size = fminf(stacked ? app_height : app_width, available - minimum);
  float ratio = 1 - size / available;
  float before = ratio;
  ui.split ("output-size", ratio, vertical: stacked, width: width, height: height,
            min_first: minimum, min_second: stacked ? 276 : OUTPUT_MIN) {
    size = (1 - ratio) * available;
    source_pane(ui, stacked ? width : available - size, stacked ? available - size : height, visible);
    ui.split_next();
    result_pane(ui, stacked ? width : size, false, stacked);
  }
  float first = divider_keys(ui, "output-size", stacked, ratio * available, minimum,
                             available - (stacked ? 276 : OUTPUT_MIN),
                             available - (stacked ? OUTPUT_HEIGHT : OUTPUT_WIDTH));
  if (first != before * available) {
    size = available - first;
    if (stacked) app_height = size;
    else app_width = size;
  }
}

static void draw(Ui ui) {
  editing = false;
  if (edit_command.key) {
    press_key(ui, edit_command.key, edit_command.mods);
    edit_command.key = CUI_KEY_NONE;
  }
  run = !shortcuts && ide_available() && (run_key || ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_ENTER));
  run_key = false;
  cui_vec2 view = ui.viewport_size();
  bool stacked = view.x >= 520 && view.y >= 600 &&
                 (view.x < SOURCE_MIN + OUTPUT_MIN + 1 || (view.x < 960 && view.y > view.x));
  bool single = !stacked && view.x < SOURCE_MIN + OUTPUT_MIN + 1;
  receive(single);
  halt = (live || building || console_running) && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_PERIOD);
  float max_left = fminf(view.x * .32f, view.x - SOURCE_MIN - OUTPUT_MIN - 2);
  bool overlay = max_left < SIDEBAR_MIN;
  if (!overlay) drawer = false;
  if (reset_layout || ui.shortcut(CUI_MOD_PRIMARY | CUI_MOD_SHIFT, CUI_KEY_0)) {
    reset_layout = false;
    sidebar_width = SIDEBAR;
    app_width = OUTPUT_WIDTH;
    app_height = OUTPUT_HEIGHT;
    log_height = LOG_HEIGHT;
    short_panel = false;
    explorer = panel = true;
    hide_output = false;
  }
  bool show = !expanded && (overlay ? drawer : explorer);
  ui.row (width: fill, height: fill, bg: background) {
    if (expanded) result_pane(ui, view.x, false, false);
    else if (drawer) sidebar(ui, view.x);
    else if (single) {
      ui.column (width: fill, height: fill) {
        ui.column (width: fill, height: fill) {
          if (page == OUTPUT_VIEW) result_pane(ui, view.x, true, false);
          else if (page == BUILD_VIEW) build_panel(ui, true, false, view.y - 36);
          else {
            edit(ui, view.x, false, true);
            if (problems.length) ui.row (width: fill, height: 28, pad_x: 8, gap: 6,
                                         align: center, bg: surface_muted) {
              ui.icon(circle_alert, 14, text_secondary);
              ui.box (width: fill, clip: true)
                ui.text(problem_at(0).message, size: 12, nowrap: true);
            }
          }
        }
        ui.row (width: fill, height: 36, pad_x: 6, align: center, gap: 4, bg: surface) {
          ui.segmented("page", %("Code" "Output" "Build"), page, size: sm);
          ui.box (width: fill) {}
          if (page == CODE_VIEW) {
            restore(ui, true);
            ui.text(%"Ln $line, Col $column", size: 12, color: text_secondary, nowrap: true);
          }
          if (page == BUILD_VIEW && (building || console_running) &&
              ui.button(building ? "Cancel" : "Stop", size: sm, variant: ghost)) run = true;
        }
      }
    } else if (show) {
      float available = view.x - 1;
      float ratio = fminf(sidebar_width, max_left) / available;
      float before = ratio;
      ui.split ("sidebar-size", ratio, width: view.x, height: view.y,
                min_first: SIDEBAR_MIN, min_second: available - max_left) {
        float left = ratio * available;
        sidebar(ui, left);
        ui.split_next();
        workspace(ui, available - left, view.y, true, false);
      }
      float left = divider_keys(ui, "sidebar-size", false, ratio * available,
                                SIDEBAR_MIN, max_left, SIDEBAR);
      if (left != before * available) sidebar_width = left;
    } else workspace(ui, view.x, view.y, false, stacked);
  }
  keyboard_help(ui);
  if (live && !expanded && (creating || shortcuts || drawer || (single ? page != OUTPUT_VIEW : hide_output)))
    ide_place(0, 0, 0, 0, -1);
  if (toggle_sidebar) {
    if (overlay) drawer = !drawer;
    else explorer = !explorer;
    toggle_sidebar = false;
    ui.request_redraw();
  }
  if (halt) stop();
  else if (saved_run) play(true);
  else if (run) {
    if (building) cancel();
    else if (console_running || (live && !previous)) stop();
    else play(false);
  }
  saved_run = false;
  if (building || console_running || jump) ui.request_redraw();
  else if (live || creating) ui.request_wakeup(0.1f);
}

// WebMCP calls run synchronously between frames. The browser checks the selected file and revision.
static String select_app(bool create) {
  if (creating || building || console_running || docs[selected].unsaved)
    return "Busy or unsaved draft. Finish the current operation first.";
  if (local_start <= CONSOLE_COUNT) return "My apps unavailable.";
  char name[33];
  if (!ide_replace(name, sizeof name, NULL) || !name[0]) return "Expected an app name of 1-32 characters.";
  String stem = String.new(name).lower();
  if (create) return create_app(stem);
  String path = %"local/$(stem).x";
  for (int i = local_start; i < count; i++)
    if (docs[i].path == path) {
      open_file(i);
      return "";
    }
  return "App not found. Use list_apps.";
}

static void workspace_tool(int tool) {
  if (tool == 6) {
    for (int i = local_start; i < count; i++) ide_app(docs[i].path, NULL);
  } else if (tool == 7 || tool == 8) {
    String error = select_app(tool == 7);
    if (error.len()) ide_app(NULL, error);
  }
  Document d = docs[selected];
  if (tool >= 4 && !creating && !building && !console_running) {
    if (tool == 4 && !d.unsaved && ide_replace(d.source.buffer, d.source.capacity,
                                                selected >= local_start ? d.path : NULL)) {
      change_view(SOURCE);
      draft_changed();
    }
    if (tool == 5) play(false);
  }
  if (tool == 1) ide_source(d.path, d.source.buffer);
  else ide_workspace(d.path, status, strcmp(d.source.buffer, d.original) != 0, building,
                     live || console_running, attempt && ide_matches(d.source.buffer, true),
                     selected >= CONSOLE_COUNT, docs[selected].unsaved, waiting);
  ide_result(revision, attempt, launched, previous);
  if (tool == 3) {
    for (int i = 0; i < logbook.count; i++) {
      const char *text;
      const cui_log_line *entry = cui_log_get(&logbook, i, &text);
      ide_row(0, text, entry.len);
    }
    for (int i = 0; i < output.count; i++) {
      cui_terminal_line row = rows[(output.first + i) % output.line_cap];
      ide_row(1, transcript + row.offset, row.len);
    }
  }
  if (tool != 2) return;
  for (int i = 0; i < problems.length; i++) {
    cui_diagnostic *issue = problem_at(i);
    ide_issue(issue.file, issue.line, issue.column,
              issue.severity == CUI_SEVERITY_WARNING ? "warning" :
              issue.severity == CUI_SEVERITY_INFO ? "note" : "error", issue.message);
  }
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
  local_start = count;
  while (local_start > CONSOLE_COUNT && docs[local_start - 1].path.startswith("local/")) local_start--;
  graphics_start = CONSOLE_COUNT;
  while (graphics_start < count && docs[graphics_start].path.startswith("examples/cbn/"))
    graphics_start++;
  if (local_start > CONSOLE_COUNT) selected = CONSOLE_COUNT;
  visits.push(selected);
  filter = TextField.of("", 128);
  for (int i = 0; i < count; i++) docs[i].shown = true;
  generated = TextField.new(1);
  query = TextField.new(240);
  replacement = TextField.new(240);
  line_number = TextField.new(12);
  input = TextField.of("", 4096);
  problems = Block.new(sizeof(cui_diagnostic));
  cui_log_init(&logbook, entries, 512, history, sizeof history);
  cui_terminal_init(&output, transcript, sizeof transcript, rows, 8192);
  logbook.append(CUI_LOG_INFO, "%s", ide_available() ? "Press Run to build the selected example." :
                 "Open the browser version to compile and run.");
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
  App app = auto App.open(title: "x2c Playground", width: 1280, height: 800,
                          min_width: 320, min_height: 240);
  app.follow_system_theme(false);
  app.ui().set_theme(CUI_THEME_DARK);
  app.ui().set_accent(CUI_ACCENT_BLUE);
  app.ui().set_input_hook(editor_key, NULL);
  mac = ide_mac();
  ide_bind_tools(workspace_tool);
  bool first = true;
  // Use the standard browser Edit commands without adding a second menubar.
  auto AppMenu commands = ide_available() ? AppMenu.open(app, "x2c Playground", "", false) : NULL;
  while (commands ? commands.frame() : app.frame()) {
    draw(app.ui());
    if (first && selected >= CONSOLE_COUNT) ide_prepare(docs[selected].path, false);
    first = false;
  }
  return 0;
}
