#pragma once

/*  planning.x -- the gallery's Planning page */

#include "state.x"

// A column of the board: its title, the color of its dot, its card limit
// (0 for none), and the ids of its cards in order.
class Column {
  String name;
  unsigned dot;
  int limit;
  Array ids;
} *;

void Column.init(Column c, String name, unsigned dot, int limit, Array ids) {
  c.name = name;
  c.dot = dot;
  c.limit = limit;
  c.ids = ids;
}

// The board's cards; a card's id is its place in this List. A card is:
// title, tag, owner, the tag's tone, comments, files, and progress from 0
// to 1.
static List cards = %(
  ("Audit the color tokens for contrast" "Design" "Maya Okafor" violet 3 0 0)
  ("Virtualize the activity feed" "Perf" "Jonas Berg" teal 1 2 0)
  ("Dark mode screenshots for docs" "Docs" "Aiko Tanaka" rose 0 4 0)
  ("Keyboard nav in the date range picker" "A11y" "Priya Nair" info
   5 0 0.6)
  ("IME composition on Windows" "Platform" "Daniel Mensah" warning 2 1 0.3)
  ("Spring presets" "Motion" "Rosa Delgado" violet 4 0 1)
  ("Glyph atlas eviction" "Perf" "Lena Fischer" teal 0 0 1)
  ("Retina screenshots" "Docs" "Aiko Tanaka" rose 1 3 1));

static Array board = [
  Column.new("Backlog", 0x94a3b8, 0, [0, 1, 2]),
  Column.new("In progress", 0x3b82f6, 3, [3, 4]),
  Column.new("Review", 0xf59e0b, 0, [5]),
  Column.new("Done", 0x22c55e, 0, [6, 7])];

// This week's events; `day` counts from Monday.
static CalEvents week_events = CalEvents.of([
  {title: "Standup", detail: "Zoom", day: 0, start: 9.5, end: 9.75,
   tone: info},
  {title: "Design review", detail: "Room 2", day: 0, start: 11, end: 12.5,
   tone: violet},
  {title: "Lunch with Maya", day: 1, start: 12.5, end: 13.5, tone: success},
  {title: "Standup", detail: "Zoom", day: 1, start: 9.5, end: 9.75,
   tone: info},
  {title: "Release planning", detail: "Room 1", day: 2, start: 10,
   end: 11.5, tone: warning},
  {title: "1:1 Jonas", day: 2, start: 10.5, end: 11, tone: rose},
  {title: "Focus time", detail: "No meetings", day: 2, start: 14, end: 17,
   tone: teal},
  {title: "Standup", detail: "Zoom", day: 3, start: 9.5, end: 9.75,
   tone: info},
  {title: "Customer call", detail: "Northlight", day: 3, start: 15, end: 16,
   tone: danger},
  {title: "Demo day", detail: "All hands", day: 4, start: 16, end: 17.5,
   tone: violet},
  {title: "Gym", day: 5, start: 10, end: 11.5, tone: success}]);

// The plan's tasks; `start` and `end` count days from the Monday a week
// before this one, and `depends_on` is a task's place here.
static GanttTasks tasks = GanttTasks.of([
  {name: "Research", owner: "Maya Okafor", start: 0, end: 5, progress: 1,
   tone: teal, depends_on: -1},
  {name: "Wireframes", owner: "Aiko Tanaka", start: 4, end: 10, progress: 1,
   tone: teal, depends_on: 0},
  {name: "Design system", owner: "Rosa Delgado", start: 8, end: 17,
   progress: 0.7, tone: teal, depends_on: 1},
  {name: "Core engine", owner: "Jonas Berg", start: 6, end: 20,
   progress: 0.55, tone: info, depends_on: 0},
  {name: "Platform backends", owner: "Daniel Mensah", start: 14, end: 26,
   progress: 0.2, tone: teal, depends_on: 3},
  {name: "Beta", start: 27, end: 27, progress: 0, tone: warning,
   depends_on: 4, milestone: true},
  {name: "Docs and launch", owner: "Priya Nair", start: 28, end: 36,
   progress: 0, tone: success, depends_on: 5}]);

// Day `day` of this month.
static cui_date this_month(int day) {
  cui_date date = cui_date_today();
  date.day = day;
  return date;
}

