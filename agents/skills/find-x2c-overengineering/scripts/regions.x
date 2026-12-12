#pragma indent
/* Emit the physical files and authored definition spans of each entry.
   The compiler's token offsets refer to the expanded unit. Resolve both
   ends before the parsed unit closes, as the language server does. */
#include "system-macros.x"
#include "frontend.x"
#include "meta-project.x"
#include "generate/generate.x"
#include "args.x"

String x2c_embedded_identity(void)

int main(int argc, char **argv):
  x2c_initialize_command_environment(argv[0], x2c_embedded_identity())
  Array inputs = Args.from_argv(argc, argv)
  CliRequest request = xcalloc(1, sizeof(struct CliRequest))
  request.command = <translate>
  Frontend frontend = Frontend.new(request)
  frontend.prepare_meta(inputs)
  foreach String input in inputs:
    ParsedUnit parsed
    if !frontend.open_reporting(input, parsed): return 1
    Compiler c = parsed.compiler
    puts(%(file $input).repr())
    if c.unit_source:
      foreach List marker in c.unit_source.markers:
        puts(%(file $(marker.caddr())).repr())
    foreach List row in c.definition_rows(parsed.ast):
      match row:
        case %(function ? ?name ? ? ? ? ?private source ? ?span):
          _emit(c, span, name, "function", !private.int(), 0)
        case %(typedef ?id (static struct ? (fields *fields)) ? ?span):
          _aggregate(c, span, id, "struct", _field_count(fields))
        case %(typedef ?id (static enum ? (*members)) ? ?span):
          _aggregate(c, span, id, "enum", members.len())
    parsed.close()
  return 0

static int _field_count(List fields):
  int count = 0
  foreach List field in fields:
    if field ~= %(declare ? (bindings *members)): count += members.len()
  return count

static void _aggregate(
  Compiler c, List span, String id, String kind, int count):
  if count < 5 || c.publishes_typedef(id): return
  _emit(c, span, c.unprefixed(id), kind, 0, count)

static void _emit(
  Compiler c, List span, String name, String kind, int public, int fields):
  if span ~= %(?(int begin) ?(int after) *):
    Token tokens = c.tokenizer.tokens
    Token first = tokens + begin, last = tokens + after - 1
    if kind != "function" && first.text != "static" &&
       first.text != "module" && first.text != "typedef": return
    int start, end
    String path = c.text_source(first.pos, start)
    if c.text_source(last.pos + last.len - 1, end) == path:
      List row = %(region $path $name $kind $public $start $(end + 1) $fields)
      puts(row.repr())
      return
  puts(%(unlocated $(c.filename) $name $kind).repr())
