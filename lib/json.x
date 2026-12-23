/*  json.x -- JSON text to and from ordinary x2c values

    Copyright (c) 2026 Gary William Flake.

    `Json` converts between JSON text and x2c values. Objects map to `Map`s
    with `String` keys. Arrays map to `Array`s, null to the all-zero `Var`,
    and true or false to a `JsonBool`. A `Map` discards member order and
    retains only the last value for a repeated name. JSON output writes names
    in byte order. Use `packages/yyjson` to preserve member order or repeated
    names.
*/

#pragma once
#include "private-keywords.x"
static keyword loop $private.loop;
#include "x2c.x"
#include "path.x"
#include "encoding.x"

/** The receiverless owner of `Json.parse` and the other JSON operations. */
typedef Symbol Json;

/** A JSON `true` or `false`, kept distinct from the numbers 1 and 0.
    The two values are process-lifetime singletons made by `Json.bool`.
*/
typedef struct JsonBool *JsonBool;

protocol Var(JsonBool);

#include "meta.x"

/* Json reading and writing error conditions.
   Reports expand at their existing owners. */

static macro Stmt $error.boolean.type(Expr $tag) {
  raise %(bad-types (operation "Json.boolean") (tag $($tag)));
}

static macro Stmt $error.read.file(
  Expr $path, Expr $why, Expr $offset, Expr $line, Expr $column) {
  raise %(malformed (operation "Json.read_file") (path $($path))
          (reason $($why)) (offset $($offset))
          (line $($line)) (column $($column)));
}

static macro Stmt $error.read.text(
  Expr $why, Expr $offset, Expr $line, Expr $column) {
  raise %(malformed (operation "Json.parse") (reason $($why))
          (offset $($offset)) (line $($line)) (column $($column)));
}

static macro Stmt $error.write.depth() {
  raise %(size-limit (operation "Var.json")
          (reason "nesting exceeds 512 levels"));
}

static macro Stmt $error.write.stack() {
  raise %(size-limit (operation "Var.json")
          (reason "nesting exceeds the stack"));
}

static macro Stmt $error.write.type(Expr $tag) {
  raise %(bad-types (operation "Var.json") (tag $($tag)));
}

static macro Stmt $error.write.key(Expr $tag) {
  raise %(bad-types (operation "Var.json") (want "String object key")
          (tag $($tag)));
}

static macro Stmt $error.write.duplicate(Expr $text) {
  raise %(bad-arg (operation "Var.json") (reason "duplicate object name")
          (name $($text)));
}

static macro Stmt $error.write.nonfinite() {
  raise %(conv-range (operation "Var.json")
          (reason "JSON has no NaN or infinity"));
}

static macro Stmt $error.read.trailing(Expr $reader) =>
  _fail($reader, "unexpected text after the value");

static macro Stmt $error.read.depth(Expr $reader) =>
  _fail($reader, "nesting exceeds 512 levels");

static macro Stmt $error.read.stack(Expr $reader) =>
  _fail($reader, "nesting exceeds the stack");

static macro Stmt $error.read.end(Expr $reader) =>
  _fail($reader, "unexpected end of input");

static macro Stmt $error.read.char(Expr $reader) =>
  _fail($reader, "unexpected character");

static macro Stmt $error.read.key(Expr $reader) =>
  _fail($reader, "expected a string key");

static macro Stmt $error.read.string.end(Expr $reader) =>
  _fail($reader, "unterminated string");

static macro Stmt $error.read.control(Expr $reader) =>
  _fail($reader, "control character in string");

static macro Stmt $error.read.utf8(Expr $reader) =>
  _fail($reader, "invalid UTF-8");

static macro Stmt $error.read.escape(Expr $reader) =>
  _fail($reader, "invalid escape");

static macro Stmt $error.read.surrogate(Expr $reader) =>
  _fail($reader, "unpaired surrogate");

static macro Stmt $error.read.nul(Expr $reader) =>
  _fail($reader, "U+0000 cannot appear in a String");

static macro Stmt $error.read.unicode(Expr $reader) =>
  _fail($reader, "invalid \\u escape");

static macro Stmt $error.read.number(Expr $reader) =>
  _fail($reader, "invalid number");

static macro Stmt $error.read.range(Expr $reader) =>
  _fail($reader, "number out of range");

