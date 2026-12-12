/*  args.x -- parse program arguments against a declarative spec

    Copyright (c) 2026 Gary William Flake.

    `Args.parse` parses command-line arguments against a spec. The spec is a
    `List` with one row per option or operand, and the result is a `Map` from
    each row's name to its value. Words remain `String`s. For bad input,
    `Args.parse` raises `<bad-arg>`. The caller decides whether to print
    `Args.usage` and which status to return.
*/

#pragma once
#include "x2c.x"
#include "system-macros.x"

/** Provides `Args.parse` and related operations for command-line arguments.
    Call them without a receiver.
*/
typedef Symbol Args;

/* One spec row after its properties are read. An option is named by its
   first long spelling, or else its short one, without the dashes; `value`
   is the placeholder of an option that takes one, and `spellings` joins
   every spelling for the usage text. `owner` is the first row with the
   same name, and its `collected` holds that name's repeated values. */
static typedef struct Option {
  String spelling, spellings, name, value, help;
  Var fallback;
  Array collected;
  struct Option *owner;
  int operand, defaulted, required, repeated, given;
} Option;

static typedef struct Spec {
  Option *options;
  int count;
  Map index;
} Spec;

/** Parses `args` against `spec` and returns a `Map` from each row's name
    to its value.

    Each row of `spec` is a `List`. If the row starts with dashed words, each
    is a spelling of the same option. The first long spelling without its
    dashes gives the option its name. For example, `-p --prefix` names the
    option `prefix`. If there is no long spelling, use the short spelling
    without its dash. Any other initial word names an operand. The rest of the
    row may include `(value placeholder)` to make an option take a value,
    `(default value)`, `(help "text")` for `Args.usage`, `required`, and
    `repeated`.

    A long option takes its value as `--name value` or `--name=value`, and a
    short option as `-n value` or `-nvalue`; short flags may share one word.
    Operands may appear between options, and `--` makes every later word an
    operand. Operand rows take operands in spec order, and a `repeated`
    operand takes all that remain.

    A flag's value is the number of times it appeared. A `repeated` row
    collects its values in a `List`. Any other option or operand holds its last
    `String`. For an omitted option or operand, `Args.parse` uses the row's
    default if present. Otherwise it uses zero for a flag, an empty `List` for
    a `repeated` row, and a NULL `String` for all other rows. Every name is
    present, so you can test any value for truth.

    ```x2c
    ~#include "args.x"
    ~int main(void) {
    List spec = %(
      (-v --verbose)
      (-o --output (value file) (default "a.out"))
      (-I (value dir) repeated)
      (inputs repeated required));
    Map options = Args.parse(%(-vI src -Ilib main.x), spec);
    ~  return options["verbose"] == 1 &&
    ~    options["output"] == "a.out" &&
    ~    options["I"].list().len() == 2 &&
    ~    options["inputs"].list().car().str() == "main.x" ? 0 : 1;
    ~}
    ```

    Raises: `<bad-arg>` with `reason` and the offending `option` or `operand`
    for an unknown option, a missing or unexpected value, an unexpected
    operand, or a `required` row that was not given; and with `reason` and the
    offending `spec` entry for a property or word it cannot read.
*/
Map Args.parse(List args, List spec) {
  Spec parsed = _read_spec(spec);
  defer _free(parsed);
  Map result = {}, complete = NULL;
  defer if ((void *) complete == 0) result.cleanup();
  for (int i = 0; i < parsed.count; i++)
    result[parsed.options[i].name] = parsed.options[i].fallback;
  Array operands = auto [];
  int options_ended = 0;
  for (List rest = args; rest; rest = rest.cdr()) {
    String word = rest.car().str();
    if (options_ended || word.len() < 2 || word[0] != '-') operands.push(word);
    else if (word == "--") options_ended = 1;
    else if (word[1] == '-') _parse_long(parsed, result, rest, word);
    else _parse_short(parsed, result, rest, word);
  }
  List remaining = operands;
  _assign_operands(parsed, result, remaining);
  for (int i = 0; i < parsed.count; i++) {
    Option *option = &parsed.options[i];
    if (option.collected) {
      List collected = option.collected;
      result[option.name] = collected;
    }
    if (!option.required || option.given) continue;
    String name = option.name, spelling = option.spelling;
    if (option.operand) _bad_operand("missing operand", name);
    _bad_option("missing option", spelling);
  }
  return complete = result;
}
$region.effect(Args.parse, %(alloc));

