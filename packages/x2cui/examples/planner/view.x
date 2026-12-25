// Both the board and the grouped list edit the same plan.
#include <stdlib.h>

enum { BOARD, GROUPS, DETAILS };
static List groups = %("Editorial" "Design" "Print");
static cui_tone tones[] = { CUI_TONE_TEAL, CUI_TONE_VIOLET, CUI_TONE_WARNING };

module int page;
module bool narrow;
module bool unreadable, write_failed;
static bool fit = true;
static cui_control_size size;
static cui_node_view view;
static int target, editing, editing_link;
static TextField title = TextField.new(TITLE);
static TextField note = TextField.new(NOTE);
static TextField caption = TextField.new(LABEL);

static String name(Card *item) =>
  item.title.len() ? item.title : "Untitled card";

static void inspect(int id) {
  if (!card(id)) return;
  if (selected != id) {
    finish_edit();
    target = 0;
  }
  selected = id;
  if (narrow) page = DETAILS;
}

static void inspect_link(Link *line) {
  inspect(line.from);
  target = line.to;
  editing_link = 0;
}

static void add(float x, float y, int from) {
  if (plan.count == CARDS || (from && plan.edges == LINKS)) return;
  remember(0);
  int id = add_card(x, y, 0, "New card", "", false);
  if (from) connect_cards(from, id, "");
  inspect(id);
}

static cui_rect bounds(void) {
  if (!plan.count) return (cui_rect){ 0, 0, CARD_W, CARD_H };
  float left = plan.cards[0].x, right = left;
  float top = plan.cards[0].y, bottom = top;
  for (int i = 1; i < plan.count; i++) {
    left = fmin(left, plan.cards[i].x);
    right = fmax(right, plan.cards[i].x);
    top = fmin(top, plan.cards[i].y);
    bottom = fmax(bottom, plan.cards[i].y);
  }
  return (cui_rect){ left, top, right - left + CARD_W, bottom - top + CARD_H };
}

static void fit_view(cui_rect area) {
  cui_rect box = bounds();
  float pad = narrow ? 20 : 58;
  float zoom = fmin((area.w - pad) / box.w, (area.h - pad) / box.h);
  view.zoom = fmin(1.1, fmax(0.1, zoom));
  view.x = (area.w - box.w * view.zoom) / 2 - box.x * view.zoom;
  view.y = (area.h - box.h * view.zoom) / 2 - box.y * view.zoom;
  fit = false;
}

static void board_events(Ui ui) {
  int id, from, to;
  float x, y;
  while (ui.board_item_deleted(id)) remove_card(id);
  while (ui.board_link_removed(id)) unlink_cards(id);
  while (ui.board_link_created(from, to)) {
    if (!card(from) || !card(to) || joined(from, to)) continue;
    if (plan.edges == LINKS) {
      ui.toast("No room for more links");
      continue;
    }
    remember(0);
    int link = connect_cards(from, to, "");
    if (link) {
      // Leave the new arrow in view, including on a phone. Details is
      // ready to edit its label when the user opens it.
      inspect_link(edge(link));
      page = BOARD;
    }
  }
  while (ui.board_link_dropped(from, x, y))
    if (card(from)) add(x - CARD_W / 2, y - CARD_H / 2, from);
  while (ui.board_activated(id, x, y)) {
    if (id < 0) add(x - CARD_W / 2, y - CARD_H / 2, 0);
    else inspect(id);
  }
}

static void board_card(Ui ui, Card *item) {
  cui_rect rect = { item.x, item.y, CARD_W, CARD_H };
  ui.board_item (item.id, rect, tone: tones[item.group], fixed_size: true,
                 border_width: item.id == selected ? 2 : 1, pad: 12) {
    ui.column (width: fill, gap: 5) {
      ui.row (align: center, width: fill) {
        ui.badge(groups[item.group], tone: tones[item.group], size: sm);
        ui.spacer();
        if (ui.icon_button(pencil, size: sm, variant: ghost,
                           tooltip: "Edit card")) inspect(item.id);
      }
      ui.text(name(item), font: medium, size: 16, width: fill, nowrap: true);
      bool done = item.done;
      if (ui.checkbox("Done", done)) {
        remember(0);
        item.done = done;
      }
    }
  }
  if (item.x != rect.x || item.y != rect.y) {
    remember(DRAG);
    item.x = rect.x;
    item.y = rect.y;
  }
}