#include <errno.h>
#include <limits.h>
#include <locale.h>
#ifdef __APPLE__
#include <xlocale.h>
#endif
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define JSON_MAX_DEPTH 512

// booleans

static struct JsonBool {
  unsigned long value;
};

static struct JsonBool _json_false = { 0 }, _json_true = { 1 };

/*  reading

    value  = ws (object | array | string | number | true | false | null) ws
    object = '{' ws [string ws ':' value *(',' ws string ws ':' value)] '}'
    array  = '[' ws [value *(',' value)] ']'
    number = ['-'] ('0' | [1-9] *digit) ['.' 1*digit] [[eE] [+-] 1*digit]
    string = '"' *(unescaped UTF-8 | '\' ["\/bfnrt] | '\u' 4hex) '"'

    Unescaped characters below U+0020 are rejected, `\u` escapes must pair
    surrogates, and U+0000 is rejected because a `String` cannot hold it.
*/

/* One parse of `text`: `at` is the byte being read, `depth` counts the open
   arrays and objects, `path` names a file for the error details, and
   nesting stops when the C stack reaches `floor`. */
static typedef struct Reader {
  const char *text;
  String path;
  int at, depth;
  unsigned long floor;
} Reader;

/*  writing

    Compact output has no whitespace. Pretty output puts each member and
    element on its own line, indented two spaces per level, and writes empty
    containers as `[]` and `{}`; it matches Python's
    `json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False)` for
    integers, strings, and containers.
*/

/* One write: the output Buffer, whether it is indented, and the C stack
   address `floor` where nesting stops. */
static typedef struct Writer {
  Buffer out;
  int pretty;
  unsigned long floor;
} Writer;

/** Boxes a JSON boolean. */
Var JsonBool.var(JsonBool value) => Var.new(<jsonbool>, value);

/** Returns `true` or `false`. */
String JsonBool.repr(JsonBool value) => value;

/** Returns nonzero for `true`. */
int JsonBool.truth(JsonBool value) => value.value != 0;

/** Preserves process-lifetime boolean singletons across Context export. */
JsonBool JsonBool.export_context(JsonBool value, Context source) {
  (void) source;
  return value;
}

/** Reports whether `value` is a JSON boolean. */
int Json.is_bool(Var value) => value is <jsonbool>;

/** Returns 1 for JSON `true` and 0 for JSON `false`.
    Raises: `<bad-types>` when `value` is not a JSON boolean.
*/
int Json.boolean(Var value) {
  if (value is not <jsonbool>) {
    Symbol tag = value.tag();
    $error.boolean.type(tag);
  }
  return !!value.jsonbool();
}

/** Parses JSON text and returns the corresponding x2c value. Objects become
    `Map`s, arrays become `Array`s, and strings become `String`s. If an object
    name occurs more than once, the parser keeps the last value. For a number
    without a fraction or exponent, the parser uses the first `Var`
    representation that fits, trying `int`, `long`, then `unsigned long`. All
    other numbers become `double`s. A decimal point is always a period,
    regardless of the caller's numeric locale. JSON null becomes the all-zero
    `Var`, and true and false become `JsonBool`s.
    Raises: `<malformed>` with `reason`, `offset`, `line`, and `column` details
    when `source` is not one JSON value surrounded only by whitespace, nests
    arrays and objects more than 512 deep or deeper than the stack allows, or
    contains a number too large for a `double`, an unpaired surrogate escape,
    or `\u0000`. Raises `<alloc-fail>` if creating the C numeric locale fails.
*/
meta native Var Json.parse(String source) => _parse(source, NULL);

/** Returns the x2c value of the JSON file at `path`, as `Json.parse` does.
    Raises: the causes of `Path.read_text`, or `<malformed>` as
    `Json.parse` does, with a `path` detail added.
*/
Var Json.read_file(Path path) => _parse(path.read_text(), path);

/** Returns the JSON boolean for the truth of `value`. */
Var Json.bool(int value) => (JsonBool) (value ? &_json_true : &_json_false);

/** Returns `value` as JSON text indented two spaces per level.
    Raises: the causes of `Var.json`.
*/
String Var.pretty_json(Var value) => _json(value, 1);

