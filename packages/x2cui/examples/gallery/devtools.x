#pragma once

/*  devtools.x -- the gallery's Developer tools page */

#include "state.x"

// The keymap's modifiers, and its categories in the order of the legend.
enum { PRIMARY = CUI_MOD_PRIMARY, SHIFT = CUI_MOD_SHIFT };
enum { FILES, NAVIGATE, EDIT, RUN };

// Seconds in a frame at 60 frames a second.
static const double FRAME_TIME = 0.0166;

// One frame of work on each thread; the trace repeats it three times.
static TraceSpans one_frame = TraceSpans.of([
  {name: "Frame", start: 0.0004, end: 0.0151},
  {name: "Input", start: 0.0006, end: 0.0019, depth: 1},
  {name: "Update", start: 0.0021, end: 0.0092, depth: 1},
  {name: "Physics", start: 0.0023, end: 0.0051, depth: 2},
  {name: "Animation", start: 0.0053, end: 0.0068, depth: 2},
  {name: "Scripts", start: 0.0070, end: 0.0090, depth: 2},
  {name: "Layout", start: 0.0094, end: 0.0121, depth: 1},
  {name: "Measure", start: 0.0095, end: 0.0108, depth: 2},
  {name: "Paint", start: 0.0123, end: 0.0149, depth: 1},
  {name: "Record", start: 0.0124, end: 0.0139, depth: 2},
  {name: "Submit", start: 0.0152, end: 0.0163, track: 1},
  {name: "Upload", start: 0.0153, end: 0.0157, track: 1, depth: 1},
  {name: "Encode", start: 0.0157, end: 0.0162, track: 1, depth: 1},
  {name: "Decode image", start: 0.0012, end: 0.0074, track: 2},
  {name: "Inflate", start: 0.0013, end: 0.0049, track: 2, depth: 1},
  {name: "Parse JSON", start: 0.0081, end: 0.0118, track: 3},
  {name: "Draw", start: 0.0164, end: 0.0271, track: 4}]);
static TraceTracks threads = TraceTracks.of([
  {name: "Main thread"}, {name: "Render"}, {name: "Worker 1"},
  {name: "Worker 2"}, {name: "GPU"}]);
static TraceSpans spans = frames(one_frame, 3);
static cui_trace_view viewport = cui_trace_view.of(
  start: 0.0042, end: 0.0418, mark_start: 0.0161, mark_end: 0.0236);
static int selected_span = first_after(spans, "Update", FRAME_TIME);

static int selected_request = 2, selected_node = 1, selected_commit = 1;
static int selected_job = 3;

static KvPairs headers = KvPairs.of([
  {key: "Authorization", value: "Bearer 4f9c2e81d0b7a6", enabled: true,
   secret: true},
  {key: "Accept", value: "application/json", enabled: true},
  {key: "X-Request-Id", value: "7d1c0a"},
  {key: "Accept", value: "text/html", enabled: true}]);

static QueryFields query_fields = QueryFields.of([
  {name: "Status", type: choice, choices: ["Open", "In progress", "Closed"]},
  {name: "Assignee", type: text}, {name: "Priority", type: number},
  {name: "Has PR", type: bool}]);
static QueryNodes query = QueryNodes.of([
  {depth: 0, group: true}, {depth: 1, field: 0, op: 0, value: "Open"},
  {depth: 1, group: true, any: true}, {depth: 2, field: 1, op: 0, value: "me"},
  {depth: 2, field: 2, op: 2, value: "2"}]);

static TextField cron = TextField.of("30 9 * * 1-5", 64);
static int shown_mods = PRIMARY;

// Returns `count` copies of `frame`, one after another, in CUI's order.
static TraceSpans frames(TraceSpans frame, int count) {
  TraceSpans spans = TraceSpans.of([]);
  for (int i = 0; i < count; i++)
    foreach (cui_trace_span *span in frame) {
      cui_trace_span copy = *span;
      copy.start += i * FRAME_TIME;
      copy.end += i * FRAME_TIME;
      spans.push(copy);
    }
  cui_trace_sort(spans.data(), spans.len());
  return spans;
}

// Returns the index of the first span named `name` to start after `time`.
static int first_after(TraceSpans spans, String name, double time) {
  for (int i = 0; i < spans.len(); i++) {
    String found = spans[i].name;
    if (found == name && spans[i].start > time) return i;
  }
  return -1;
}

