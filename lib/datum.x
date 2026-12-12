/*  datum.x -- values as Lisp reader text

    Copyright (c) 2026 Gary William Flake.

    A datum is a value spelled in the Lisp reader grammar: proper Lists,
    bare Symbols and Atoms, Strings, and numbers. An interface file is plain
    data. A value crossing to or from the project meta helper also carries
    the rest of what a compile-time value can be, as tagged Lists the reader
    reads back. The compiler and the helper both frame their messages with
    this file, so private frames additionally carry process-local Token
    addresses that ordinary datum text rejects.
*/

#pragma once
#include "x2c.x"
#include "datum-reader.x"

#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// frames

/* Writes `value` to `out` as one private process frame, its tagged datum's
   length in decimal and a newline before it, and returns 1, or writes
   nothing and returns 0 for a value the grammar cannot spell. A frame may
   carry borrowed Token addresses between trusted process peers. */
int Buffer.write_datum_frame(Buffer out, Var value) {
  Buffer body = auto Buffer.new();
  return out.write_datum_frame_with(body, value);
}

/* Writes `value` to `out` as one frame using reusable scratch `body`.
   Returns 1, or writes nothing and returns 0 when `value` cannot spell. */
int Buffer.write_datum_frame_with(Buffer out, Buffer body, Var value) {
  body.clear();
  if (!_write_datum(body, value, 1, 1)) return 0;
  out.printf("%zu\n", body.len());
  out.write_buffer(body);
  return 1;
}

// writing

/* Writes `value` to `out` as reader text and returns 1, or returns 0 for a
   value the grammar cannot spell. With `tagged`, the tagged spellings are
   written too, except for process-local Token addresses; without it, only
   plain data is. */
int Buffer.write_datum(Buffer out, Var value, int tagged) =>
  _write_datum(out, value, tagged, 0);

static int _write_datum(
  Buffer out, Var value, int tagged, int token_addresses) {
  if (value is <list>)
    return _write_list(out, value, tagged, token_addresses);
  if (tagged && value.is_null()) out.write("(x2c.null)");
  else if (tagged && value is void) out.write("(x2c.void)");
  else if (tagged && value is <symbol> && !value.symbol())
    out.write("(x2c.symbol0)");
  else if (value.is_atom()) return _write_atom(out, value, tagged);
  else if (value is <string>) out.write(value.repr());
  /* A floating value is always tagged: `%g` spells 2.0 as `2` and -0.0
     as `-0`, which read back as integers. */
  else if (tagged && (value.is_floating() ||
                      (value.is_integer() && value is not <i32>)))
    _write_number(out, value);
  else if (value.is_integer()) out.printf("%ld", value.integer());
  else if (value.is_floating()) out.printf("%.17g", value.floating());
  else if (tagged && value is <array>)
    return _write_array(out, value, token_addresses);
  else if (tagged && value is <map>)
    return _write_map(out, value, token_addresses);
  else if (tagged && token_addresses && value is <token>)
    out.printf("(x2c.token %llu)", (unsigned long long) (uintptr_t) value.pointer());
  else return 0;
  return 1;
}

/* Reads the private process frame at the start of `input` into `value` and
   sets `used` to its size, restoring any borrowed Token addresses. Returns
   0 while `input` holds no complete frame.

   Raises: `<incomplete>` or `<malformed>` for a frame that is not one
   datum. */
int String.read_datum_frame(String input, size_t &used, Var &value) =>
  input ? _read_frame_bytes(input, input.len(), used, value) : 0;

/* Reads one frame at `pos` in `input` into `value` and advances `pos` past
   it, compacting `input` when empty or once `pos` reaches 65536. Returns 0
   while `input` holds no complete frame.

   Raises: `<incomplete>` or `<malformed>` for a frame that is not one
   datum. */
int Buffer.read_datum_frame(Buffer input, size_t &pos, Var &value) {
  if (!input || pos >= input.len()) return 0;
  const char *bytes = (const char *) input.content.bytes + pos;
  size_t used = 0;
  if (!_read_frame_bytes(bytes, input.len() - pos, used, value)) return 0;
  pos += used;
  if (pos >= input.len()) {
    input.clear();
    pos = 0;
  }
  else if (pos >= 65536) {
    size_t rest = input.len() - pos;
    char *base = (char *) input.content.bytes;
    memmove(base, base + pos, rest);
    input.content.truncate(rest);
    input.pos = input._indent = 0;
    pos = 0;
  }
  return 1;
}