/** Replaces the file at `path` with `value` as compact JSON text.
    Raises: the causes of `Var.json` and `Path.write_buffer`.
*/
void Json.write_file(Var value, Path path) {
  Buffer out = auto Buffer.new();
  path.write_buffer(out.write_json(value));
}

/** Appends compact JSON for `value` and returns `out`. A failed write can
    leave a partial value in the buffer.
    Raises: the causes of `Var.json`.
*/
Buffer Buffer.write_json(Buffer out, Var value) {
  _x2c_json_write(out, value, 0);
  return out;
}
$region.effect(Buffer.write_json, %(summary 0 ((0 return))));

/** Returns `value` as compact JSON text. The encoder writes `Map` names in
    byte order. Names must be `String`s or `Symbol`s with distinct spellings.
    It writes a `Symbol` value as a string and a `List` as an array. For a
    `double`, it uses the fewest digits that read back to the same value.
    A decimal point is always a period, regardless of the numeric locale.
    As in Python and JavaScript decoding, each maximal ill-formed UTF-8
    subsequence in a string becomes U+FFFD.
    Raises: `<bad-types>` for a value or name JSON cannot hold, `<bad-arg>`
    for two names with the same spelling after UTF-8 replacement,
    `<conv-range>` for NaN or an infinity, `<alloc-fail>` if the C numeric
    locale cannot be created, or `<size-limit>` for nesting
    deeper than 512 levels or than the stack allows.
*/
String Var.json(Var value) => _json(value, 0);

/* Appends JSON to a borrowed output Buffer without interning the result.
   `pretty` selects the same layout as `Var.pretty_json`. Failure can leave
   partial output; the caller owns its rollback policy. Raises the same
   causes as `Var.json`. */
void _x2c_json_write(Buffer out, Var value, int pretty) {
  _x2c_json_write_at(out, value, pretty, 0);
}

/* `depth` counts the arrays and objects around `value`. A derived record
   supplies the depth of a field. */
void _x2c_json_write_at(Buffer out, Var value, int pretty, int depth) {
  Writer w = {.out = out, .pretty = pretty, .floor = _x2c_stack_floor()};
  _write_value(w, value, depth);
}

void _x2c_json_begin_record(Buffer out, int depth) {
  _check_depth(depth, _x2c_stack_floor());
  out.write_char('{');
}

/** Unboxes a JSON boolean from a `Var` produced by `JsonBool.var`. */
meta native JsonBool Var.jsonbool(Var value) => (JsonBool) value.pointer();
$region.effect(Var.jsonbool, %(wrap));

$region.effect(JsonBool.var, %(wrap));
$region.effect(Json.parse, %(summary 3 ()));
$region.effect(Json.read_file, %(summary 3 ()));
$region.effect(Var.pretty_json, %(alloc pool));
$region.effect(Var.json, %(alloc pool));

/** Returns `true` or `false`. */
String JsonBool.str(JsonBool value) => value.value ? "true" : "false";

static Var _parse(String source, String path) {
  Reader r = {
    .text = source ? source : "", .path = path, .floor = _x2c_stack_floor()};
  Var value = _read_value(r);
  _space(r);
  if (_peek(r)) $error.read.trailing(r);
  return value;
}

static Var _read_value(Reader &r) {
  _space(r);
  switch (_peek(r)) {
    case '{': case '[': {
      if (++r.depth > JSON_MAX_DEPTH) $error.read.depth(r);
      if (_x2c_stack_below(r.floor)) $error.read.stack(r);
      Var nested = _peek(r) == '{' ? _object(r) : _array(r);
      r.depth--;
      return nested;
    }
    case '"': return _string(r);
    case 't': _word(r, "true"); return Json.bool(1);
    case 'f': _word(r, "false"); return Json.bool(0);
    case 'n': _word(r, "null"); return (Var) { .u64 = 0 };
    case '-': case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9': return _number(r);
    case '\0': $error.read.end(r);
  }
  $error.read.char(r);
}

static Var _object(Reader &r) {
  Map object = {};
  r.at++;
  _space(r);
  if (_peek(r) == '}') {
    r.at++;
    return object;
  }
  loop {
    _space(r);
    if (_peek(r) != '"') $error.read.key(r);
    String name = _string(r);
    _expect(r, ':', "expected ':'");
    object[name] = _read_value(r);
    _space(r);
    if (_peek(r) == '}') {
      r.at++;
      return object;
    }
    _expect(r, ',', "expected ',' or '}'");
  }
}

