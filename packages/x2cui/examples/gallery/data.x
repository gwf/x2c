#pragma once

/*  data.x -- the gallery's Data display page */

#include "state.x"

// The people in the table. A person is: name, email, role, status, and
// revenue, in the order of the table's columns, then the status's tone.
static List people = %(
  ("Jonas Berg" "jonas@northlight.io" "Owner" "Active" "\$12,384" success)
  ("Priya Nair" "priya@harbor.dev" "Admin" "Active" "\$9,846" success)
  ("Tomas Rivera" "tomas@kiln.app" "Editor" "Invited" "\$7,215" warning)
  ("Lena Fischer" "lena@fischer.dev" "Viewer" "Active" "\$3,127" success)
  ("Aiko Tanaka" "aiko@tanaka.design" "Editor" "Suspended" "\$1,962"
   danger));
static cui_table_sort sort;
// The selected person's place in `people`.
static int chosen = 1;

static bool src_open = true, components_open = true, assets_open;
static String chosen_file = "slider.c";

// A task is: title, label, and the label's tone.
static List tasks = %(("Write the release notes" "Docs" info)
                      ("Record the demo video" "Video" neutral)
                      ("Update the screenshots" "Docs" info)
                      ("Tag version 1.0" "Release" warning)
                      ("Post the announcement" "Blog" teal));
// The places in `tasks` in the order the list shows them.
static ArrayInt task_order = [0, 1, 2, 3, 4];

static bool free_open = true, renderer_open, motion_open;

// Seven sample invoices, repeated down the virtual list: amount and status.
static List invoices = %(("\$929.35" "Paid") ("\$603.14" "Paid")
                         ("\$1493.49" "Paid") ("\$1166.28" "Paid")
                         ("\$840.07" "Paid") ("\$1730.42" "Due")
                         ("\$1403.21" "Paid"));

/* The places in `people` in the table's order: sorted by the clicked
   column, with rows that tie keeping their order in either direction. */
static List sorted_people(void) {
  List order = %(0 1 2 3 4);
  Func key = %!(int k) => people[k][sort.column];
  return sort.descending ? order.reverse().sort_by(key).reverse()
                         : order.sort_by(key);
}

static void draw_people(Ui ui) {
  section(ui, "Table", "Sortable columns, row selection and components in "
                       "cells.");
  ui.table ("people", sort: &sort, selectable: true,
            columns: {"Name": fill, "Email": unsorted(grow(1.2)),
                      "Role": 110, "Status": 120,
                      "Revenue": right(unsorted(110))})
  ui.each (int k in sorted_people(), key: k)
  ui.table_row (row, selected: chosen == k) {
    if (row.clicked) chosen = k;
    (String name, String email, String role, String status, String revenue,
     Symbol tone) = people[k];
    ui.cell () {
      ui.avatar(name, size: 26);
      ui.text(name, font: medium, nowrap: true);
    }
    ui.cell () ui.text(email, color: text_secondary, nowrap: true);
    ui.cell_text(role);
    ui.cell () ui.badge(status, tone: cui_tone.named(tone), dot: true);
    ui.cell_text(revenue);
  }
}

// A leaf has no open state, so it passes NULL for the flag, and never
// opens, so its block is empty.
static void draw_files(Ui ui) {
  section(ui, "Tree view", NULL);
  ui.card (pad: 10, gap: 1)
  ui.tree ("src", src_open) {
    ui.tree ("components", components_open)
    foreach (String file in %("button.c" "dialog.c" "slider.c" "table.c")) {
      ui.tree (file, NULL, leaf: true, selected: file == chosen_file) {}
      if (ui.tree_clicked()) chosen_file = file;
    }
    ui.tree ("assets", assets_open)
    ui.tree ("logo.png", NULL, leaf: true, icon: image) {}
    ui.tree ("main.c", NULL, leaf: true) {}
  }
}

