#pragma once

/*  state.x -- what the gallery's pages share

    The gallery is a port of CUI's own gallery, examples/gallery_ui.c in
    CUI's source. Each page keeps its own state in its file, so a page
    reads on its own and the browser can show one page at a time.
*/

import "x2cui" with App, CalEvents, Candles, CheckSteps, FeatureFlags,
  GanttTasks, KvPairs, MonthEvents, Offscreen, PlanSteps, PromptSuggestions,
  QueryFields, QueryNodes, Reactions, ScatterSeries, Series, Sources,
  SpeedActions, TextField, TocItems, TourSteps, TraceSpans, TraceTracks,
  TreeNodes, Ui, Vec2s, VizItems;

// The first pages, in the order of the sidebar.
enum {
  PAGE_OVERVIEW, PAGE_BUTTONS, PAGE_INPUTS, PAGE_SELECTION, PAGE_NAVIGATION,
  PAGE_OVERLAYS, PAGE_FEEDBACK, PAGE_DATA, PAGE_CHARTS, PAGE_COUNT
};

// A page of the gallery, as the sidebar lists it.
typedef struct Page {
  String name;
  String icon;
  void (*draw)(Ui ui);
} Page;

/** Shows the gallery's page `page`, one of the PAGE_ constants. */
void show_page(int page);

/** Opens the gallery's command palette. */
void open_palette(void);

/** Begins a section of a page: a heading, and a line under it when
    `description` is not NULL.
*/
void section(Ui ui, String title, String description) {
  // More room above a heading than below it, so it starts what follows.
  ui.column (gap: 4, pad_top: 18) {
    ui.heading(title, 4);
    if (description) ui.secondary(description);
  }
}