/** Returns usage text for the same `spec` that `Args.parse` accepts. The
    synopsis for `program` comes first, followed by all options, then the
    operands with help text. Both groups follow spec order. Help text starts at
    column 30, as in `x2c help`.
*/
String Args.usage(String program, List spec) {
  Spec parsed = _read_spec(spec);
  defer _free(parsed);
  auto Buffer synopsis = Buffer.new(), options = Buffer.new();
  auto Buffer operands = Buffer.new(), out = Buffer.new();
  for (int i = 0; i < parsed.count; i++) {
    Option *option = &parsed.options[i];
    String label = _label((*option));
    if (!option.operand) _write_row(options, label, option.help);
    else {
      synopsis.printf(" %s", label);
      if (option.help) _write_row(operands, label, option.help);
    }
  }
  out.printf("Usage:\n  %s", program);
  if (options) out.write(" [options]");
  out.write_buffer(synopsis).newline();
  if (options) out.write("\nOptions:\n").write_buffer(options);
  if (operands) out.write("\nOperands:\n").write_buffer(operands);
  return out;
}

/** Returns the program arguments that follow `argv[0]` as `String`s. */
List Args.from_argv(int argc, char **argv) {
  List result = NULL;
  for (int i = argc - 1; i > 0; i--)
    result = $(String.new(argv[i]), @result);
  return result;
}

// spec rows

static Spec _read_spec(List spec) {
  Spec result = { .count = spec.len(), .index = {} };
  int complete = 0;
  defer if (!complete) _free(result);
  result.options = xcalloc(result.count, sizeof(Option));
  int position = 0;
  foreach (List row in spec) {
    Option *option = &result.options[position];
    _read_row((*option), row, result.index, position);
    Var earlier;
    option.owner = result.index.try_get(option.name, earlier)
      ? result.options[earlier.integer()].owner : option;
    result.index[option.name] = position;
    position++;
  }
  complete = 1;
  return result;
}

/* The first word names an operand unless it begins with a dash; every
   dashed word is a spelling of the same option. */
static void _read_row(Option &o, List row, Map index, int position) {
  String first = row.car().str();
  o.operand = !first.startswith("-");
  foreach (Var word in row) {
    if (word is List) {
      _read_property(o, word);
      continue;
    }
    String text = word.str();
    if (text.startswith("-")) {
      if (!o.spelling ||
          (text.startswith("--") && !o.spelling.startswith("--")))
        o.spelling = text;
      o.spellings = o.spellings ? %"$(o.spellings), $text" : text;
      index[text] = position;
    }
    else if (text == "required") o.required = 1;
    else if (text == "repeated") o.repeated = 1;
    else if (text != first) _bad_spec("unknown spec word", text);
  }
  if (o.operand) o.name = first;
  else {
    int dashes = o.spelling.startswith("--") ? 2 : 1;
    o.name = o.spelling[dashes:];
  }
  if (o.defaulted) return;
  if (o.repeated) o.fallback = (List) NULL;
  else if (o.value || o.operand)
    o.fallback = (String) NULL;
  else o.fallback = 0;
}

static void _read_property(Option &o, List property) {
  Symbol key = 0;
  if (property.car() is Symbol) key = property.car();
  switch (key) {
    case <value>:
      o.value = property.cadr().str();
      break;
    case <default>:
      o.fallback = property.cadr();
      o.defaulted = 1;
      break;
    case <help>:
      o.help = property.cadr().str();
      break;
    default:
      _bad_spec("unknown spec property", property);
  }
}