// reading

/* Reads the datum at `cursor` in `text` into `out`, decoding the ordinary
   tagged spellings `Buffer.write_datum` makes, and advances `cursor` past
   it. Process-local Token addresses are malformed. Returns 0 at the end of
   `text`.

   Raises: `<incomplete>` or `<malformed>` for text that is not a datum. */
int String.read_datum(String text, unsigned &cursor, Var &out) =>
  _read_datum(text, cursor, out, 0);

static int _read_datum(
  String text, unsigned &cursor, Var &out, int token_addresses) {
  Var value = void;
  if (text.read_lisp_form(cursor, value) != <value>) return 0;
  out = _decode(value, token_addresses);
  return 1;
}

// compile-time results

/* Returns why the compile-time result `value` cannot become data in the
   program, as `(MESSAGE (NOTE))`, or NULL: it holds a compiler address,
   contains itself, or holds one Array or Map twice. `marks` holds 1 for
   an Array or Map being checked and 2 for one already checked. */
List Var.independent_data_problem(Var value, Map marks) {
  if (value.is_pointer() && value.u64)
    return %("compile-time result is a compiler address"
             ("return data built from the pointed-to values instead"));
  if (value is <list>) return _items_problem(value, marks);
  if (value is not <array> && value is not <map>) return NULL;
  ulong address = (ulong) value.u64;
  if (address in marks)
    return %($(marks[address] == 1
                 ? "compile-time result contains itself"
                 : "compile-time result holds one collection twice")
             ("each Array and Map in a result is built separately"));
  marks[address] = 1;
  List problem = _items_problem(value, marks);
  if (!problem) marks[address] = 2;
  return problem;
}

static int _read_frame_bytes(
  const char *bytes, size_t size, size_t &used, Var &value) {
  const char *newline = memchr(bytes, '\n', size);
  if (!newline || newline == bytes) return 0;
  size_t header = (size_t) (newline - bytes), length = 0;
  for (size_t i = 0; i < header; i++) {
    char ch = bytes[i];
    if (ch < '0' || ch > '9')
      raise %(malformed (frame $(String.new_len(bytes, (int) header))));
    size_t digit = (size_t) (ch - '0');
    if (length > (SIZE_MAX - digit) / 10)
      raise %(malformed (frame $(String.new_len(bytes, (int) header))));
    length = length * 10 + digit;
  }
  if (size - header - 1 < length) return 0;
  if (length > INT_MAX - 1)
    raise %(malformed (frame $(String.new_len(bytes, (int) header))));
  String frame = String.new_len(newline + 1, (int) length);
  unsigned cursor = 0;
  value = void;
  if (!_read_datum(frame, cursor, value, 1)) raise %(malformed (frame $frame));
  used = header + 1 + length;
  return 1;
}

static int _write_list(
  Buffer out, List list, int tagged, int token_addresses) {
  int quoted = tagged && _tag_headed(list);
  out.write(quoted ? "(x2c.quote (" : "(");
  for (List p = list; p; p = p.cdr()) {
    if (!_write_datum(out, p.car(), tagged, token_addresses)) return 0;
    if (p.cdr()) out.write_char(' ');
  }
  out.write(quoted ? "))" : ")");
  return 1;
}

static int _write_array(Buffer out, Array array, int token_addresses) {
  out.write("(x2c.array");
  foreach (Var item in array) {
    out.write_char(' ');
    if (!_write_datum(out, item, 1, token_addresses)) return 0;
  }
  out.write_char(')');
  return 1;
}

static int _write_map(Buffer out, Map map, int token_addresses) {
  out.write("(x2c.map");
  foreach (Var (key, item) in map) {
    out.write(" (");
    if (!_write_datum(out, key, 1, token_addresses)) return 0;
    out.write_char(' ');
    if (!_write_datum(out, item, 1, token_addresses)) return 0;
    out.write_char(')');
  }
  out.write_char(')');
  return 1;
}

/* tagged spellings

   A tagged datum spells the other values as Lists: `(x2c.void)`,
   `(x2c.null)`, `(x2c.symbol0)`, `(x2c.atom "text")` and
   `(x2c.symbol "text")` for a spelling that is not bare,
   `(x2c.number TAG "text")` for a number the reader would not give back
   with its own family, `(x2c.array ITEM ...)`, and
   `(x2c.map (KEY VALUE) ...)`. Private frames additionally use
   `(x2c.token N)` for a borrowed compiler Token address. A List whose head
   is one of these tags is written as `(x2c.quote LIST)`. */

