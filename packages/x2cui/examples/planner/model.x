// One plan. Stable ids keep links, selections and undo independent of
// display order. The records hold immutable strings, so copying a plan
// copies everything needed to restore it.
#include "derive.x"
#include <math.h>

enum {
  CARDS = 48, LINKS = 96, HISTORY = 20,
  TITLE = 96, NOTE = 512, LABEL = 48,
  CARD_W = 188, CARD_H = 114,
  EDIT_TITLE = 1, EDIT_NOTE, EDIT_LINK, DRAG, ERASE
};

typedef struct Card {
  int id, group;
  int done;
  float x, y;
  String title, note;
} Card;
typedef struct Link {
  int id, from, to;
  String label;
} Link;
$derive(Card, <map>);
$derive(Link, <map>);

typedef struct Plan {
  Card cards[CARDS];
  Link links[LINKS];
  int count, edges;
} Plan;

module Plan plan;
module int selected, history;
module bool changed;
static int next_id, coalescing;
static Plan past[HISTORY];
static int previous[HISTORY];

module Card *card(int id) {
  for (int i = 0; i < plan.count; i++)
    if (plan.cards[i].id == id) return &plan.cards[i];
  return NULL;
}

module Link *edge(int id) {
  for (int i = 0; i < plan.edges; i++)
    if (plan.links[i].id == id) return &plan.links[i];
  return NULL;
}

module bool joined(int a, int b) {
  for (int i = 0; i < plan.edges; i++) {
    Link line = plan.links[i];
    if ((line.from == a && line.to == b) || (line.from == b && line.to == a))
      return true;
  }
  return false;
}

// A drag or a run of keystrokes is one undo step.
module void finish_edit(void) { coalescing = 0; }

module void remember(int action) {
  changed = true;
  if (action && action == coalescing) return;
  coalescing = action;
  if (history == HISTORY) {
    history--;
    memmove(past, past + 1, history * sizeof *past);
    memmove(previous, previous + 1, history * sizeof *previous);
  }
  previous[history] = selected;
  past[history++] = plan;
}

module void undo(void) {
  if (!history) return;
  finish_edit();
  plan = past[--history];
  selected = previous[history];
  changed = true;
}

module int add_card(float x, float y, int group, String title,
                    String note, bool done) {
  if (plan.count == CARDS) return 0;
  int id = ++next_id;
  plan.cards[plan.count++] = (Card){ id, group, done, x, y, title, note };
  return id;
}

module int connect_cards(int from, int to, String label) {
  if (plan.edges == LINKS || !card(from) || !card(to) ||
      from == to || joined(from, to)) return 0;
  int id = ++next_id;
  plan.links[plan.edges++] = (Link){ id, from, to, label };
  return id;
}

module void unlink_cards(int id) {
  Link *line = edge(id);
  if (!line) return;
  remember(ERASE);
  *line = plan.links[--plan.edges];
}

module void remove_card(int id) {
  Card *item = card(id);
  if (!item) return;
  remember(ERASE);
  for (int i = plan.edges - 1; i >= 0; i--) {
    Link line = plan.links[i];
    if (line.from == id || line.to == id) unlink_cards(line.id);
  }
  *item = plan.cards[--plan.count];
  if (id == selected) selected = plan.count ? plan.cards[0].id : 0;
}

module void arrange(bool narrow) {
  for (int i = 0; i < plan.count; i++) {
    int col = i % 3, row = i / 3;
    plan.cards[i].x = narrow ? row % 2 * 284 : col * 284;
    plan.cards[i].y = narrow ? (row / 2 * 3 + col) * 196 : row * 220;
  }
}

// Try changing the group or adding a third row of cards.
module void sample(bool narrow) {
  plan = (Plan){};
  next_id = history = 0;
  changed = false;
  finish_edit();
  int story = add_card(0, 0, 0, "Write feature",
    "Interview two local artists about their workshops.", true);
  int type = add_card(0, 0, 1, "Set type",
    "Try the opening spread with a pull quote.", false);
  int press = add_card(0, 0, 2, "Book press",
    "Confirm paper stock and reserve a print slot.", false);
  int art = add_card(0, 0, 0, "Choose photos",
    "Pick five portraits and check the credits.", true);
  int cover = add_card(0, 0, 1, "Build cover",
    "Carry the sea green from the lead photo into the masthead.", false);
  int send = add_card(0, 0, 2, "Send to print",
    "Check bleeds and send both PDFs to the printer.", false);
  connect_cards(story, type, "copy");
  connect_cards(type, cover, "layout");
  connect_cards(art, cover, "photos");
  connect_cards(cover, send, "proof");
  connect_cards(press, send, "slot");
  selected = type;
  arrange(narrow);
}

module String document(void) {
  Array cards = [], links = [];
  for (int i = 0; i < plan.count; i++) cards.push(plan.cards[i].to_map());
  for (int i = 0; i < plan.edges; i++) links.push(plan.links[i].to_map());
  Map data = {"cards": cards, "links": links};
  return Var.json(data);
}

// Read into a temporary plan. Never replace the user's file with a
// partial document if the ids or fields do not make sense.
static bool read_document(String text) {
  Map data = Json.parse(text);
  if (!(data["cards"] is <array>) || !(data["links"] is <array>))
    return false;
  Array cards = data["cards"], links = data["links"];
  if (cards.len() > CARDS || links.len() > LINKS) return false;
  foreach (Map row in cards) {
    Card item = Card.from_map(row);
    if (item.id <= 0 || item.id > 1000000000 || card(item.id) ||
        item.group < 0 || item.group > 2 || item.done < 0 || item.done > 1 ||
        item.title.len() >= TITLE || item.note.len() >= NOTE ||
        !isfinite(item.x) || !isfinite(item.y) ||
        fabs(item.x) > 1000000 || fabs(item.y) > 1000000) return false;
    plan.cards[plan.count++] = item;
    if (item.id > next_id) next_id = item.id;
  }
  foreach (Map row in links) {
    Link line = Link.from_map(row);
    if (line.id <= 0 || line.id > 1000000000 || card(line.id) ||
        edge(line.id) || line.label.len() >= LABEL || !card(line.from) ||
        !card(line.to) || line.from == line.to || joined(line.from, line.to))
      return false;
    plan.links[plan.edges++] = line;
    if (line.id > next_id) next_id = line.id;
  }
  return true;
}

module bool restore(String text) {
  Plan before = plan;
  int before_id = next_id;
  plan = (Plan){};
  next_id = 0;
  try {
    if (read_document(text)) {
      selected = plan.count ? plan.cards[0].id : 0;
      history = 0;
      finish_edit();
      changed = false;
      return true;
    }
  }
  catch %(?cause *details): { }
  plan = before;
  next_id = before_id;
  return false;
}

module bool save_plan(Path file) {
  try {
    Context local = auto Context.open_isolated();
    Path pending = file + ".new";
    // Leave the last good plan in place if writing a new copy fails.
    {
      File output = auto File.open(pending, "wx");
      String text = document();
      output.write_all(text, text.len());
      if (output.flush()) return false;
    }
    pending.move_to(file);
    return true;
  }
  catch %(io-fail *): return false;
  catch %(not-found *): return false;
}

module bool open_plan(Path file) {
  try return !file.exists() || restore(file.read_text());
  catch %(bad-arg *): return false;
  catch %(io-fail *): return false;
  catch %(not-found *): return false;
}
