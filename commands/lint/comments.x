#pragma indent
/*  comments.x -- rules over comment prose and the code it sits beside

    A comment is one comment token, or a run of `//` tokens on consecutive
    lines with only space between them. Its prose drops the delimiters and
    each line's leading `*`. The rules compare that prose with what follows
    it: the name of the next definition, or the next line of code.
*/
#include "lint.x"
#include "meta.x"
#include "substring-map.x"
#include <ctype.h>
#include <string.h>

static typedef struct Comment:
  Symbol kind
  int start, end, first, last
  String text
Comment

static const List verbs = %(
  "add" "append" "apply" "build" "check" "close" "collect" "compare"
  "compute" "convert" "copy" "create" "decode" "decide" "emit" "encode"
  "expect" "find" "format" "generate" "get" "handle" "initialize" "insert"
  "load" "lower" "make" "normalize" "open" "parse" "print" "process" "read"
  "remove" "resolve" "return" "save" "scan" "set" "store" "test" "tokenize"
  "transform" "update" "validate" "write"
)

static const List reason_words = %(
  "because" "cannot" "consequence" "except" "invariant" "must" "never"
  "only" "otherwise" "owner" "owns" "preserve" "requires" "so" "unless"
  "until" "why" "without"
)

static const List stop_words = %(
  "a" "an" "and" "as" "at" "by" "for" "from" "in" "into" "is" "it" "of" "on"
  "one" "or" "the" "this" "to" "when" "with"
)

static const List history_phrases = %(
  "todo" "fixme" "bug" "nb:" "moved verbatim" "recently" "formerly"
  "used to" "old logic" "added this" "added the" "for now"
)

static const List catalog_labels = %(
  "private helpers" "public interface" "public entry points"
  "helper functions" "utility functions"
)

/* Borrow each word from the lowercase copy at its original byte offsets.
   A capital following a lowercase letter or digit starts a new word. */
static int _next_word(String text, String lower, int &at, Substr &word):
  int length = text.len()
  while at < length && !isalnum((unsigned char) text[at]): at++
  if at == length: return 0
  int start = at++
  while at < length && isalnum((unsigned char) text[at]):
    if isupper((unsigned char) text[at]) &&
       (islower((unsigned char) text[at - 1]) ||
        isdigit((unsigned char) text[at - 1])): break
    at++
  word = lower.substring(start, at - start)
  return 1

static int _listed(Substr word, List words):
  foreach String entry in words:
    if word.equal(entry.substring(0, entry.len())): return 1
  return 0

static MapSubInt _content(String text):
  MapSubInt content = MapSubInt.new()
  String lower = text.lower()
  int at = 0
  Substr word
  while _next_word(text, lower, at, word):
    if word.len() > 1 && !_listed(word, stop_words): content.increment(word)
  return content

static int _shared(MapSubInt a, MapSubInt b):
  int shared = 0
  foreach (Substr word, int count) in a:
    if b.contains(word): shared++
  return shared

/* `text` with each run of space collapsed to one space and trimmed. */
static String _normal(String text):
  Buffer out = auto Buffer.new()
  int gap = 0
  for (char *ch = text ? text : ""; *ch; ch++):
    if isspace((unsigned char) *ch):
      gap = out.len() > 0
      continue
    if gap: out.write_char(' ')
    gap = 0
    out.write_char(*ch)
  return out

/* The prose of a comment's `raw` text: the delimiters and each line's
   leading space, `//` or `*`, and one space removed. */
static String _prose(String raw, Symbol kind):
  char *body = raw
  if kind != <line>: body += raw.startswith("/**") ? 3 : 2
  String text = kind == <line> ? String.new(body) :
    String.new_len(body, strlen(body) - 2)
  Array lines = []
  foreach String each in text.split("\n"):
    String trimmed = each.lstrip()
    char *at = trimmed ? trimmed : ""
    if kind == <line> && !strncmp(at, "//", 2): at += 2
    else if kind != <line> && *at == '*': at++
    if isspace((unsigned char) *at): at++
    lines.push(String.new(at).rstrip())
  return lines.join("\n").strip()