static Var _array(Reader &r) {
  Array array = [];
  r.at++;
  _space(r);
  if (_peek(r) == ']') {
    r.at++;
    return array;
  }
  loop {
    array.push(_read_value(r));
    _space(r);
    if (_peek(r) == ']') {
      r.at++;
      return array;
    }
    _expect(r, ',', "expected ',' or ']'");
  }
}

/* Text without escapes becomes a String directly; the Buffer exists only
   once an escape needs decoding. A Buffer's truth is its length, so its
   presence is tested as a pointer. */
static String _string(Reader &r) {
  int run = ++r.at;
  auto Buffer decoded = NULL;
  loop {
    int byte = _peek(r);
    if (byte == '"') {
      int end = r.at++;
      if (decoded == NULL) return String.new_len(r.text + run, end - run);
      decoded.write_len(r.text + run, end - run);
      return decoded;
    }
    if (byte == '\\') {
      if (decoded == NULL) decoded = Buffer.new();
      decoded.write_len(r.text + run, r.at - run);
      _escape(r, decoded);
      run = r.at;
    }
    else if (!byte) $error.read.string.end(r);
    else if (byte < 0x20) $error.read.control(r);
    else {
      int length = scan_utf8_length((const unsigned char *) r.text + r.at);
      if (length < 0) $error.read.utf8(r);
      r.at += length;
    }
  }
}

static void _escape(Reader &r, Buffer out) {
  int escape = r.text[++r.at];
  r.at++;
  switch (escape) {
    case '"': case '\\': case '/': out.write_char(escape); return;
    case 'b': out.write_char('\b'); return;
    case 'f': out.write_char('\f'); return;
    case 'n': out.write_char('\n'); return;
    case 'r': out.write_char('\r'); return;
    case 't': out.write_char('\t'); return;
    case 'u': break;
    default:
      r.at -= 2;
      $error.read.escape(r);
  }
  int start = r.at - 2;
  long point = _hex4(r);
  if (point >= 0xD800 && point <= 0xDBFF) {
    if (_peek(r) != '\\' || r.text[r.at + 1] != 'u') {
      r.at = start;
      $error.read.surrogate(r);
    }
    r.at += 2;
    long low = _hex4(r);
    if (low < 0xDC00 || low > 0xDFFF) {
      r.at = start;
      $error.read.surrogate(r);
    }
    point = 0x10000 + ((point - 0xD800) << 10) + (low - 0xDC00);
  }
  else if (point >= 0xDC00 && point <= 0xDFFF) {
    r.at = start;
    $error.read.surrogate(r);
  }
  else if (!point) {
    r.at = start;
    $error.read.nul(r);
  }
  out.write_code_point(point);
}

static long _hex4(Reader &r) {
  long unit = 0;
  for (int i = 0; i < 4; i++) {
    int digit = scan_ascii_hex_value(_peek(r));
    if (digit < 0) $error.read.unicode(r);
    unit = unit * 16 + digit;
    r.at++;
  }
  return unit;
}

/* Share one immutable C locale. Select it only for the native conversions
   on this thread, restoring the caller's locale before any Error transfer. */
static locale_t _numeric_locale(void) {
  locale_t locale = newlocale(LC_NUMERIC_MASK, "C", NULL);
  if (!locale) raise %(alloc-fail (operation "JSON numeric locale"));
  return locale;
}

static locale_t _enter_numeric(void) {
  static locale_t numeric = _numeric_locale();
  return uselocale(numeric);
}

/* The grammar check runs first, so strtol, strtoul, and strtod stop exactly
   at `r.at`: none of them sees a sign, radix prefix, or suffix JSON lacks. */