static void trace(Ui ui) {
  ui.column (width: fill, max_width: 1000, gap: 8) {
    cui_trace_result hit = ui.trace_view(
      "trace", threads, spans, viewport, selected_span,
      height: 320, gutter_width: 124, clock_epoch: 1794211200, utc: true,
      colors: [0x168678, 0x356dbe, 0xac5a20, 0x8656ac], markers: [
        {name: "vsync", time: 0.0, tone: neutral},
        {name: "vsync", time: 0.0166, tone: neutral},
        {name: "GC pause", time: 0.0273, tone: warning},
        {name: "vsync", time: 0.0332, tone: neutral}]);
    String lane = hit.hovered_track >= 0 ? threads[hit.hovered_track].name
                                         : "Trace";
    ui.muted(hit.has_hover_time
      ? String.format("%s at %.2f ms", lane, hit.hover_time * 1000)
      : "Point at a lane to read its time.");
  }
}

static void waterfall(Ui ui) {
  ui.column (width: fill, max_width: 1000)
    ui.waterfall("net", [
      {name: "https://shop.example.com/", method: "GET", status: 200,
       type: "document", size: 18400, start: 0.000,
       timing: [0.002, 0.018, 0.024, 0.031, 0.142, 0.012]},
      {name: "https://shop.example.com/assets/app.css", method: "GET",
       status: 200, type: "stylesheet", size: 42100, start: 0.232,
       timing: [0.004, 0, 0, 0, 0.061, 0.022]},
      {name: "https://shop.example.com/assets/app.js", method: "GET",
       status: 200, type: "script", size: 186000, start: 0.233,
       timing: [0.005, 0, 0, 0, 0.068, 0.094]},
      {name: "https://cdn.example.net/fonts/inter.woff2", method: "GET",
       status: 200, type: "font", size: 48200, start: 0.241,
       timing: [0.003, 0.021, 0.019, 0.028, 0.044, 0.018]},
      {name: "https://shop.example.com/api/session", method: "POST",
       status: 401, type: "fetch", size: 312, start: 0.402,
       timing: [0.002, 0, 0, 0, 0.083, 0.001]},
      {name: "https://shop.example.com/api/products?page=1", method: "GET",
       status: 200, type: "fetch", size: 9600, start: 0.404,
       timing: [0.002, 0, 0, 0, 0.121, 0.006]},
      {name: "https://shop.example.com/img/hero.avif", method: "GET",
       status: 200, type: "image", size: 212000, start: 0.410,
       timing: [0.012, 0, 0, 0, 0.052, 0.188]},
      {name: "https://shop.example.com/img/p/1042.webp", method: "GET",
       status: 304, type: "image", size: 0, start: 0.538,
       timing: [0.006, 0, 0, 0, 0.038, 0]},
      {name: "https://shop.example.com/img/p/1043.webp", method: "GET",
       status: 200, type: "image", size: 31200, start: 0.540,
       timing: [0.008, 0, 0, 0, 0.041, 0.024]},
      {name: "https://analytics.example.org/collect", method: "POST",
       status: 0, type: "ping", size: 0, start: 0.702,
       timing: [0.004, 0.026, 0.031, 0.036, 0.12, 0]}],
      selected: &selected_request, height: 340, dom_loaded: 0.395,
      loaded: 0.68);
}

static void dependencies(Ui ui) {
  ui.column (width: fill, max_width: 1000)
    ui.graph_view("deps", [
      {label: "app", detail: "executable", tone: violet},
      {label: "ui", detail: "libcui.a", tone: info},
      {label: "net", detail: "http client", tone: info},
      {label: "storage", detail: "sqlite", tone: teal},
      {label: "render", detail: "software, OpenGL", tone: info},
      {label: "text", detail: "fonts, shaping", tone: info},
      {label: "tls", detail: "mbedtls", tone: warning},
      {label: "zlib", tone: neutral},
      {label: "platform", detail: "X11, Win32, Cocoa", tone: info}], [
      {from: 0, to: 1, label: "draw", tone: info, weight: 2},
      {from: 0, to: 2, style: dashed}, {from: 0, to: 3}, {from: 1, to: 4},
      {from: 1, to: 5}, {from: 1, to: 8}, {from: 2, to: 6}, {from: 2, to: 7},
      {from: 3, to: 7}, {from: 5, to: 7}, {from: 4, to: 8}],
      selected: &selected_node, height: 340);
}