/* Collects the comments of `l` into `all` and returns their number. */
static int _collect(Lint l, Comment *all):
  int n = 0
  for (int at = 0; at < l.count; at++):
    Token t = l.at(at)
    if t.type != <comment>: continue
    int line = t.text.startswith("//")
    Comment *last = n ? &all[n - 1] : NULL
    if line && last && last.kind == <line> && t.line == last.end + 1 &&
       l.prev(at) == last.last:
      last.end = t.line, last.last = at
      last.text = %"$(last.text)\n$(t.text)"
      continue
    Symbol kind = line ? <line> : t.text.startswith("/**") ? <doc> : <block>
    all[n++] = (Comment) {kind, t.line, l.end_line(at), at, at, t.text}
  for (int at = 0; at < n; at++):
    all[at].text = _prose(all[at].text, all[at].kind)
  return n

/* The name of the function whose declarator starts on `line`: the last
   `name(` or `Owner.name(` before a `{` or `=>` within eight lines, or
   NULL when a `;` comes first. */
static String _declared(Lint l, int line, Map declarations):
  int first = line <= l.lines ? l.first[line] : -1
  if first < 0 || l.tokens[first].type == <comment> ||
     l.tokens[first].type == <preproc>: return NULL
  String name = NULL
  for (int at = first;
       at >= 0 && at < l.count && l.tokens[at].line < line + 8;
       at = l.next(at)):
    Token t = l.at(at)
    if declarations[t.line] == <macro>: return NULL
    if t.type == <;>: return NULL
    if t.type == <"{"> || t.text == "=" && l.tokens[at + 1].text == ">":
      return name
    int open = l.next(at)
    if t.type != <ident> || t.text in %("match" "with") || open >= l.count ||
       l.tokens[open].type != <"(">:
      continue
    name = t.text
    if at >= 2 && l.tokens[at - 1].text == "." && lint_word(l.at(at - 2)):
      name = %"$(l.tokens[at - 2].text).$name"
  return NULL

/* The number of backquoted spans in `text`. */
static int _code_spans(String text):
  int spans = 0
  for (char *open = strchr(text ? text : "", '`'); open;
       open = strchr(open + 1, '`')):
    char *close = strchr(open + 1, '`')
    if !close: break
    if close > open + 1:
      spans++
      open = close
  return spans

/* The tier `docs/library-manifest.txt` gives the module at `path`, or NULL
   when the manifest does not list it. */
static String _tier(String path):
  int library = path.rfind("/lib/")
  if library < 0: return NULL
  Path root = path[:library]
  String text
  if root == Compiler.home_dir():
    text = $x2c_embed_text("../../docs/library-manifest.txt")
  else:
    Path manifest = root.join("docs/library-manifest.txt")
    if !manifest.is_file(): return NULL
    text = manifest.read_text()
  String prefix = %"$(path[library + 1:])|"
  foreach String row in text.split_lines():
    if row.startswith(prefix): return row.split("|")[1]
  return NULL

/* Parser facts that locate macros, published types, and function templates
   in `l`'s file, by line. */
static Map _documented_declarations(Lint l, Compiler c, List ast, List rows):
  Map declarations = {}
  if !c: return declarations
  struct Token *tokens = c.tokenizer.tokens
  foreach List row in rows:
    match row:
      case %(typedef ?name ? ? (?(int start) *)):
        int line = l.unit_line(c, tokens + start)
        if line && c.publishes_typedef(name): declarations[line] = <type>
  String path = Path.resolved_absolute(l.path)
  foreach List node in ast:
    if node.car() != <macrodef>: continue
    List origin = node.assoc(<origin>)
    int offset
    String file = lint_source_position(
      c, origin.assoc(<position>).int(), offset)
    if file != path: continue
    declarations[origin.assoc(<line>)] = <macro>
    if node.assoc(<kind>) != <unit>: continue
    List template = node.assoc(<template>)
    foreach List row in template.search(
      %(api-source ?line ?doc (function ?type *))):
      int line = l.text_line(c, row.assoc(<?line>).int())
      if line && row.assoc(<?doc>) &&
         !(<static> in row.assoc(<?type>).list()):
        declarations[line] = <template>
  return declarations

/* Rules that read one comment, the line after it, and the next function
   name. `next` is the first non-blank line after the comment. */
