/*  splitting.x -- String splitting operations */

// trimming and splitting

/** Returns `str` with leading and trailing bytes in `chars` removed.
    `chars` is a NUL-terminated C string listing the bytes to remove, not
    a substring and not a pattern; order and repetition in it are irrelevant.
    Omitting `chars` or passing NULL uses the whitespace set " \t\n\v\f\r".
    An empty String selects no bytes, including a typed String NULL. Trimming
    stops at each end on the first byte not in the set, and `str` itself is
    returned when nothing is trimmed.
    Raises: `<bad-arity>` for more than one charset, or `<alloc-fail>`
    while constructing the result. A `String` made
    entirely of removable bytes trims to NULL, the empty `String`, without
    raising.
*/
String String.strip(String str, List @chars) {
  char *negChars = _charset(chars, "String.strip");
  if (!negChars) negChars = " \t\n\v\f\r";
  int start = 0, end = str.len();
  while (start < end && strchr(negChars, str[start])) start++;
  while (end > start && strchr(negChars, str[end - 1])) end--;
  if (start == 0 && end == str.len()) return _canonical(str);
  return String.new_len(str + start, end - start);
}

/** Removes leading bytes that appear in the optional charset argument.
    The optional `chars` argument is one `String` listing the bytes to remove,
    as in `"xxhi".lstrip("x")`. Omitting it or passing NULL removes the
    whitespace bytes `" \t\n\v\f\r"`. The result is
    canonical; null input returns NULL. An unchanged input is returned as-is.
    Raises: `<bad-arity>` for more than one charset, or `<alloc-fail>`
    while constructing a changed result.
*/
String String.lstrip(String str, List @chars) {
  char *negChars = _charset(chars, "String.lstrip");
  if (!negChars) negChars = " \t\n\v\f\r";
  int beg = 0, length = str.len();
  while (beg < length && strchr(negChars, str[beg])) beg++;
  if (beg == 0) return _canonical(str);
  return String.new(str + beg);
}

/** Removes trailing bytes that appear in the optional charset argument.
    The optional `chars` argument is one `String` listing the bytes to remove,
    as in `"hixx".rstrip("x")`. Omitting it or passing NULL removes the
    whitespace bytes `" \t\n\v\f\r"`. The result is
    canonical; null input returns NULL. An unchanged input is returned as-is.
    Raises: `<bad-arity>` for more than one charset, or `<alloc-fail>`
    while constructing a changed result.
*/
String String.rstrip(String str, List @chars) {
  char *negChars = _charset(chars, "String.rstrip");
  if (!negChars) negChars = " \t\n\v\f\r";
  int len = str.len();
  while (len > 0 && strchr(negChars, str[len - 1])) len--;
  if (len == str.len()) return _canonical(str);
  return String.new_len(str, len);
}

/** Removes the first content line's indentation from lines that share it.
    After dropping one leading newline, `String.dedent` uses the spaces and
    tabs at the start of the first content line as a prefix. It strips that
    exact prefix from each matching line, preserving any extra indentation.
    Other lines, including blank lines, stay unchanged except for a final line
    of spaces and tabs. Removing that line keeps the closing quote's
    indentation out of the result. Line endings such as `\r\n` stay intact.
    Raises: `<alloc-fail>` while constructing a changed result. Null input
    returns NULL and text with no prefix is returned as-is.
*/
meta native String String.dedent(String str) {
  if (!str) return NULL;
  int length = str.len(), skip = _newline_width(str), width = 0;
  while (skip + width < length &&
         (str[skip + width] == ' ' || str[skip + width] == '\t'))
    width++;
  String prefix = String.new_len(str + skip, width);
  String body = String.new(str + skip + width);
  if (width) body = body.replace(%"\n$prefix", "\n");
  int end = body.len(), tail = end;
  while (tail > 0 && (body[tail - 1] == ' ' || body[tail - 1] == '\t')) tail--;
  if (tail == end || (tail > 0 && body[tail - 1] != '\n')) return body;
  return String.new_len(body, tail);
}

/** Removes `prefix` when `str` starts with it and returns a canonical
    `String`.
    A null or absent prefix returns `str` unchanged; removing the complete
    `String` returns NULL.
    Raises: `<alloc-fail>` while constructing a changed result.
*/
meta native String String.remove_prefix(String str, String prefix) {
  if (!prefix || !str.startswith(prefix)) return _canonical(str);
  return String.new_len(str + prefix.len(), str.len() - prefix.len());
}

/** Removes `suffix` when `str` ends with it and returns a canonical `String`.
    A null or absent suffix returns `str` unchanged; removing the complete
    `String` returns NULL.
    Raises: `<alloc-fail>` while constructing a changed result.
*/
meta native String String.remove_suffix(String str, String suffix) {
  if (!suffix || !str.endswith(suffix)) return _canonical(str);
  return String.new_len(str, str.len() - suffix.len());
}

/** Splits `str` at the first `sep` into a three-element `List`.
    The elements are the text before the separator, the separator itself, and
    the text after it. If `str` starts with `sep`, the first element is empty.
    If `sep` is absent, the result is `str` followed by two empty `String`s.
    You can always unpack three elements and compare the middle one with `sep`
    to check for a match.
    The result and any new substrings are canonical and follow their owning
    `List` and `String` pools. The result borrows any unchanged `str` and `sep`
    elements, so a transient input must outlive the returned `List`.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
meta native List String.partition(String str, String sep) {
  String empty = NULL;
  if (!sep) return $(str, empty, empty);
  int sep_length = sep.len(), found = str.find(sep);
  if (found < 0) return $(str, empty, empty);
  String before = String.new_len(str, found);
  String after = String.new_len(
    str + found + sep_length, str.len() - found - sep_length);
  return $(before, sep, after);
}

/** Splits `str` around its final occurrence of `sep`.
    The three elements are the text before the separator, the separator itself,
    and the text after it. When `sep` is null or absent, two empty `String`s
    precede `str`. New substrings are canonical; the result follows its owning
    `List` and `String` pools. Unchanged `str` and `sep` elements are
    borrowed into the result, so a transient input must outlive the returned
    `List`.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
meta native List String.rpartition(String str, String sep) {
  String empty = NULL;
  if (!sep) return $(empty, empty, str);
  int sep_length = sep.len(), found = str.rfind(sep);
  if (found < 0) return $(empty, empty, str);
  String before = String.new_len(str, found);
  String after = String.new_len(
    str + found + sep_length, str.len() - found - sep_length);
  return $(before, sep, after);
}

/* The width of the one line break that may open a dedented text. */
static int _newline_width(String str) {
  if (str.startswith("\r\n")) return 2;
  return str.startswith("\n") ? 1 : 0;
}

/* Optional positional arguments keep their defaults at the String owner. */
module Var _optional(List values, Var fallback, String operation) {
  if (values && values.cdr())
    raise %(bad-arity (operation $operation));
  return values ? values.car() : fallback;
}

static char *_charset(List chars, String operation) {
  Var value = _optional(chars, NULL, operation);
  if (value.is_null() || value.is_nil() ||
      (value.is_integer() && !value.integer())) return NULL;
  String charset = value.string();
  return charset ? charset : "";
}
