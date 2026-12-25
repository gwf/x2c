#pragma once

/*  grid.x -- the gallery's Data grid page */

#include "random.x"

#include "state.x"

typedef struct Contributor {
  TextField name;
  String email, team;
  int commits;
  float score;
} Contributor;

$x2cui.collection(Contributors, Contributor);
$x2cui.records(Contributor, Contributors);
$x2cui.record(Contributor);

enum { ROWS = 2000 };
static Contributors contributors = invent_contributors(ROWS);
static bool selected[ROWS];
static cui_table_sort sort = cui_table_sort.of(column: 3, descending: true);
// The rows of `contributors` in the grid's order, and the sort it follows.
static Array order = [];
static cui_table_sort order_sort = cui_table_sort.of(column: -1);
// A mask of the chosen options for each filter: Engine and Platform.
static ArrayInt filters = [0b101, 0, 0];
static TextField search = TextField.new(64);

void page_grid(Ui ui) {
  section(ui, "Filter bar", "Chips for active filters, values in a list, "
                            "and a search.");
  ui.filter_bar("filters", [
    {name: "Team", icon: users,
     options: ["Engine", "Design", "Platform", "Docs", "Growth"]},
    {name: "Status", icon: circle_dot, options: ["Active", "Away", "Invited"]},
    {name: "Role", icon: key_round, options: ["Owner", "Admin", "Member"]}],
    filters, search);
  section(ui, "Data grid", "2,000 rows, virtualized. Sort, resize columns, "
                           "select with Shift and Ctrl, edit names with a "
                           "double click.");
  contributor_grid(ui);
  section(ui, "Tree table",
          "Drag rows to reorder files or move them into a folder. "
          "Right-click or press Shift+F10 for the file menu.");
  tree_table(ui);
}

/* The data grid of `contributors`, which builds only the rows on screen,
   and a line under it. */
static void contributor_grid(Ui ui) {
  if (sort.column != order_sort.column ||
      sort.descending != order_sort.descending) {
    sort_rows();
    order_sort = sort;
  }
  ui.data_grid ("people", ROWS, first, last,
                columns: {"Name": 200, "Email": unsorted(196), "Team": 110,
                          "Commits": descending_first(right(96)),
                          "Score": descending_first(right(130))},
                height: 420, selected: selected, sort: &sort)
  for (int row = first; row < last; row++) {
    Contributor *c = contributors[(int) order[row]];
    ui.data_grid_row(row);
    ui.grid_cell () {
      ui.avatar(c.name.text(), size: 24);
      ui.data_grid_edit(c.name);
    }
    ui.grid_cell_text(c.email);
    ui.grid_cell () ui.badge(c.team);
    ui.grid_cell_text(%"$(c.commits)");
    ui.grid_cell () {
      ui.progress(c.score / 100, width: 70, height: 5);
      ui.text(String.format("%.1f", c.score),
              tabular: true, size: 13, color: text_secondary);
    }
  }
  ui.muted(any_selected() ? "Rows selected. Press Esc to clear."
                          : "Click a row, Shift+click to select a range, "
                            "Ctrl+A for all.");
}

/* Start in contributor order so tied rows keep that order in either
   direction. */
static void sort_rows(void) {
  order.clear();
  for (int i = 0; i < ROWS; i++) order.push(i);
  Func key = %!(int row) => sort_key(contributors[row], sort.column);
  if (sort.descending) order.reverse().sort_by(key).reverse();
  else order.sort_by(key);
}

// The value the grid sorts contributor `c` by in `column`.
static Var sort_key(Contributor *c, int column) {
  switch (column) {
    case 0: return c.name.text();
    case 2: return c.team;
    case 3: return c.commits;
    default: return c.score;
  }
}

// Whether any row of the grid is selected.
static bool any_selected(void) {
  for (int row = 0; row < ROWS; row++)
    if (selected[row]) return true;
  return false;
}

// A move relinks the nodes. Each index still names the same file.
static void tree_table(Ui ui) {
  static List files = %(("src" "") ("ui" "") ("button.c" "24 KB")
                        ("slider.c" "18 KB") ("main.c" "8 KB")
                        ("README.md" "12 KB"));
  static TreeNodes nodes = TreeNodes.of([
    {parent: -1, first_child: 1, next_sibling: 5, flags: CUI_TREE_OPEN},
    {parent: 0, first_child: 2, next_sibling: 4, flags: CUI_TREE_OPEN},
    {parent: 1, first_child: -1, next_sibling: 3},
    {parent: 1, first_child: -1, next_sibling: -1},
    {parent: 0, first_child: -1, next_sibling: -1},
    {parent: -1, first_child: -1, next_sibling: -1}]);
  static int root, cursor;
  int node;
  cui_tree_table_events events;
  ui.tree_table ("files", [
      {title: "Name", width: 320}, {title: "Size", width: 100, align: right}],
    nodes, root: root, cursor: &cursor, guides: true, height: 270,
    draggable: true, events: events)
    while ((node = ui.tree_table_row()) >= 0) {
      (String name, String size) = files[node];
      ui.tree_table_name(name, size == "" ? folder : file);
      ui.grid_cell_text(size);
    }
  if (events.drop_count) {
    root = nodes.move(root, events);
    if (events.drop_where == CUI_TREE_DROP_INSIDE)
      nodes[events.drop_target].flags |= CUI_TREE_OPEN;
  }
  ui.tree_table_menu ("files", node) {
    String name = files[node][0];
    ui.menu_label(name);
    if (ui.menu_item("Copy name", icon: copy)) ui.set_clipboard_text(name);
    if (nodes[node].first_child >= 0) {
      bool expanded = nodes[node].flags & CUI_TREE_OPEN;
      if (ui.menu_item(expanded ? "Collapse" : "Expand"))
        nodes[node].flags ^= CUI_TREE_OPEN;
    }
  }
}

/* `count` invented contributors, the same on every run, so neighbouring
   rows differ but each shot of the page matches the last. */
static Contributors invent_contributors(int count) {
  Array first = ["Maya", "Priya", "Jonas", "Lena", "Sam", "Tomas", "Aiko",
                 "Daniel", "Rosa", "Omar", "Elif", "Ben", "Nora", "Kwame",
                 "Hana", "Felix"];
  Array last = ["Okafor", "Nair", "Berg", "Fischer", "Whitfield", "Rivera",
                "Tanaka", "Mensah", "Delgado", "Haddad", "Kaya", "Carter",
                "Lindqvist", "Asante", "Novak", "Moreau"];
  Array teams = ["Engine", "Design", "Platform", "Docs", "Growth"];
  Random dice = Random.new(7);
  Contributors all = Contributors.of([]);
  for (int i = 0; i < count; i++) {
    String given = dice.choice(first), family = dice.choice(last);
    all.push(Contributor.of(
      name: TextField.of(%"$given $family", 48),
      email: %"$given.$(family[:1])$(10 + dice.below(90))@cui.dev".lower(),
      team: dice.choice(teams), commits: 12 + dice.below(1400),
      score: dice.below(1000) / 10.0));
  }
  return all;
}
