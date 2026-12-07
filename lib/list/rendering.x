/*  rendering.x -- List rendering operations */

/* rendering

   A List renders flat when it fits in the rest of the line. Otherwise its
   elements follow one another, and each starts a new line when the current
   line is full or has run more than 40 columns past its indentation. */

static const int _WIDTH = 80;

/* One rendering: the output Buffer and whether elements write their `str`
   or their `repr`. */
static typedef struct Render {
  Buffer out;
  Symbol mode;
  Buffer scratch;
} Render;

/** Returns the human-readable display spelling.
    Elements are rendered with their own `str`, so a `String` element appears
    unquoted. The writer pads inside parentheses and breaks nested structure
    across lines at about 80 columns. Nil renders as `()`. The canonical
    result follows the active `String` pool chain, may already be owned by an
    ancestor, and remains live until its owning pool is released. Use
    `List.repr` when the text has to read back in.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
String List.str(List lst) {
  Buffer buf = auto Buffer.new();
  lst.write_str(buf);
  return buf;
}

/** Appends the display form using each element's `write_str`.
    `List.str` calls this to build its result. The display form has one space
    inside each parenthesis, as in `( a b )`, including when nested in another
    container. Destination padding is set to one during the write, then
    restored.
*/
Buffer List.write_str(List lst, Buffer out) {
  Buffer scratch = auto Buffer.new();
  Render r = {out, <str>, scratch};
  with (out.padding = 1) { _value(r, lst); }
  return out;
}

/** Returns syntax that can be read back in.
    This is the `%(...)` spelling of the same data. Elements are rendered with
    their own `repr`, so `String`s come back quoted and `Atom`s print as bare
    names, and `nil` renders as `()`. Long nested structure wraps at about 80
    columns. The canonical result follows the active `String` pool chain, may
    already be owned by an ancestor, and remains live until that owner is
    released.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
String List.repr(List lst) {
  Buffer buf = auto Buffer.new();
  lst.write_repr(buf);
  return buf;
}

/** Appends the re-readable spelling to the existing output. */
Buffer List.write_repr(List lst, Buffer out) {
  Buffer scratch = auto Buffer.new();
  Render r = {out, <repr>, scratch};
  _value(r, lst);
  return out;
}

static void _value(Render &r, Var elem) {
  Buffer out = r.out;
  if (out.pos >= _WIDTH - 1 || out.pos - out._indent > 40)
    out.newline_indent();
  if (elem is not <list>) _leaf(r, elem);
  else if (!elem.list()) _nil(out);
  else if (!_fits(r, elem)) _items(r, elem);
}

/* Writes a List's elements in turn, each rendered as `_value`
   does. Cells are immutable, so a chain cannot reach itself; a cycle through
   a mutable container in a car stops at that container's own guard. */
static void _items(Render &r, List lst) {
  Buffer out = r.out;
  if (out.pos - out.tabstop() > 5) out.newline_indent();
  _open(lst, out);
  for (List l = lst; l; l = l.cdr()) {
    _value(r, l.car());
    if (l.cdr()) out.write(" ");
  }
  _close(out);
}

/* A leaf that overflows the line is written again on the next one. */
static void _leaf(Render &r, Var elem) {
  Buffer out = r.out;
  size_t before = out.content.length, position = out.pos;
  _write_leaf(r, elem);
  size_t length = out.content.length - before;
  if (position + length <= _WIDTH) return;
  out.unwrite(length);
  out.newline_indent();
  _write_leaf(r, elem);
}

static void _nil(Buffer out) {
  if (out.pos + 2 > _WIDTH) out.newline_indent();
  out.write("()");
}

/* Writes a List flat when it fits in the rest of the line. Returns zero,
   having written nothing, when it does not fit. */
static int _fits(Render &r, List elem) {
  Buffer line = r.scratch.clear();
  line.padding = r.out.padding;
  Render flat = {.out = line, .mode = r.mode};
  _flat_items(flat, elem);
  if (r.out.pos + line.content.length > _WIDTH) return 0;
  r.out.write_buffer(line);
  return 1;
}

/* Writes into the fit-check buffer without wrapping. */
static void _flat(Render &r, Var elem) {
  if (elem is not <list>) _write_leaf(r, elem);
  else if (!elem.list()) r.out.write("()");
  else _flat_items(r, elem);
}

static void _flat_items(Render &r, List lst) {
  Buffer out = r.out;
  _open(lst, out);
  for (List l = lst; l; l = l.cdr()) {
    _flat(r, l.car());
    if (l.cdr()) out.write(" ");
  }
  _close(out);
}

static void _write_leaf(Render &r, Var elem) {
  if (r.mode == <str>) elem.write_str(r.out);
  else if (elem is <symbol>) Atom.write_repr(elem, r.out);
  else elem.write_repr(r.out);
}

/* Writes the opening delimiter and sets the padded column as the tabstop. */
static void _open(List lst, Buffer out) {
  out.write("(");
  if (lst.car() is not <list>) out.pad();
  out.push();
}

static void _close(Buffer out) {
  if (out[-1] != ')') out.pad();
  out.write(")");
  out.pop();
}
