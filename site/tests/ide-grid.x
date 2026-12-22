/* Disposable tree and grid checks using ordinary application events. */
import "x2cui" with App, Ui, TextField, TreeNodes;

int main(void) {
  App app = auto App.open(title: "Project", width: 640, height: 760);
  static bool root = true, docs, chosen, selected[24];
  static int cursor, commits, clicked = -1;
  static cui_table_sort sort = { -1, false };
  static TreeNodes nodes = TreeNodes.of([
    {parent: -1, first_child: 1, next_sibling: -1,
     flags: CUI_TREE_HAS_CHILDREN | CUI_TREE_OPEN},
    {parent: 0, first_child: -1, next_sibling: 2, flags: 0},
    {parent: 0, first_child: -1, next_sibling: -1, flags: 0}]);
  TextField names[24], notes[24];
  for (int i = 0; i < 24; i++) {
    names[i] = TextField.new(32);
    notes[i] = TextField.new(48);
    names[i].set(%"Task $i");
    notes[i].set("Draft");
  }
  while (app.frame()) {
    Ui ui = app.ui();
    ui.scroll (id: "project", width: fill, height: fill) {
      ui.tree ("Project", root) {
        ui.tree ("Docs", docs) {
          ui.tree ("Guide", NULL, leaf: true, selected: chosen) {}
          if (ui.tree_clicked()) chosen = true;
        }
        ui.tree ("Main", NULL, leaf: true) {}
        if (ui.tree_clicked()) chosen = false;
      }
      ui.label(chosen ? "Opened Guide" : "Opened Main");
      int node;
      static int activated = -1, selection_changes;
      static cui_grid_column columns[2] = {
        { .title = "Name", .width = 180 }, { .title = "Kind", .width = 120 }
      };
      ui.tree_table_begin("Files", columns, 2, nodes.data(), nodes.len(),
                          (cui_tree_table_opts){ .height = 160 });
        while ((node = ui.tree_table_row()) >= 0) {
          ui.tree_table_name(node == 0 ? "Source" : node == 1 ? "app.x" : "view.x", NULL);
          ui.grid_cell_text(node == 0 ? "Folder" : "File");
        }
      cui_tree_table_events events = ui.tree_table_end();
      if (events.activated >= 0) activated = events.activated;
      if (events.selection_changed) selection_changes++;
      ui.label(%"Activated $activated");
      ui.label(%"Selection changes $selection_changes");
      ui.data_grid ("Tasks", 24, first, last,
                    columns: {"ID": 72, "Task": unsorted(150), "Notes": unsorted(160)},
                    selected: selected, cursor: &cursor, sort: &sort, height: 190) {
        for (int row = first; row < last; row++) {
          int id = sort.descending ? 23 - row : row;
          if (ui.data_grid_row(row)) clicked = id;
          ui.grid_cell_text(%"$id");
          if (ui.data_grid_cell_edit(names[id])) commits++;
          ui.grid_cell () {
            if (ui.data_grid_edit(notes[id])) commits++;
          }
        }
      }
      ui.label(%"Commits $commits");
      ui.label(%"Clicked $clicked");
    }
  }
  return 0;
}