static void commits(Ui ui) {
  ui.column (width: fill, max_width: 920)
    ui.commit_graph("history", [
      {hash: "a91f3c2e", message: "Merge branch 'feature/trace-viewer'",
       author: "Maya Okafor", date: "2 hours ago", refs: "main, origin/main",
       parent: [1, 4]},
      {hash: "7be04d19", message: "Docs: the trace viewer and the waterfall",
       author: "Maya Okafor", date: "3 hours ago", parent: [2, -1]},
      {hash: "c3d8a7f0", message: "Fix the ruler's last tick on narrow panels",
       author: "Jonas Berg", date: "5 hours ago", parent: [3, -1]},
      {hash: "1f22b9e4", message: "Release 1.2", author: "Jonas Berg",
       date: "yesterday", refs: "tag: v1.2.0", parent: [6, -1]},
      {hash: "e8a0c55b",
       message: "Trace viewer: measure a range with Shift+drag",
       author: "Priya Nair", date: "yesterday", refs: "feature/trace-viewer",
       parent: [5, -1]},
      {hash: "4d9e1a77", message: "Trace viewer: lanes, spans and markers",
       author: "Priya Nair", date: "2 days ago", parent: [6, -1]},
      {hash: "90b7f3c1", message: "Merge pull request #21 from fix/atlas",
       author: "Maya Okafor", date: "3 days ago", parent: [7, 8]},
      {hash: "52ce8d0a", message: "Faster soft shadows in software",
       author: "Lena Fischer", date: "3 days ago", parent: [9, -1]},
      {hash: "b6f1e2d3", message: "Glyph atlas: compact after a zoom",
       author: "Aiko Tanaka", date: "4 days ago", refs: "fix/atlas",
       parent: [9, -1]},
      {hash: "0aa4c9e8", message: "Right to left layout",
       author: "Omid Saadat", date: "5 days ago", parent: [-1, -1]}],
      selected: &selected_commit, height: 320);
}

// The stages keep their width and scroll sideways in a narrow column.
static void pipeline(Ui ui) {
  ui.box (id: "pipeline", width: fill, max_width: 920, scroll_x: true)
    ui.pipeline("run", %("Build" "Test" "Package" "Deploy"), [
      {name: "linux-x64", stage: 0, status: passed, duration: 142},
      {name: "macos-arm64", stage: 0, status: passed, duration: 201},
      {name: "windows-x64", stage: 0, status: passed, duration: 236},
      {name: "unit", stage: 1, status: passed, duration: 64},
      {name: "integration", stage: 1, status: running, duration: 95},
      {name: "lint", stage: 1, status: failed, duration: 12,
       allow_failure: true},
      {name: "docker image", stage: 2, status: pending, duration: -1},
      {name: "release notes", stage: 2, status: skipped, duration: -1},
      {name: "staging", stage: 3, status: pending, duration: -1},
      {name: "production", stage: 3, status: pending, duration: -1}],
      selected: &selected_job);
}

static void problems(Ui ui) {
  ui.column (width: fill, max_width: 760)
    ui.problems("problems", [
      {severity: error, message: "use of undeclared identifier 'frame_time'",
       file: "src/render/timing.c", line: 42, column: 17, source: "clang",
       code: "undeclared-var"},
      {severity: warning, message: "unused variable 'scale'",
       file: "src/render/timing.c", line: 88, column: 11, source: "clang",
       code: "-Wunused-variable"},
      {severity: error,
       message: "incompatible pointer types passing 'float *' to 'double *'",
       file: "src/core/layout.c", line: 210, column: 33, source: "clang",
       code: "-Wincompatible-pointer-types"},
      {severity: warning,
       message: "implicit conversion loses floating-point precision",
       file: "src/core/layout.c", line: 318, column: 22, source: "clang",
       code: "-Wfloat-conversion"},
      {severity: info, message: "function 'measure' could be declared static",
       file: "src/core/layout.c", line: 402, column: 6, source: "clang-tidy",
       code: "misc-use-internal-linkage"},
      {severity: hint,
       message: "loop variable copied on each iteration; consider a pointer",
       file: "src/app/main.c", line: 51, column: 9, source: "clang-tidy",
       code: "performance-for-range-copy"},
      {severity: warning, message: "comparison of integers of different signs",
       file: "src/app/main.c", line: 77, column: 18, source: "gcc",
       code: "-Wsign-compare"}], height: 300);
}

static void json_response(Ui ui) {
  ui.card (gap: 8) {
    ui.json_view("response",
      "{\"items\":[{\"name\":\"Scarf\",\"stock\":12},"
      "{\"name\":\"Hat\",\"stock\":7}],\"next\":null}",
      expand_depth: 3, max_nodes: 100, plain: true);
    String path, value;
    if (ui.json_view_selection("response", path, value))
      ui.row (gap: 8, wrap: true) {
        ui.label(path.len() ? path : "Root");
        ui.text(value);
        ui.copy_button("copy-value", value);
      }
  }
}