static void board(Ui ui) {
  cui_rect area = ui.get_rect(ui.make_id("plan"));
  static float width, height;
  if (area.w > 0 && area.h > 0 &&
      (fit || width != area.w || height != area.h)) {
    fit_view(area);
    width = area.w;
    height = area.h;
  }
  static int last_item, last_line;
  int hit = 0, wire = 0;
  ui.board ("plan", view, height: fill, snap: 8, min_zoom: 0.1f) {
    board_events(ui);
    for (int i = 0; i < plan.count; i++) {
      Card *item = &plan.cards[i];
      board_card(ui, item);
      if (ui.board_selected(item.id)) hit = item.id;
    }
    for (int i = 0; i < plan.edges; i++) {
      Link line = plan.links[i];
      if (ui.board_link(line.id, line.from, line.to, label: line.label,
                        path: curve, end_cap: arrow, tone: info))
        wire = line.id;
    }
  }
  // Ignore a board selection that predates a tap in the inspector.
  if (hit && hit != last_item) {
    selected = hit;
    target = 0;
  }
  if (wire && wire != last_line) inspect_link(edge(wire));
  last_item = hit;
  last_line = wire;

  cui_board_target at;
  ui.board_menu ("plan", at) {
    if (card(at.item)) {
      if (ui.menu_item("Edit card", icon: pencil)) inspect(at.item);
      if (ui.menu_item("Delete card", icon: trash_2)) remove_card(at.item);
    } else if (edge(at.link)) {
      if (ui.menu_item("Edit link", icon: pencil)) inspect_link(edge(at.link));
      if (ui.menu_item("Remove link", icon: trash_2)) unlink_cards(at.link);
    } else if (ui.menu_item("Add card", icon: plus,
                            disabled: plan.count == CARDS))
      add(at.x - CARD_W / 2, at.y - CARD_H / 2, 0);
  }
}

static void task_list(Ui ui) {
  static bool open[] = { true, true, true };
  ui.table ("groups", columns: {"Card": unsorted(fill),
                                "Status": unsorted(104)},
            selectable: true, height: fill) {
    for (int group = 0; group < 3; group++) {
      int count = 0, done = 0;
      for (int i = 0; i < plan.count; i++)
        if (plan.cards[i].group == group) {
          count++;
          done += plan.cards[i].done;
        }
      ui.table_group_row(open[group]);
      ui.cell_text(groups[group]);
      ui.cell_text(%"$done of $count");
      if (!open[group]) continue;
      for (int i = 0; i < plan.count; i++) {
        Card *item = &plan.cards[i];
        if (item.group != group) continue;
        ui.id (item.id)
        ui.table_row (row, selected: item.id == selected) {
          if (row.clicked) inspect(item.id);
          ui.cell_text(name(item));
          ui.cell () {
            bool tick = item.done;
            if (ui.checkbox("Done", tick)) {
              remember(0);
              item.done = tick;
            }
          }
        }
      }
    }
  }
}