static Var _number(Reader &r) {
  int start = r.at;
  if (_peek(r) == '-') r.at++;
  if (_peek(r) == '0') r.at++;
  else if (!_digits(r)) $error.read.number(r);
  int integral = 1;
  if (_peek(r) == '.') {
    integral = 0;
    r.at++;
    if (!_digits(r)) $error.read.number(r);
  }
  if ((_peek(r) | 32) == 'e') {
    integral = 0;
    r.at++;
    if (_peek(r) == '+' || _peek(r) == '-') r.at++;
    if (!_digits(r)) $error.read.number(r);
  }
  if (scan_ascii_digit(_peek(r))) $error.read.number(r);

  const char *spelling = r.text + start;
  errno = 0;
  if (integral) {
    long number = strtol(spelling, NULL, 10);
    if (!errno) {
      if (number >= INT_MIN && number <= INT_MAX) return (int) number;
      return number;
    }
    if (*spelling != '-') {
      errno = 0;
      unsigned long positive = strtoul(spelling, NULL, 10);
      if (!errno) return Var.box_ulong(positive);
    }
  }
  locale_t previous = _enter_numeric();
  double number = strtod(spelling, NULL);
  uselocale(previous);
  if (isinf(number)) {
    r.at = start;
    $error.read.range(r);
  }
  return number;
}

static int _digits(Reader &r) {
  int start = r.at;
  while (scan_ascii_digit(_peek(r))) r.at++;
  return r.at - start;
}

static void _word(Reader &r, const char *word) {
  size_t length = strlen(word);
  if (strncmp(r.text + r.at, word, length)) $error.read.char(r);
  r.at += length;
}

static void _expect(Reader &r, char byte, const char *why) {
  _space(r);
  if (_peek(r) != byte) _fail(r, why);
  r.at++;
}

static void _space(Reader &r) {
  loop {
    switch (_peek(r)) {
      case ' ': case '\t': case '\n': case '\r': r.at++; break;
      default: return;
    }
  }
}

static int _peek(Reader &r) => (unsigned char) r.text[r.at];

static void _fail(Reader &r, String why) {
  int line = 1, column = 1, offset = r.at;
  scan_next_line_col((char *) r.text, offset, line, column);
  if (r.path) $error.read.file(r.path, why, offset, line, column);
  $error.read.text(why, offset, line, column);
}

static String _json(Var value, int pretty) {
  Scope.open_arena();
  defer Scope.close();
  Buffer out = auto Buffer.new();
  _x2c_json_write(out, value, pretty);
  return out;
}

/* Checks that an array or object can open inside `depth` others. */
static inline void _check_depth(int depth, unsigned long floor) {
  if (depth >= JSON_MAX_DEPTH) $error.write.depth();
  if (_x2c_stack_below(floor)) $error.write.stack();
}

static void _write_value(Writer &w, Var value, int depth) {
  if (value.is_null()) { w.out.write("null"); return; }
  Symbol tag = value.tag();
  switch (tag) {
    case <jsonbool>: w.out.write(value.jsonbool().str()); return;
    case <string>: _write_string(w.out, value); return;
    case <symbol>: case <lsym>: _write_string(w.out, value.str()); return;
    case <array>: case <list>: _elements(w, value, depth); return;
    case <map>: _members(w, value, depth); return;
  }
  if (value.is_integer()) _write_integer(w.out, value);
  else if (value.is_floating()) _write_double(w.out, value.floating());
  else $error.write.type(tag);
}

static void _elements(Writer &w, Var sequence, int depth) {
  _check_depth(depth, w.floor);
  int count = 0;
  w.out.write_char('[');
  foreach (Var element in sequence) {
    if (count++) w.out.write_char(',');
    _line(w, depth + 1);
    _write_value(w, element, depth + 1);
  }
  if (count) _line(w, depth);
  w.out.write_char(']');
}

/* Order and compare the names a reader will see. Retain original keys for
   lookup, and allocate replacement text only for ill-formed names. */
static String _object_name(String text) {
  const unsigned char *bytes = (const unsigned char *) text;
  if (text.is_utf8()) return text;
  Buffer repaired = auto Buffer.new();
  int run = 0;
  for (int at = 0; at < text.len();) {
    int sequence = scan_utf8_length(bytes + at);
    if (sequence > 0) {
      at += sequence;
      continue;
    }
    repaired.write_len(text + run, at - run).write_code_point(0xFFFD);
    run = at -= sequence;
  }
  return repaired.write_len(text + run, text.len() - run);
}

