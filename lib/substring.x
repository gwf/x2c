/*  substring.x -- borrowed immutable views of String bytes */

#pragma once
#include "string/string.x"

/** An immutable view of a borrowed byte range in a `String`.
    Create a view with `Substring.new` or `String.substring`. Assignment copies
    the view without allocating. Keep the source alive and unchanged while you
    use the view. To obtain a canonical `String` in the active pool, call
    `str()` or `string()`.
*/
typedef struct Substring {
  String source;
  int offset, length;
} Substring;

/** Short name for the same borrowed view representation as Substring. */
typedef Substring Substr;

/** Returns a borrowed immutable view of the requested byte range. */
Substring String.substring(String source, int offset, int length) =>
  Substring.new(source, offset, length);

/** Borrows length bytes at offset. An invalid range raises bad-arg. */
Substring Substring.new(String source, int offset, int length) {
  if (offset < 0 || length < 0 || offset > source.len() ||
      length > source.len() - offset)
    raise %(bad-arg (operation "Substring.new")
      (offset $offset) (length $length));
  return (Substring) {source, offset, length};
}

/** Returns the byte length without allocating. */
inline int Substring.len(Substring view) => view.length;

/** Hashes the referenced bytes, independent of their source or offset. */
inline unsigned Substring.hash(Substring view) => view.length
  ? x2c_hash_bytes(
    0, (const char *) view.source + view.offset, (size_t) view.length) : 0;

/** Compares contents without materializing either view. */
inline int Substring.equal(Substring left, Substring right) =>
  left.length == right.length && (!left.length ||
    memcmp(
      (const char *) left.source + left.offset,
      (const char *) right.source + right.offset, (size_t) left.length) == 0);

/** Compares contents in bytewise lexical order. */
inline int Substring.compare(Substring left, Substring right) {
  int length = left.length < right.length ? left.length : right.length;
  int order = length ? memcmp(
    (const char *) left.source + left.offset,
    (const char *) right.source + right.offset, (size_t) length) : 0;
  if (order) return order > 0 ? 1 : -1;
  return left.length - right.length;
}

/** Materializes the same canonical String as str(). */
String Substring.string(Substring view) => view.str();

/** Materializes a canonical String in the active pool. Repeated conversion
    reuses the canonical value. The result follows its actual owning pool.
*/
String Substring.str(Substring view) => view.length
  ? x2c_string_from_bytes(
    (const char *) view.source + view.offset, view.length) : NULL;

/** Yields a borrowed view of the next word without allocating.
    Initialize the caller-owned `cursor` to zero and keep the source alive. At
    the end of the input, `cursor` and `out` stay unchanged. The loop
    `foreach (Substr word in source)` uses this cursor.
*/
int Substring.try_next(String source, int &cursor, Substring &out) {
  const char *bytes = source, int length = source.len(), index = cursor;
  while (index < length && isspace((unsigned char) bytes[index])) index++;
  if (index >= length) return 0;
  int start = index;
  while (index < length && !isspace((unsigned char) bytes[index])) index++;
  out = (Substring) {source, start, index - start};
  cursor = index;
  return 1;
}