// The same controls create and edit a link without dragging a handle.
static void links(Ui ui, Card *item) {
  if (plan.count < 2) {
    ui.secondary("Add another card to connect it.");
    return;
  }
  Array choices = auto [];
  int ids[CARDS], index = -1;
  Link *line = NULL;
  for (int i = 0; i < plan.count; i++) {
    Card *other = &plan.cards[i];
    if (other == item) continue;
    int j = choices.len();
    ids[j] = other.id;
    if (other.id == target) index = j;
    choices.push(%"#$(other.id)  $(name(other))");
  }
  if (ui.select("destination", choices.list(), index, label: "Other card",
                placeholder: "Choose a card", width: fill))
    target = index >= 0 ? ids[index] : 0;

  for (int i = 0; i < plan.edges; i++) {
    Link *here = &plan.links[i];
    if ((here.from == item.id && here.to == target) ||
        (here.to == item.id && here.from == target)) line = here;
  }
  int key = line ? line.id : -target;
  if (key != editing_link) {
    editing_link = key;
    caption.set(line ? line.label : "");
    finish_edit();
  }
  ui.id (key) {
    int flags = ui.input("label", caption, label: "Link label", width: fill,
                         placeholder: "Optional", size: size,
                         disabled: index < 0);
    if (line) {
      if (flags & CUI_CHANGED) {
        remember(EDIT_LINK);
        line.label = caption.text();
      }
      if (ui.button("Remove link", icon: x, size: size, full_width: true))
        unlink_cards(line.id);
    } else if (ui.button("Link cards", icon: link, size: size,
                         full_width: true,
                         disabled: index < 0 || plan.edges == LINKS)) {
      remember(0);
      connect_cards(item.id, target, caption.text());
    }
  }
  for (int i = 0; i < plan.edges; i++) {
    Link wire = plan.links[i];
    bool out = item.id == wire.from;
    if (!out && wire.to != item.id) continue;
    int other = out ? wire.to : wire.from;
    String direction = out ? "To" : "From";
    ui.id (wire.id)
    if (ui.list_item(%"$direction  $(name(card(other)))",
                     subtitle: wire.label, icon: arrow_right,
                     selected: target == other))
      target = other;
  }
}

static void inspector(Ui ui) {
  Card *item = card(selected);
  if (!item) {
    ui.empty_state("No cards", icon: layers,
                   description: "Add a card to start a new plan.");
    return;
  }
  if (editing != selected) {
    editing = selected;
    editing_link = 0;
    title.set(item.title);
    note.set(item.note);
    caption.set("");
  }
  ui.scroll (id: "details", gap: 12, height: fill, width: fill, pad: 4)
  ui.id (selected) {
    ui.row (width: fill, align: center) {
      ui.heading("Card details", 4);
      ui.spacer();
      ui.badge(%"#$(item.id)", size: sm);
    }
    if (ui.input("title", title, label: "Title", width: fill, size: size,
                 placeholder: "Untitled card") & CUI_CHANGED) {
      remember(EDIT_TITLE);
      item.title = title.text();
    }
    if (ui.textarea("note", note, label: "Notes", width: fill,
                    height: 78, placeholder: "Add a note") & CUI_CHANGED) {
      remember(EDIT_NOTE);
      item.note = note.text();
    }
    ui.inspector ("fields", label_width: 80) {
      int group = item.group;
      if (ui.prop_enum("Group", groups, group)) {
        remember(0);
        item.group = group;
      }
      bool done = item.done;
      if (ui.prop_bool("Done", done)) {
        remember(0);
        item.done = done;
      }
    }
    ui.separator();
    ui.heading("Connections", 4);
    links(ui, item);
    ui.separator();
    if (ui.button("Delete card", icon: trash_2, full_width: true,
                  size: size, color: danger)) {
      remove_card(selected);
      if (narrow) page = GROUPS;
    }
  }
}

