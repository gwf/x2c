#pragma once

/*  ai.x -- the gallery's AI page */

#include "state.x"
#include <math.h>

// Whether the assistant is answering, and since when; an answer takes
// nine seconds.
static bool busy;
static double busy_since;

static TextField draft = TextField.new(512);
static List files = %("quarterly-report.pdf" "metrics.csv");
static int model, vote, removed;
static int orb_state = 1;

static Sources sources = Sources.of([
  {title: "Immediate mode GUIs and why they keep coming back",
   url: "https://fieldnotes.dev/immediate-mode",
   snippet: "A look at retained and immediate mode toolkits and the trade "
            "offs between them."},
  {title: "Notes on subpixel text positioning",
   url: "https://glyphlab.io/notes/subpixel",
   snippet: "Shaping, hinting and subpixel positioning explained with "
            "examples."},
  {title: "Spring physics for interface motion",
   url: "https://motionbook.dev/springs",
   snippet: "Why spring physics feel more natural than cubic beziers for "
            "interface motion."}]);

// The plan while the assistant answers, and after it has answered.
static PlanSteps answering = PlanSteps.of([
  {title: "Search for sources", detail: "3 results", status: done},
  {title: "Read the attached report", detail: "Page 12 of 40",
   status: running},
  {title: "Compare the numbers with last quarter", status: pending},
  {title: "Draft the summary", status: pending},
  {title: "Check the citations", status: pending}]);
static PlanSteps answered = PlanSteps.of([
  {title: "Search for sources", detail: "3 results", status: done},
  {title: "Read the attached report", detail: "40 pages", status: done},
  {title: "Compare the numbers with last quarter", status: done},
  {title: "Draft the summary", status: running},
  {title: "Check the citations", status: pending}]);

static PromptSuggestions suggestions = PromptSuggestions.of([
  {icon: code, title: "Explain this code",
   detail: "Walk through what it does"},
  {icon: chart_bar, title: "Analyze a dataset",
   detail: "Find trends and outliers"},
  {icon: pencil, title: "Draft an email", detail: "Clear and friendly"},
  {icon: bug, title: "Debug an error", detail: "Paste the stack trace"}]);

static void start_answer(Ui ui) {
  busy = true;
  busy_since = ui.time();
}

// Returns how long the assistant has been answering, and ends an answer
// that has taken nine seconds.
static double answer_time(Ui ui) {
  double elapsed = busy ? ui.time() - busy_since : 0;
  if (elapsed > 9) busy = false;
  return elapsed;
}

static void conversation(Ui ui, double elapsed) {
  section(ui, "Conversation", "Reasoning, tool calls, an answer with "
                              "sources, and the composer.");
  ui.chat_message("Why do immediate mode toolkits feel so fast? Cite a "
                  "few sources.", mine: true);
  work(ui, elapsed);
  answer(ui);
  response_bar(ui);
  composer(ui);
}

// The assistant's reasoning and tool calls before it answers.
static void work(Ui ui, double elapsed) {
  ui.reasoning ("think", thinking: busy, seconds: busy ? elapsed : 8) {
    ui.text("The question is about perceived speed. Two parts: how little "
            "work a frame does, and how quickly input shows up on screen.",
            size: 13.5, color: text_secondary);
    ui.text("Look for sources on retained versus immediate mode, text "
            "rendering cost and motion.",
            size: 13.5, color: text_secondary);
  }
  ui.tool_call("search", "web_search", icon: globe,
    detail: "immediate mode gui performance", status: done, seconds: 1.4,
    input: "{\"query\": \"immediate mode gui performance\", \"limit\": 5}",
    output: "{\"results\": [{\"title\": \"Immediate mode GUIs\", "
            "\"url\": \"https://fieldnotes.dev/immediate-mode\"}], "
            "\"took_ms\": 1380}");
  ui.tool_call("read", "read_file", icon: file_text,
    detail: "quarterly-report.pdf", status: busy ? running : done,
    seconds: busy ? elapsed : 2.1);
  if (busy)
    ui.agent_status("Reading quarterly-report.pdf", status: running,
                    seconds: elapsed);
}

static void answer(Ui ui) {
  ui.typewriter("answer", "They do very little work per frame: the "
                "interface is rebuilt from your data, laid out once and "
                "drawn in a handful of batches, so there is no tree of "
                "objects to keep in sync. Text is the expensive part, which "
                "is why glyphs are cached in an atlas, and motion feels "
                "quick when it is driven by springs instead of fixed "
                "curves.", size: 15);
  ui.row (gap: 6, align: center) {
    ui.text("Sources", size: 12, color: text_muted);
    for (int i = 0; i < sources.len(); i++) ui.citation(i + 1, *sources[i]);
  }
  ui.source_list("sources", sources);
}

static void response_bar(Ui ui) {
  ui.row (gap: 8, align: center, width: fill) {
    int actions = ui.response_actions("actions",
      copy_text: "They do very little work per frame.", vote: &vote);
    if (actions & CUI_RESPONSE_REGENERATE) start_answer(ui);
    ui.spacer();
    ui.context_meter("ctx", 113400, 200000, parts: [
      {label: "System", value: 3200}, {label: "Files", value: 41800},
      {label: "Messages", value: 68400}]);
  }
}

static void composer(Ui ui) {
  int event = ui.chat_composer("composer", draft,
    placeholder: "Ask a follow up", busy: busy, attachments: files,
    removed: &removed, model: &model, models: [
      {name: "Atlas", detail: "Longer answers, reads files and code",
       badge: "New", icon: layers},
      {name: "Atlas Fast", detail: "Short answers in about a second",
       icon: zap},
      {name: "Atlas Mini", detail: "Runs on your own machine", icon: box}]);
  if (event & CUI_COMPOSER_SEND) {
    draft.set("");
    start_answer(ui);
  }
  if (event & CUI_COMPOSER_STOP) busy = false;
  if (event & CUI_COMPOSER_REMOVE)
    files = List.concat(files[:removed], files[removed + 1:]);
  if (event & CUI_COMPOSER_ATTACH)
    ui.toast("Attach files", description: "Drop files on the window, too.");
}

static void voice(Ui ui) {
  double now = ui.time();
  double level = 0.35 + 0.35 * sin(now * 5.1) * sin(now * 1.7);
  ui.column (align: center, gap: 12, width: fill) {
    // A click on the orb starts or stops listening.
    if (ui.voice_orb("orb", orb_state, level, size: 170))
      orb_state = orb_state == 1 ? 0 : 1;
    ui.segmented("orb-state", %("Idle" "Listening" "Thinking" "Speaking"),
                 orb_state, size: sm);
  }
}

void page_ai(Ui ui) {
  double elapsed = answer_time(ui);
  ui.row (gap: 28, align: start, width: fill, wrap: true) {
    ui.column (width: grow(1.6), min_width: 260, gap: 14)
      conversation(ui, elapsed);
    ui.column (width: grow(1), min_width: 180, gap: 14) {
      section(ui, "Agent plan", "Steps and their status.");
      ui.agent_plan("plan", busy ? answering : answered,
                    title: "Research plan");
      section(ui, "Voice", "Idle, listening, thinking and speaking.");
      voice(ui);
      section(ui, "Suggestions", "Ways to start.");
      int picked = ui.prompt_suggestions("sugg", suggestions, columns: 1);
      if (picked >= 0) draft.set(%"$(suggestions[picked].title): ");
    }
  }
}