/* Whether `list` has a tag for its head, which a tagged datum would
   misread. */
static int _tag_headed(List list) {
  if (!list) return 0;
  Var head = list.car();
  if (!head.is_atom()) return 0;
  String text = head.str();
  if (!text.startswith("x2c.")) return 0;
  foreach (String tag in %("x2c.void" "x2c.null" "x2c.symbol0" "x2c.atom"
                         "x2c.symbol" "x2c.number" "x2c.array" "x2c.map"
                         "x2c.token" "x2c.quote"))
    if (text == tag) return 1;
  return 0;
}

/* An Atom or Symbol is bare when the reader gives its spelling back;
   lib/atom.x owns that test and the reader's Symbol or Atom choice. */
static int _write_atom(Buffer out, Var value, int tagged) {
  String text = value.str();
  if (Atom.bare_spelling(text)) out.write(text);
  else if (tagged)
    out.printf(
      "(%s %s)", value is <symbol> ? "x2c.symbol" : "x2c.atom",
      (char *) text.repr());
  else if (value is <symbol> && value.symbol())
    out.write(value.repr());  // `<"<<">`
  else return 0;
  return 1;
}

static void _write_number(Buffer out, Var value) {
  X2CVarNumeric number;
  value.numeric_decode(number);
  /* The family tag: NaN and the infinities box back from `<f64>`. */
  out.printf("(x2c.number %s \"", (char *) number.tag.str());
  if (number.floating) out.printf("%.21Lg", number.floating_value);
  else if (number.unsigned_value) out.printf("%llu", number.raw);
  else out.printf("%lld", (long long) value.integer());
  out.write("\")");
}

/* The value a tagged spelling stands for. */
static Var _decode(Var value, int token_addresses) {
  if (value is not <list> || value.is_nil()) return value;
  if (!_tag_headed(value)) return _decode_list(value, token_addresses);
  List list = value;
  String tag = list.car().str();
  switch (tag) {
    case "x2c.void": return void;
    case "x2c.null": return Var.null();
    case "x2c.symbol0": return (Symbol) 0;
    case "x2c.atom": return Atom.intern(list.cadr().str());
    case "x2c.symbol": return Symbol.new(list.cadr().str());
    case "x2c.number":
      return _decode_number(list.cadr().str(), list.caddr().str());
    case "x2c.token":
      return _decode_token(list, token_addresses);
    case "x2c.quote": return _decode_list(list.cadr(), token_addresses);
    case "x2c.array": return _decode_list(list.cdr(), token_addresses).array();
  }
  return _decode_map(list.cdr(), token_addresses);
}

static Var _decode_token(List list, int token_addresses) {
  if (!token_addresses)
    raise %(malformed (operation "String.read_datum")
            (reason "x2c.token requires a private datum frame"));
  return Var.new(<token>, (void *) (ulong) list.cadr().integer());
}

static List _decode_list(List list, int token_addresses) {
  Array items = [];
  foreach (Var item in list) items.push(_decode(item, token_addresses));
  return items.list_free();
}

static Map _decode_map(List entries, int token_addresses) {
  Map map = {};
  foreach (List entry in entries)
    map[_decode(entry.car(), token_addresses)] =
      _decode(entry.cadr(), token_addresses);
  return map;
}

static Var _decode_number(String tag, String text) {
  Symbol target = Symbol.new(tag);
  if (tag.startswith("f") || tag == "ldouble") {
    long double value = strtold(text, NULL);
    return Var.convert(value, target);
  }
  if (tag.startswith("u")) {
    unsigned long long value = strtoull(text, NULL, 10);
    return Var.convert(value, target);
  }
  long long value = strtoll(text, NULL, 10);
  return Var.convert(value, target);
}

/* The first problem among the items of a List, Array, or Map, or NULL.
   Each traversal branch establishes its collection tag. */
static List _items_problem(Var value, Map marks) {
  if (value is <list>)
    foreach (Var item in value.list_payload()) {
      List problem = Var.independent_data_problem(item, marks);
      if (problem) return problem;
    }
  else if (value is <array>)
    foreach (Var item in value.array_payload()) {
      List problem = Var.independent_data_problem(item, marks);
      if (problem) return problem;
    }
  else
    foreach (Var (key, item) in (Map) value) {
      List problem = Var.independent_data_problem(key, marks);
      if (!problem) problem = Var.independent_data_problem(item, marks);
      if (problem) return problem;
    }
  return NULL;
}