static void header_table(Ui ui) {
  ui.column (gap: 10, width: fill, max_width: 680) {
    ui.text("Headers", font: medium);
    ui.kv_editor("headers", headers);
  }
}

static void query_builder(Ui ui) {
  ui.column (gap: 10, width: fill, max_width: 720) {
    // Nested groups keep their width and scroll sideways.
    ui.box (id: "query", width: fill, scroll_x: true)
    ui.query_builder("filter", query_fields, query);
    ui.text(query_fields.text(query), size: 12, color: text_muted);
  }
}

static void schedule(Ui ui) {
  ui.column (width: fill, max_width: 560)
    ui.schedule_picker("backup", cron, now: 1794211200, utc: true,
                       next_count: 3);
}

static void keymap(Ui ui) {
  ui.column (width: fill, max_width: 900)
    ui.keymap("keys", [
      {combo: {mods: PRIMARY, key: s}, action: "Save", category: FILES},
      {combo: {mods: PRIMARY, key: o}, action: "Open", category: FILES},
      {combo: {mods: PRIMARY, key: n}, action: "New file", category: FILES},
      {combo: {mods: PRIMARY, key: w}, action: "Close tab", category: FILES},
      {combo: {mods: PRIMARY, key: p}, action: "Go to file",
       category: NAVIGATE},
      {combo: {mods: PRIMARY, key: left_bracket}, action: "Back",
       category: NAVIGATE},
      {combo: {mods: PRIMARY, key: g}, action: "Go to line",
       category: NAVIGATE},
      {combo: {mods: PRIMARY, key: f}, action: "Find", category: EDIT},
      {combo: {mods: PRIMARY, key: h}, action: "Replace", category: EDIT},
      {combo: {mods: PRIMARY, key: z}, action: "Undo", category: EDIT},
      {combo: {mods: PRIMARY, key: y}, action: "Redo", category: EDIT},
      {combo: {mods: PRIMARY, key: b}, action: "Build", category: RUN},
      {combo: {mods: PRIMARY, key: r}, action: "Run", category: RUN},
      {combo: {mods: PRIMARY, key: d}, action: "Debug", category: RUN},
      {combo: {mods: PRIMARY, key: slash}, action: "Comment", category: EDIT},
      {combo: {mods: PRIMARY, key: e}, action: "Recent files",
       category: NAVIGATE},
      {combo: {mods: PRIMARY, key: r}, action: "Rename symbol",
       category: EDIT},
      {combo: {key: f5}, action: "Continue", category: RUN},
      {combo: {key: f9}, action: "Breakpoint", category: RUN},
      {combo: {key: f10}, action: "Step over", category: RUN},
      {combo: {key: f11}, action: "Step into", category: RUN},
      {combo: {key: f2}, action: "Rename", category: EDIT},
      {combo: {key: f12}, action: "Definition", category: NAVIGATE},
      {combo: {mods: PRIMARY | SHIFT, key: p}, action: "Commands",
       category: NAVIGATE},
      {combo: {mods: PRIMARY | SHIFT, key: f}, action: "Find in files",
       category: EDIT}],
      categories: ["File", "Navigate", "Edit", "Run and debug"],
      mods: &shown_mods);
}

void page_devtools(Ui ui) {
  section(ui, "Trace viewer",
          "Scroll over the ruler to zoom. Drag to pan, Shift+drag to "
          "measure. Click a lane name to fold it.");
  trace(ui);
  section(ui, "Network waterfall",
          "Hover a bar for its timing; Up and Down move the selection.");
  waterfall(ui);
  section(ui, "Dependency graph",
          "Hover a node to light up its neighbours; wheel zooms, F fits.");
  dependencies(ui);
  section(ui, "Commit graph",
          "Branch lanes, merges and refs; only the rows in view are built.");
  commits(ui);
  section(ui, "Pipeline", "Stages of jobs; a stage sums up its jobs.");
  pipeline(ui);
  section(ui, "Problems",
          "Grouped by file; filter by severity or text, Enter opens.");
  problems(ui);
  section(ui, "JSON viewer", "Select a value to see its path and copy it.");
  json_response(ui);
  section(ui, "Key-value editor",
          "Type in the empty row to add a pair; the lock hides a value.");
  header_table(ui);
  section(ui, "Query builder", "Nested all and any groups.");
  query_builder(ui);
  section(ui, "Schedule picker",
          "Writes a cron expression and shows the next runs.");
  schedule(ui);
  section(ui, "Keymap",
          "Shortcuts on a keyboard; keys bound twice are marked.");
  keymap(ui);
}