static void _comment(
  Lint l, Comment c, Array lines, int next, Map declarations, String tier):
  String text = _normal(c.text), lower = text.lower()
  int count = 0, reason = 0, verb_count = 0, at = 0, starts_with_verb = 0
  Substr word, first
  while _next_word(text, lower, at, word):
    int verb = _listed(word, verbs)
    if !count: first = word, starts_with_verb = verb
    count++
    verb_count += verb
    if _listed(word, reason_words): reason = 1
  String code = next <= lines.len() ? lines[next - 1] : NULL
  code = code.strip()
  String name = _declared(l, next, declarations)
  if lint_mentions(lower, history_phrases):
    l.add("comment-history", c.start, "history or unfinished work")
  if "prevent null pointer dereference" in lower ||
     "check null" in lower || "check for null" in lower:
    l.add("comment-null-guard", c.start, "narrates an obvious null guard")
  int letters = 0, upper = 1
  for (char *ch = text ? text : ""; *ch; ch++):
    if isalpha((unsigned char) *ch):
      letters++
      if islower((unsigned char) *ch): upper = 0
  int decorated = "----" in text || "====" in text
  if c.kind == <line> && (decorated || letters >= 4 && upper && count <= 8):
    l.add("section-label", c.start, "decorative or all-capitals label")
  else if count <= 4 && lower in catalog_labels:
    l.add("catalog-label", c.start, "catalog-style section label")
  if c.kind != <doc> && name && count:
    auto MapSubInt function = _content(name), prose = _content(text)
    int shared = _shared(function, prose), size = function.len()
    int verb = starts_with_verb && function.contains(first)
    if !reason && count <= 12 && (verb || shared >= (size < 2 ? size : 2)):
      l.add("restates-name", c.start, %"restates the name $name")
  // A comment followed by another comment has no statement to restate.
  if c.kind != <doc> && !name && count <= 12 && code && code[0] != '/':
    auto MapSubInt prose = _content(text), statement = _content(code)
    int size = prose.len()
    if !reason && size >= 2 && _shared(prose, statement) * 4 >= size * 3:
      l.add("restates-code", c.start, "translates the next statement")
  if c.kind == <block> && c.start <= 20:
    if verb_count >= 5 || _code_spans(text) >= 5:
      l.add("module-header-inventory", c.start,
            "the module header inventories the implementation")
  if c.kind != <doc>: return
  if (tier == "contract" || tier == "internal") &&
     declarations[next] != <template>:
    l.add("doc-comment-tier", c.start, %"doc comment in a $tier module")
  if "@param" in text || "@return" in text ||
     lint_phrase(text, "Parameters:") || lint_phrase(text, "Returns:"):
    l.add("doc-boilerplate", c.start, "parameter or return boilerplate")
  if declarations[next] != <type> && code && code.startswith("static") &&
     !isalnum((unsigned char) code[6]) && code[6] != '_':
    l.add("doc-on-static", c.start, "doc comment on a private static helper")
  if next > c.end + 1:
    l.add("detached-doc", c.start, "doc comment detached from its declaration")

/* Paragraphs of six or more words that recur in the file's comments. A doc
   comment's first paragraph, its summary, is not compared. */
static void _repeated_prose(Lint l, Comment *all, int n):
  Map owners = {}
  for (int at = 0; at < n; at++):
    List parts = all[at].text.split("\n\n")
    if all[at].kind == <doc>: parts = parts.cdr()
    foreach String part in parts:
      String normal = _normal(part).lower()
      int cursor = 0, count = 0
      Substr word
      while count < 6 && _next_word(normal, normal, cursor, word): count++
      if count < 6: continue
      Array starts = owners.setdefault(normal, [])
      starts.push(all[at].start)
  foreach Var (part, starts) in owners:
    Array each = starts
    if each.len() < 2: continue
    foreach Var start in each:
      l.add("repeated-prose", start.int(),
            "repeats prose elsewhere in the file")

/** Runs the comment rules over `l`, with the compiler `c`, `ast`, and its
    `Compiler.definition_rows` `rows` of a parsed unit, or NULLs. */
void Lint.comment_rules(Lint l, Compiler c, List ast, List rows):
  Map declarations = _documented_declarations(l, c, ast, rows)
  Comment *all = xcalloc(l.count + 1, sizeof(Comment))
  int n = _collect(l, all)
  Array lines = l.text.split("\n")
  String tier = _tier(Path.absolute(l.entry))
  for (int at = 0; at < n; at++):
    int next = all[at].end + 1
    for (; next <= lines.len(); next++):
      String text = lines[next - 1]
      if text.strip(): break
    _comment(l, all[at], lines, next, declarations, tier)
    if at + 1 < n && all[at].kind == <doc> && all[at + 1].kind == <doc> &&
       l.prev(all[at + 1].first) == all[at].last:
      l.add("stacked-doc", all[at].start, "stacked doc comments")
  _repeated_prose(l, all, n)