static void _free(Spec &s) {
  if (s.options)
    for (int i = 0; i < s.count; i++) s.options[i].collected.free();
  xfree(s.options);
  s.index.cleanup();
}

// words

static void _parse_long(Spec &s, Map result, List &rest, String word) {
  int equals = word.find("=");
  String spelling = equals < 0 ? word : word[:equals];
  Option *option = _find(s, spelling);
  if (!option.value) {
    if (equals >= 0) _bad_option("unexpected value", spelling);
    _store((*option), result, 1);
  }
  else if (equals >= 0) _store((*option), result, word[equals + 1:]);
  else _store((*option), result, _next_value(rest, spelling));
}

/* Short flags may share one word, as in `-vq`; the first short option that
   takes a value consumes the rest of the word, or else the next word. */
static void _parse_short(Spec &s, Map result, List &rest, String word) {
  for (int at = 1; at < word.len(); at++) {
    String spelling = %"-$(word[at:at + 1])";
    Option *option = _find(s, spelling);
    if (!option.value) {
      _store((*option), result, 1);
      continue;
    }
    String value = at + 1 < word.len()
      ? word[at + 1:] : _next_value(rest, spelling);
    _store((*option), result, value);
    return;
  }
}

static void _assign_operands(Spec &s, Map result, List operands) {
  for (int i = 0; i < s.count; i++) {
    Option *option = &s.options[i];
    if (!option.operand) continue;
    while (operands) {
      _store((*option), result, operands.car());
      operands = operands.cdr();
      if (!option.repeated) break;
    }
  }
  if (operands) _bad_operand("unexpected operand", operands.car().str());
}

static Option *_find(Spec &s, String spelling) {
  Var position;
  if (!s.index.try_get(spelling, position))
    _bad_option("unknown option", spelling);
  return &s.options[position.integer()];
}

static String _next_value(List &rest, String spelling) {
  if (!rest.cdr()) _bad_option("missing value", spelling);
  rest = rest.cdr();
  return rest.car().str();
}

/* A repeated row collects every value in order, starting afresh at its
   first occurrence or after another row replaced the value; a flag counts
   its occurrences; any other value replaces an earlier one. */
static void _store(Option &o, Map result, Var value) {
  Option *owner = o.owner;
  if (!o.repeated || !o.given) {
    owner.collected.free();
    owner.collected = NULL;
  }
  if (o.repeated) {
    if (!owner.collected) owner.collected = [];
    owner.collected.push(value);
  }
  else if (o.value || o.operand) result[o.name] = value;
  else result[o.name] = o.given + 1;
  o.given++;
}

// errors

static void _bad_option(String why, String option) {
  raise %(bad-arg (operation "Args.parse") (reason $why) (option $option));
}

static void _bad_operand(String why, String operand) {
  raise %(bad-arg (operation "Args.parse") (reason $why)
          (operand $operand));
}

static void _bad_spec(String why, Var entry) {
  raise %(bad-arg (operation "Args.parse") (reason $why) (spec $entry));
}

// usage text

static String _label(Option &o) {
  if (o.operand) {
    String label = %"<$(o.name)>";
    if (o.repeated) label = %"$label...";
    return o.required ? label : %"[$label]";
  }
  String label = o.spellings;
  if (o.value) label = %"$label <$(o.value)>";
  return label.startswith("--") ? %"    $label" : label;
}

static void _write_row(Buffer out, String label, String help) {
  const int column = 30;
  if (!help) out.printf("  %s\n", label);
  else if (label.len() + 2 >= column)
    out.printf("  %s\n%*s%s\n", label, column, "", help);
  else out.printf("  %-*s%s\n", column - 2, label, help);
}