static void _members(Writer &w, Map object, int depth) {
  _check_depth(depth, w.floor);
  auto Array names = [];
  foreach (Var (name, member) in object) {
    if (name is not <string> && !name.is_atom()) {
      Symbol tag = name.tag();
      $error.write.key(tag);
    }
    names.push(name);
  }
  names.sort_by(%!(name) => _object_name(name.str()));
  int count = 0;
  String previous = NULL;
  w.out.write_char('{');
  foreach (Var name in names) {
    String text = _object_name(name.str());
    if (count && text == previous) $error.write.duplicate(text);
    previous = text;
    if (count++) w.out.write_char(',');
    _line(w, depth + 1);
    _write_string(w.out, text);
    w.out.write(w.pretty ? ": " : ":");
    _write_value(w, object[name], depth + 1);
  }
  if (count) _line(w, depth);
  w.out.write_char('}');
}

static void _line(Writer &w, int depth) {
  if (w.pretty) w.out.newline().write_repeat(' ', 2 * depth);
}

static void _write_string(Buffer out, String text) {
  const unsigned char *bytes = (const unsigned char *) text;
  int length = text.len(), run = 0;
  out.write_char('"');
  for (int at = 0; at < length;) {
    int byte = bytes[at];
    if (byte >= ' ' && byte < 0x80 && byte != '"' && byte != '\\') {
      at++;
      continue;
    }
    const char *escape = NULL;
    switch (byte) {
      case '"':  escape = "\\\""; break;
      case '\\': escape = "\\\\"; break;
      case '\b': escape = "\\b"; break;
      case '\f': escape = "\\f"; break;
      case '\n': escape = "\\n"; break;
      case '\r': escape = "\\r"; break;
      case '\t': escape = "\\t"; break;
    }
    int sequence = escape || byte < 0x20 ? -1 : scan_utf8_length(bytes + at);
    if (sequence > 0) {
      at += sequence;
      continue;
    }
    out.write_len(text + run, at - run);
    if (escape) out.write(escape);
    else if (byte < 0x20) out.printf("\\u%04x", byte);
    else out.write_code_point(0xFFFD);
    run = at -= sequence;
  }
  // The empty String is NULL, so an empty tail must not offset it.
  if (run < length) out.write_len(text + run, length - run);
  out.write_char('"');
}

static void _write_integer(Buffer out, Var value) {
  if (value is <ulong>) out.printf("%lu", value.ulong_value());
  else if (value is <ullong>) out.printf("%llu", value.ulong_long_value());
  else if (value is <llong>) out.printf("%lld", value.long_long_value());
  else out.printf("%ld", value.integer());
}

/* At a power of two the rounding interval extends farther away from
   zero. The next decimal can round back even when the nearest misses.
   Carry past the leading digit would be a one-digit power of ten, which
   the first precision already tried. */
static int _next_significand(char *text, char *end) {
  while (end > text) {
    end--;
    if (*end == '.') continue;
    if (*end == '-') break;
    if (*end != '9') {
      (*end)++;
      return 1;
    }
    *end = '0';
  }
  return 0;
}

/* The shortest decimal that reads back exactly supplies the digits;
   positional notation is used for decimal exponents from -4 through 15, as
   Python's `repr` does, and a fraction or exponent is always present so the
   text reads back as a `double`. */
static void _write_double(Buffer out, double number) {
  if (!isfinite(number)) $error.write.nonfinite();
  locale_t previous = _enter_numeric();
  char text[32];
  int power, precision = 0;
  int asymmetric = frexp(fabs(number), &power) == 0.5;
  loop {
    snprintf(text, sizeof(text), "%.*e", precision++, number);
    double back = strtod(text, NULL);
    if (back == number) break;
    if (asymmetric && fabs(back) < fabs(number) &&
        _next_significand(text, strchr(text, 'e')) &&
        strtod(text, NULL) == number) break;
  }
  int exponent = atoi(strchr(text, 'e') + 1), decimals;
  if (exponent >= -4 && exponent < 16) {
    decimals = precision - 1 - exponent;
    snprintf(text, sizeof(text), "%.*f", decimals > 0 ? decimals : 0, number);
    if (asymmetric && strtod(text, NULL) != number)
      _next_significand(text, text + strlen(text));
  }
  uselocale(previous);
  out.write(text);
  if (!strpbrk(text, ".e")) out.write(".0");
}