// The events of this month by day of the month: timed events at an hour,
// and bars across days off and trips.
static MonthEvents this_months_events(void) {
  MonthEvents events = MonthEvents.of([]);
  foreach (List event in %(
      ("Standup" 1 9 info) ("Board meeting" 2 12 danger)
      ("Customer call" 4 15 rose) ("Design review" 6 10 success)
      ("Lunch" 9 16 accent) ("Retro" 14 9 info) ("1:1" 16 12 danger)
      ("Demo" 24 11 warning) ("Planning" 26 14 teal))) {
    (String title, int day, float hour, Symbol tone) = event;
    events.push(cui_month_event.of(title: title, start: this_month(day),
                                   time: hour, tone: cui_tone.named(tone)));
  }
  foreach (List bar in %(("Offsite" 11 13 warning) ("Release" 21 21 violet)
                         ("Holiday" 19 21 success))) {
    (String title, int first, int last, Symbol tone) = bar;
    events.push(cui_month_event.of(
      title: title, start: this_month(first), end: this_month(last),
      all_day: true, tone: cui_tone.named(tone)));
  }
  return events;
}

static MonthEvents month_events = this_months_events();
// The month the calendar shows, unset for this one, and its selected day.
static cui_date month, picked;

// Today, counted as CUI counts days: from 1970-01-01, a Thursday.
static int today(void) => cui_date_to_days(cui_date_today());

// The Monday on or before day `day`.
static int monday_of(int day) => day - (day + 3) % 7;

// Moves the card CUI reports dropped from its column to its new place.
static void move_card(cui_kanban_move m) {
  Column from = board[m.from_column], to = board[m.to_column];
  to.ids.insert(m.to_index, from.ids.remove(from.ids.index(m.card)));
}

static void draw_card(Ui ui, int id) {
  (String title, String tag, String who, Symbol tone, int comments,
   int files, float progress) = cards[id];
  ui.kanban_card (clicked, id) {
    if (clicked) ui.toast(title);
    ui.badge(tag, tone: cui_tone.named(tone), size: sm);
    ui.text(title, font: medium, size: 13.5, line_height: 1.35);
    if (progress > 0 && progress < 1) ui.progress(progress, height: 4);
    ui.row (gap: 10, align: center, width: fill) {
      ui.avatar(who, size: 22);
      ui.spacer();
      if (files) {
        ui.icon(paperclip, 12, text_muted);
        ui.text(%"$files", size: 12, color: text_muted);
      }
      if (comments) {
        ui.icon(message_square, 12, text_muted);
        ui.text(%"$comments", size: 12, color: text_muted);
      }
      if (progress >= 1) ui.icon(circle_check, 14, success);
    }
  }
}

static void draw_board(Ui ui) {
  ui.kanban (moved, move, "board")
  foreach (Column column in board) {
    // The column declares `added`, so it is a block of its own.
    ui.kanban_column (added, column.name, column.ids.len(), dot: column.dot,
                      limit: column.limit, width: 264) {
      if (added) ui.toast("New card", description: column.name);
      foreach (int id in column.ids) draw_card(ui, id);
    }
  }
  if (moved) move_card(move);
}

static void draw_week(Ui ui) {
  int clicked = ui.week_calendar(
    "week", cui_date_from_days(monday_of(today())), week_events,
    start_hour: 8, end_hour: 19, height: 420);
  if (clicked >= 0)
    ui.toast(week_events[clicked].title,
             description: week_events[clicked].detail);
}

// What the toast of task `k` says: its length in days, or that it is a
// milestone.
static String task_length(int k) =>
  tasks[k].milestone ? "Milestone" : %"$(tasks[k].end - tasks[k].start) days";

static void draw_gantt(Ui ui) {
  int now = today(), origin = monday_of(now) - 7;
  int clicked = ui.gantt("plan", tasks, cui_date_from_days(origin), 42,
                         today: now - origin);
  if (clicked >= 0)
    ui.toast(tasks[clicked].name, description: task_length(clicked));
}

static void draw_month(Ui ui) {
  cui_month_result result = ui.month_calendar(
    "month", month, month_events, selected: &picked);
  if (result.event >= 0)
    ui.toast(month_events[result.event].title,
             description: "Opened from the month calendar");
}

void page_planning(Ui ui) {
  section(ui, "Kanban", "Drag cards within and between columns. Columns can "
                        "carry a work-in-progress limit.");
  draw_board(ui);
  section(ui, "Week calendar", "Drag events to move them in 15 minute "
                               "steps, or pull the bottom edge to resize.");
  draw_week(ui);
  section(ui, "Gantt", "Drag bars to reschedule, pull either end to change "
                       "the length. Arrows follow dependencies.");
  draw_gantt(ui);
  section(ui, "Month calendar", "Bars for days off and trips, timed events "
                                "in time order, +N more when a day is "
                                "full.");
  draw_month(ui);
}
