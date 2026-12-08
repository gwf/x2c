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
static Array order;
static cui_table_sort order_sort = cui_table_sort.of(column: -1);
// A mask of the chosen options for each filter: Engine and Platform.
static ArrayInt filters = [0b101, 0, 0];
static TextField search = TextField.new(64);
static bool src_open = true, ui_open;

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
  section(ui, "Tree table", "Tree cells inside a table: disclosure, "
                            "indentation, totals.");
  tree_table(ui);
}

/* The data grid of `contributors`, which builds only the rows on screen,
   and a line under it. */
static void contributor_grid(Ui ui) {
  if (sort.column != order_sort.column ||
      sort.descending != order_sort.descending) {
    order = sorted_rows(sort);
    order_sort = sort;
  }
  ui.data_grid ("people", ROWS, first, last,
                columns: {"Name": 200, "Email": unsorted(196), "Team": 110,
                          "Commits": right(96), "Score": right(130)},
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

/* The indexes of `contributors` sorted by the clicked column, with rows
   that tie keeping their order in either direction. */
static Array sorted_rows(cui_table_sort sort) {
  Array rows = [];
  for (int i = 0; i < ROWS; i++) rows.push(i);
  Func key = %!(int row) => sort_key(contributors[row], sort.column);
  return sort.descending ? rows.reverse().sort_by(key).reverse()
                         : rows.sort_by(key);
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

// A table whose first column is a tree: a leaf passes NULL for its flag.
static void tree_table(Ui ui) {
  ui.table ("tree", columns: {"Name": unsorted(fill),
                              "Files": right(unsorted(80)),
                              "Size": right(unsorted(100))}) {
    ui.table_row (row) {
      ui.cell () ui.tree_cell("src", 0, true, src_open, folder);
      ui.cell_text("42");
      ui.cell_text("1.2 MB");
    }
    if (src_open) {
      ui.table_row (row) {
        ui.cell () ui.tree_cell("ui", 1, true, ui_open, folder);
        ui.cell_text("18");
        ui.cell_text("640 KB");
      }
      if (ui_open) ui.table_row (row) {
        ui.cell () ui.tree_cell("button.c", 2, false, NULL, file);
        ui.cell_text("1");
        ui.cell_text("24 KB");
      }
      ui.table_row (row) {
        ui.cell () ui.tree_cell("main.c", 1, false, NULL, file);
        ui.cell_text("1");
        ui.cell_text("8 KB");
      }
    }
    ui.table_row (row) {
      ui.cell () ui.tree_cell("README.md", 0, false, NULL, file_text);
      ui.cell_text("1");
      ui.cell_text("12 KB");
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