static void draw_meetings(Ui ui) {
  section(ui, "List", NULL);
  ui.card (pad: 8, gap: 2) {
    ui.list_item("Design review", avatar: "Jonas Berg",
                 subtitle: "Tomorrow at 10:00", trailing: "45m");
    ui.list_item("Release 1.0", avatar: "Priya Nair", subtitle: "Ship it",
                 trailing: "2h", selected: true);
    ui.list_item("Planning", avatar: "Tomas Rivera", subtitle: "Q1 roadmap",
                 trailing: "1h");
  }
}

// The rows carry their own edges: no card around them.
static void draw_tasks(Ui ui) {
  section(ui, "Reorderable list", "Drag a row. The others make room as you "
                                  "go.");
  ui.column (width: fill) {
    ui.reorder (changed, "tasks", task_order)
    for (int i = 0; i < task_order.len(); i++) {
      ui.reorder_item (i) {
        (String task, String label, Symbol tone) = tasks[task_order[i]];
        ui.text(task, nowrap: true, width: fill);
        ui.badge(label, tone: cui_tone.named(tone));
      }
    }
    if (changed) ui.toast("Order saved");
  }
}

static void draw_questions(Ui ui) {
  section(ui, "Accordion", NULL);
  ui.card (pad_y: 4, gap: 0) {
    ui.accordion ("Is it really dependency free?", free_open)
      ui.secondary("Yes. The core is plain C99. Windows uses Win32, macOS "
                   "uses Cocoa and Linux uses X11. Fonts and icons are "
                   "embedded.");
    ui.accordion ("Can I use my own renderer?", renderer_open)
      ui.secondary("CUI outputs vertices and draw commands. Port the 60 "
                   "line shader to Vulkan, Metal or Direct3D and you are "
                   "done.");
    ui.accordion ("Does it respect reduced motion?", motion_open)
      ui.secondary("Every animation has a reduced motion path that keeps "
                   "the final state and feedback.");
  }
}

static void draw_invoice(Ui ui, int i) {
  (String amount, String status) = invoices[i % invoices.len()];
  ui.row (height: 36, pad_x: 12, gap: 12) {
    ui.icon(file_text, 16, text_muted);
    ui.text(String.format("Invoice 2026-%05d", 10000 - i), nowrap: true,
            width: fill, tabular: true);
    ui.text(amount, size: 13, tabular: true, nowrap: true);
    ui.text(status, size: 12, color: text_muted, nowrap: true, width: 32);
  }
}

static void draw_groups(Ui ui) {
  static bool open[] = { true, true };
  section(ui, "Grouped invoices", "Click a month to fold its rows.");
  bool jump = ui.button("Go to last invoice", size: sm,
                        disabled: !open[0] && !open[1]);
  ui.table ("months", columns: {"Invoice": unsorted(fill),
                                "Amount": right(unsorted(100)),
                                "Status": unsorted(80)},
            height: 240, striped: true, compact: true) {
    int row_index = 0;
    for (int month = 0; month < 2; month++) {
      ui.table_group_row(open[month]);
      ui.cell_text(month ? "November" : "December");
      ui.cell_text(%"$(invoices.len()) invoices");
      ui.cell_text("");
      if (!open[month]) continue;
      int number = 10000 - month * invoices.len();
      foreach (List bill in invoices) {
        (String amount, String status) = bill;
        ui.table_row (row) {
          ui.cell_text(String.format("2026-%05d", number--));
          ui.cell_text(amount);
          ui.cell_text(status);
        }
        row_index++;
      }
    }
    if (jump) ui.table_reveal_row(row_index - 1);
  }
}

static void draw_invoices(Ui ui) {
  section(ui, "Virtual list", "Ten thousand rows. Only the visible ones are "
                              "built.");
  ui.card (pad: 6) {
    int first = 0, last = 0;
    ui.virtual_list ("big", 10000, 36, 220, first, last)
    for (int i = first; i < last; i++) draw_invoice(ui, i);
  }
}

void page_data(Ui ui) {
  draw_people(ui);
  ui.box (dir: grid, columns: 2, min_column_width: 260, gap: 16) {
    ui.column (gap: 12) draw_files(ui);
    ui.column (gap: 12) draw_meetings(ui);
  }
  draw_groups(ui);
  draw_tasks(ui);
  draw_questions(ui);
  draw_invoices(ui);
}