static void header(Ui ui) {
  int done = 0;
  for (int i = 0; i < plan.count; i++) done += plan.cards[i].done;
  ui.row (width: fill, align: center, gap: 8) {
    if (!narrow) ui.badge("01", tone: accent, solid: true);
    ui.heading(ui.viewport_size().x < 360 ? "Journal" : "Studio Journal",
               narrow ? 4 : 3);
    ui.spacer();
    bool key = !ui.wants_keyboard() && (ui.key_mods() & CUI_MOD_PRIMARY)
               && ui.key_pressed(CUI_KEY_Z);
    bool back = narrow
      ? ui.icon_button(undo_2, tooltip: "Undo", size: size, disabled: !history)
      : ui.button("Undo", icon: undo_2, size: size, disabled: !history);
    if (back || (key && history)) {
      undo();
      editing = target = 0;
      fit = true;
    }
    if (ui.button("Add card", icon: plus, size: size, variant: primary,
                  disabled: plan.count == CARDS)) {
      cui_rect box = bounds();
      add(box.x, box.y + box.h + 70, 0);
      fit = true;
    }
  }
  ui.row (align: center, width: fill, gap: 12) {
    ui.secondary(%"$done of $(plan.count) done");
    ui.progress(plan.count ? (float) done / plan.count : 0, height: 5,
                tone: teal, width: fill);
    if (!narrow) ui.secondary(%"$(plan.edges) links");
  }
  if (unreadable || write_failed)
    ui.text(unreadable ? "Could not read this plan. Saving disabled."
                       : "Could not save changes.", color: danger);
}

// Keep the point at the center of the board still while zooming.
static void zoom(Ui ui, float factor) {
  cui_rect area = ui.get_rect(ui.make_id("plan"));
  float scale = fmax(0.1, fmin(4, view.zoom * factor));
  view.x = area.w / 2 + (view.x - area.w / 2) * scale / view.zoom;
  view.y = area.h / 2 + (view.y - area.h / 2) * scale / view.zoom;
  view.zoom = scale;
}

static void workspace(Ui ui) {
  ui.row (width: fill, align: center, gap: 8) {
    if (narrow)
      ui.segmented("page", %("Board" "Groups" "Details"), page,
                   size: size, full_width: true);
    else {
      ui.segmented("page", %("Board" "Groups"), page,
                   icons: [git_branch, list_checks], size: size);
      ui.spacer();
      if (page == BOARD && ui.button("Arrange", icon: grid_3x3,
                                     size: size, disabled: !plan.count)) {
        remember(0);
        arrange(false);
        fit = true;
      }
    }
  }
  if (page == DETAILS) inspector(ui);
  else if (page == GROUPS) task_list(ui);
  else {
    board(ui);
    ui.row (width: fill, align: center, gap: 6) {
      if (!narrow) {
        ui.text("Drag cards to move them or pull a handle to connect.",
                width: fill, nowrap: true, color: text_secondary);
      } else {
        if (ui.button("Arrange", size: size, disabled: !plan.count)) {
          remember(0);
          arrange(true);
          fit = true;
        }
        ui.spacer();
      }
      if (ui.icon_button(minus, size: size, tooltip: "Zoom out"))
        zoom(ui, 0.8f);
      if (!narrow || ui.viewport_size().x > 360)
        ui.text(String.format("%.0f%%", view.zoom * 100),
                width: 44, align: center, tabular: true);
      if (ui.icon_button(plus, size: size, tooltip: "Zoom in"))
        zoom(ui, 1.25f);
      if (ui.button("Fit", size: size, tooltip: "Show every card"))
        fit = true;
    }
  }
}

module void draw(Ui ui) {
  int old_page = page;
  bool compact = ui.viewport_size().x < 880;
  if (compact != narrow) {
    narrow = compact;
    if (!narrow && page == DETAILS) page = BOARD;
    fit = true;
  }
  bool touch = narrow || getenv("X2C_TOUCH") != NULL;
  size = touch ? CUI_SIZE_LG : CUI_SIZE_MD;
  int pad = narrow ? 12 : 22;
  ui.column (width: fill, height: fill, gap: 12, pad: pad, bg: background) {
    header(ui);
    if (narrow) workspace(ui);
    else ui.row (width: fill, height: fill, align: start, gap: 18) {
      ui.column (width: fill, height: fill, gap: 12) workspace(ui);
      ui.card (width: 306, height: fill, pad: 12) inspector(ui);
    }
  }
  if (changed || old_page != page || (fit && page == BOARD))
    ui.request_redraw();
  if (!ui.mouse_down(left) && !ui.wants_keyboard()) finish_edit();
}
