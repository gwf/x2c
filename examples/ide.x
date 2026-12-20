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
static bool show_problems;
static bool building, console_running, terminal_result, previous;
static bool short_panel, explorer = true, drawer, panel = true, jump;
enum { CODE_VIEW, OUTPUT_VIEW, BUILD_VIEW };
static int page;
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

static void play(void) {
  Document d = docs[selected];
  building = true;
  problems.clear();
  hide_output = false;
  timing = "";
  status = "Building";
  cui_log_clear(&logbook);
  logbook.append(CUI_LOG_INFO, "Run %s", d.path);
  ide_run(d.path, d.source.buffer, selected >= CONSOLE_COUNT);
}

// Matches compiler.mjs. Only a new launch replaces the previous output.
enum { STAGE = 1, OUTPUT, LAUNCH, EXITED, FAILED, LOCATION, READY, CLOSED, INPUT, TOGGLE_SIZE, FOOTER_READY, PHASE };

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
    static bool folded[6];
    Group groups[] = {
      {width >= 320 ? "The Computational Beauty of Nature###cbn" : "CBN###cbn",
       CONSOLE_COUNT, graphics_start},
      {"Basics", 0, 1}, {"Power", 1, 3}, {"Magic", 3, 4},
      {"Terminal", 4, CONSOLE_COUNT}, {"Graphics", graphics_start, count}
    };
    static bool position;
    cui_rect row = {};
    ui.scroll (id: "projects", height: fill, width: fill, pad: 7)
    ui.column (id: "file-list", width: fill, gap: 3) {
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
  bool narrow = ui.viewport_size().x < 390;
  if (building) {
    if (ui.toolbar_button(narrow ? NULL : CUI_ICON_X, label: "Cancel",
                          tooltip: "Cancel this build")) run = true;
  } else if (console_running || (live && !previous)) {
    if (ui.toolbar_button(narrow ? NULL : CUI_ICON_SQUARE, label: "Stop")) halt = true;
  } else if (ui.toolbar_primary(narrow ? NULL : CUI_ICON_PLAY,
                                label: status == "Failed" && !problems.length ? "Retry" :
                                       previous && !compact ? "Run changes" : "Run",
                                disabled: !ide_available())) run = true;
}

static void draft_changed(void) {
  if (status == "Failed") status = "Earlier build failed";
  Document d = docs[selected];
  docs[selected].changed = strcmp(d.source.buffer, d.original) != 0;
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

static void edit(Ui ui, float width, bool sidebar_visible, bool single) {
  bool compact = !sidebar_visible && width < 480;
  ui.column (width: fill, height: fill) {
    ui.toolbar ("source") {
      if (!sidebar_visible) {
        navigate(ui, false, false);
        if (width >= 390) ui.toolbar_separator();
      }
      if (!building || width >= 360) ui.icon(code, 16, text_secondary);
      ui.box (width: fill, pad_x: width < 360 ? 2 : 4, clip: true)
        ui.text(docs[selected].name, font: medium, nowrap: true);
      if (!single) restore(ui, false);
      font_control(ui);
      if (width >= 360) ui.toolbar_separator();
      if (!single && hide_output && ui.toolbar_button(chevron_left, tooltip: "Show output"))
        hide_output = false;
      execution(ui, compact);
    }
    Document d = docs[selected];
    if (jump) {
      ui.code_editor_goto(d.path, target_line, target_column);
      jump = false;
    }
    cui_theme *theme = ui.theme_get();
    float radius = theme.radius_control;
    defer theme.radius_control = radius;
    theme.radius_control = 0;
    cui_code_editor_result result = ui.code_editor(
      d.path, d.source, lang: "c", height: -1, size: font_size);
    line = result.line;
    column = result.column;
    if (result.changed) {
      if (!d.changed && selected >= CONSOLE_COUNT) ide_prepare(d.path, true);
      draft_changed();
    }
    if (result.refused) status = "Edit exceeds file capacity";
  }
}

static void go_to_problem(int index) {
  if (index < 0 || strcmp(problem_at(index).file, docs[selected].path)) return;
  target_line = problem_at(index).line;
  target_column = problem_at(index).column;
  page = CODE_VIEW;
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
        while (index < problem_count && strcmp(problem_at(index).file, docs[selected].path)) index++;
        if (index < problem_count && ui.status_bar_item(%"Go to line $(problem_at(index).line)###jump",
                                                        icon: arrow_right, tooltip: "Go to source")) {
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
                       ui.toolbar_primary(download, label: "Install")) ide_host();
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
      if (view.x > 0 && view.y > 0)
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
  run = ide_available() && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_ENTER);
  cui_vec2 view = ui.viewport_size();
  bool stacked = view.x >= 520 && view.y >= 600 &&
                 (view.x < SOURCE_MIN + OUTPUT_MIN + 1 || (view.x < 960 && view.y > view.x));
  bool single = !stacked && view.x < SOURCE_MIN + OUTPUT_MIN + 1;
  receive(single);
  halt = (live || building || console_running) && ui.shortcut(CUI_MOD_PRIMARY, CUI_KEY_PERIOD);
  float max_left = fminf(view.x * .32f, view.x - SOURCE_MIN - OUTPUT_MIN - 2);
  bool overlay = max_left < SIDEBAR_MIN;
  if (!overlay) drawer = false;
  if (ui.shortcut(CUI_MOD_PRIMARY | CUI_MOD_SHIFT, CUI_KEY_0)) {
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
  if (live && !expanded && (drawer || (single ? page != OUTPUT_VIEW : hide_output)))
    ide_place(0, 0, 0, 0, -1);
  if (toggle_sidebar) {
    if (overlay) drawer = !drawer;
    else explorer = !explorer;
    toggle_sidebar = false;
    ui.request_redraw();
  }
  if (halt) stop();
  else if (run) {
    if (building) cancel();
    else if (console_running || (live && !previous)) stop();
    else play();
  }
  if (building || console_running || jump) ui.request_redraw();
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
  bool first = true;
  while (app.frame()) {
    draw(app.ui());
    if (first && selected >= CONSOLE_COUNT) ide_prepare(docs[selected].path, false);
    first = false;
  }
  return 0;
}
