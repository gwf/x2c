/*  buffer.x -- growable text buffer with indentation support

    Copyright (c) 2025 Gary William Flake.

    `Buffer` is a text-only builder over `Block` storage. It tracks the byte
    position and leading indentation of the current line, supports nested
    tabstops, and provides bulk character writes for formatting hot paths.
    Embedded NUL is rejected because `Buffer` materializes canonical `String`s.
*/

#pragma once
#include "error-macros.x"
#include "cleanup.x"
#include "common.x"
#include "block.x"

#include <stddef.h>

/** Holds mutable text plus an indentation stack in two `Block`s.
    The `Buffer` and both `Block`s belong to the `Scope` active at construction
    unless `Buffer.move_to` transfers them. `content.bytes` is a borrowed,
    non-NUL-terminated view that any growing write may invalidate. `pos` and
    `_indent` describe the current final line; `Buffer.free` invalidates the
    `Buffer` and both backing `Block`s.
    Mutating a null Buffer raises `<bad-arg>`. Reads treat it as empty,
    and release accepts NULL.
*/
typedef struct Buffer {
  Block content, indents, size_t padding, pos, _indent;
} *Buffer;

$cleanup.by(Buffer, free);
$region.effect(Buffer.cleanup, %(free));

#include "exception.x"
#include "scope/scope.x"
#include "string/string.x"

#include <limits.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The line state a write leaves: `pos` and `_indent` of the final line. */
static typedef struct _LineState { size_t pos, indent; } _LineState;

// writing

/** Appends NUL-terminated `text` to `buf`.
    Raises: the same causes as `Buffer.write_len`.
*/
meta native Self Buffer.write(Self buf, const char *text) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.write"));
  if (!text) raise %(bad-arg (operation "Buffer.write"));
  return buf.write_len(text, strlen(text));
}

/** Appends formatted text to `buf`.
    Raises: `<format>` when formatting fails, `<alloc-fail>` when staging
    storage cannot be allocated, or a cause from `Buffer.write_len`. Existing
    text is preserved and this call appends nothing on failure.
*/
Self Buffer.printf(Self buf, const char *format, ...) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.printf"));
  /* Stage the common short case on the stack. Longer output is measured and
     allocated before writing, so formatting never truncates. */
  char stack[160], va_list args;
  va_start(args, format);
  int length = vsnprintf(stack, sizeof stack, format, args);
  va_end(args);
  if (length < 0) raise %(format (operation "Buffer.printf"));
  if ((size_t) length < sizeof stack) return buf.write_len(stack, length);
  char *bytes = xmalloc((size_t) length + 1);
  defer xfree(bytes);
  va_start(args, format);
  int written = vsnprintf(bytes, (size_t) length + 1, format, args);
  va_end(args);
  if (written < 0) raise %(format (operation "Buffer.printf"));
  return buf.write_len(bytes, length);
}

/** Appends `length` bytes from `text` to `buf`.
    `text` may be a live range inside `buf.content`, including across growth.
    A zero length accepts a null source. Raises: `<bad-arg>` for a null
    nonempty source or embedded NUL, or `<size-limit>` or `<alloc-fail>` when
    the `Buffer` cannot grow. Argument, allocation, and size failures leave the
    text and line state unchanged.
*/
meta native Self Buffer.write_len(Self buf, const char *text, size_t length) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.write_len"));
  if (!length) return buf;
  if (!text) raise %(bad-arg (operation "Buffer.write_len"));
  if (length == 1) return _write_char(buf, *text);
  if (memchr(text, '\0', length))
    raise %(bad-arg (operation "Buffer.write_len") (value 0));
  /* The line state is read before the append, which may relocate `text`,
     and stored after it, so a failed append changes nothing. */
  _LineState next = _state_after(buf, text, length);
  buf.content.append(text, length);
  buf.pos = next.pos;
  buf._indent = next.indent;
  return buf;
}

/** Appends all bytes from `src` to `buf`.
    `src` may alias `buf`, including across growth. A null or empty `src` is a
    no-op. Raises: `<bad-arg>` for a null `buf`, or `<size-limit>` or
    `<alloc-fail>` when `buf` cannot grow. Failures leave text and line state
    unchanged.
*/
meta native Self Buffer.write_buffer(Self buf, Buffer src) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.write_buffer"));
  if (!src) return buf;
  const char *text = src.content.bytes;
  size_t length = src.content.length;
  /* Compute line state before append, which may relocate storage on alias,
     and store it after, so a failed append changes nothing. */
  _LineState next = _state_after(buf, text, length);
  buf.content.append(text, length);
  buf.pos = next.pos;
  buf._indent = next.indent;
  return buf;
}

/** Removes the final `count` bytes from `buf`. */
meta native Self Buffer.unwrite(Self buf, size_t count) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.unwrite"));
  if (count > buf.content.length) count = buf.content.length;
  buf.content.truncate(buf.content.length - count);
  _recompute_line_state(buf);
  return buf;
}

// indentation

/** Appends the configured number of padding spaces. */
meta native Self Buffer.pad(Self buf) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.pad"));
  return buf.write_repeat(' ', buf.padding);
}

/** Appends a newline followed by current indentation. */
meta native Self Buffer.newline_indent(Self buf) => buf.newline().indent();

/** Appends a newline to `buf`. */
meta native Self Buffer.newline(Self buf) => buf.write_char('\n');

/** Appends the non-NUL byte `value` to `buf`.
    Raises: `<bad-arg>` when `value` is NUL, or `<size-limit>` or
    `<alloc-fail>` when the `Buffer` cannot grow. These failures leave text and
    line state unchanged.
*/
meta native Self Buffer.write_char(Self buf, char value) =>
  _write_char(buf, value);

/** Appends spaces through `buf`'s current indentation depth. */
meta native Self Buffer.indent(Self buf) =>
  buf.write_repeat(' ', buf.tabstop());

/** Appends `count` copies of the non-NUL byte `value` to `buf`.
    A zero count accepts any value. Raises: `<bad-arg>` when a nonzero write
    uses NUL, or `<size-limit>` or `<alloc-fail>` when the `Buffer` cannot
    grow. These failures leave text and line state unchanged.
*/
meta native Self Buffer.write_repeat(Self buf, char value, size_t count) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.write_repeat"));
  if (!count) return buf;
  if (!value) raise %(bad-arg (operation "Buffer.write_repeat") (value 0));
  buf.content.append_fill(&value, count);
  _advance(buf, value, count);
  return buf;
}

/** Pushes the current column as a later indentation depth.
    Raises: `<size-limit>` or `<alloc-fail>` if the stack cannot grow. Failure
    leaves the stack unchanged.
*/
meta native Self Buffer.push(Self buf) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.push"));
  buf.indents.append(&buf.pos, 1);
  return buf;
}

/** Pops one indentation depth from `buf`'s stack when present. */
meta native Self Buffer.pop(Self buf) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.pop"));
  buf.indents.try_pop(NULL);
  return buf;
}

/** Returns the indentation depth on top of the stack, or 0 when empty. */
size_t Buffer.tabstop(Buffer buf) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.tabstop"));
  if (!buf.indents) return 0;
  size_t *indents = buf.indents.bytes;
  return indents[buf.indents.length - 1];
}

// reading

/** Returns `buf.get(index)`, so `buf[index]` reads a byte. */
int Buffer.getindex(Buffer buf, int index) => buf.get(index);

/** Returns the byte at `index`, or NUL when `index` is out of range.
    Stored bytes are never NUL. Prefer `Buffer.try_get` to also report
    whether the index is present.
*/
char Buffer.get(Buffer buf, ptrdiff_t index) {
  char out;
  return buf.try_get(index, out) ? out : '\0';
}

/** Writes the byte at normalized `index` to `out` when it exists.
    Negative indexes count from the end. Returns zero for a null `Buffer`, null
    output, or missing byte and leaves `out` unchanged.
*/
int Buffer.try_get(Buffer buf, ptrdiff_t index, char &?out) {
  if (!buf) return 0;
  if (!out) return 0;
  size_t length = buf.content.length, at = index;
  if (index < 0) {
    size_t distance = (size_t) (-(index + 1)) + 1;
    if (distance > length) return 0;
    at = length - distance;
  }
  else if (at >= length) return 0;
  out = ((char *) buf.content.bytes)[at];
  return 1;
}

/** Returns the number of bytes currently stored in `buf`. */
size_t Buffer.len(Buffer buf) => buf ? buf.content.length : 0;

/** Reports whether `buf` starts with the NUL-terminated bytes of `prefix`.
    A null or empty `prefix` matches every `Buffer`, including NULL and empty.
*/
int Buffer.startswith(Buffer buf, const char *prefix) {
  if (!prefix || !*prefix) return 1;
  size_t count = strlen(prefix);
  if (!buf || buf.content.length < count) return 0;
  return memcmp(buf.content.bytes, prefix, count) == 0;
}

/** Returns a canonical copy of `buf`'s text without consuming the `Buffer`.
    A null or empty `Buffer` returns the null `String`. A nonempty result
    remains live until its owning `String` pool is released.
    Raises: `<size-limit>` when the text exceeds `String`'s representation, or
    `<alloc-fail>` while canonicalizing it.
*/
String Buffer.str(Buffer buf) {
  if (!buf) return NULL;
  if (buf.content.length > INT_MAX - 1) {
    size_t length = buf.content.length, int limit = INT_MAX - 1;
    raise %(size-limit (operation "Buffer.str") (size $length) (limit $limit));
  }
  return String.new_len(buf.content.bytes, (int) buf.content.length);
}

/** Returns `buf.str()` and frees `buf`.
    `Buffer.str` performs the conversion, so the result is a canonical `String`
    copied out of the `Buffer`. Its storage is not adopted. `buf` is released
    on success and when the conversion transfers an `Error`.
    Raises: the same causes as `Buffer.str`.
*/
String Buffer.str_free(Buffer buf) {
  defer buf.free();
  return buf;
}

/** Returns the readable representation of `Buffer`.
    Raises: the same causes as `Buffer.str` or `String` rendering.
*/
String Buffer.repr(Buffer buf) {
  if (!buf) return String.repr(NULL);
  String str = buf;
  return str.repr();
}

/** Returns nonzero when `b` contains at least one byte. */
int Buffer.truth(Buffer b) => b != NULL && b.content.length != 0;

// lifecycle

/** Allocates an empty `Buffer` with optional padding, defaulting to zero.
    `pad` writes that many spaces. Pass zero or one padding value.
    Raises: `<bad-arity>` for more than one value, or `<alloc-fail>` or
    `<size-limit>` while allocating its fixed-width backing `Block`s.
*/
meta native Buffer Buffer.new(List @padding) {
  if (padding && padding.cdr())
    raise %(bad-arity (operation "Buffer.new") (maximum 1)
            (actual $(padding.len())));
  size_t spaces = padding ? padding.car().ulong() : 0;
  Buffer buf = xmalloc(sizeof(struct Buffer));
  buf.content = Block.new(sizeof(char));
  /* Allocating the indent Block here puts it in the Buffer's owning scope.
     The first push may run under another scope. */
  buf.indents = Block.new(sizeof(size_t));
  buf.padding = spaces;
  buf.pos = buf._indent = 0;
  return buf;
}

/** Reserves room for at least `minimum` output bytes in `buf`.
    Growth may invalidate a borrowed `content.bytes` pointer but does not
    change the `Buffer` or content `Block` identity.
    Raises: `<size-limit>` or `<alloc-fail>` when the requested capacity
    cannot be provided.
*/
meta native Self Buffer.reserve(Self buf, size_t minimum) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.reserve"));
  buf.content.reserve(minimum);
  return buf;
}

/** Empties `buf` and its indentation stack without releasing capacity. */
meta native Self Buffer.clear(Self buf) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.clear"));
  buf.content.clear();
  if (buf.indents) buf.indents.clear();
  buf.pos = buf._indent = 0;
  return buf;
}

/** Moves `buf` and both owned `Block`s into `scope`, keeping their identities.
    Their lifetime then ends with the destination `Scope` unless freed earlier.
    For a nonnull `Buffer`, raises `<bad-arg>` for a null destination slot,
    `<bad-state>` if an arena allocation cannot change owners, or
    `<alloc-fail>` when an empty slot cannot acquire a `Scope`. Failure leaves
    ownership unchanged.
*/
void Buffer.move_to(Buffer buf, Scope *scope) {
  if (buf == NULL) return;
  x2c_scope_check_move(buf, scope);
  x2c_block_check_move(buf.indents, scope);
  buf.content.move_to(scope);
  buf.indents.move_to(scope);
  Scope.move(buf, scope);
}

/** Releases `buf` and both backing `Block`s, invalidating every alias. */
void Buffer.free(Buffer buf) {
  if (buf == NULL) return;
  buf.content.free();
  buf.indents.free();
  xfree(buf);
}

$region.effect(Buffer.new, %(alloc));
$region.effect(Buffer.free, %(free));
$region.effect(Buffer.str_free, %(free pool));
$region.effect(Buffer.move_to, %(move));
$region.effect(Buffer.reserve, %(summary 0 ((0 return))));
$region.effect(Buffer.clear, %(summary 0 ((0 return))));
$region.effect(Buffer.write_len, %(summary 0 ((0 return))));
$region.effect(Buffer.write, %(summary 0 ((0 return))));
$region.effect(Buffer.write_buffer, %(summary 0 ((0 return))));
$region.effect(Buffer.write_char, %(summary 0 ((0 return))));
$region.effect(Buffer.write_repeat, %(summary 0 ((0 return))));
$region.effect(Buffer.unwrite, %(summary 0 ((0 return))));
$region.effect(Buffer.pad, %(summary 0 ((0 return))));
$region.effect(Buffer.newline, %(summary 0 ((0 return))));
$region.effect(Buffer.indent, %(summary 0 ((0 return))));
$region.effect(Buffer.newline_indent, %(summary 0 ((0 return))));
$region.effect(Buffer.push, %(summary 0 ((0 return))));
$region.effect(Buffer.pop, %(summary 0 ((0 return))));
$region.effect(Buffer.printf, %(summary 0 ((0 return))));

// writing

/* `Buffer.write_len` also writes a single byte here. */
static Buffer _write_char(Buffer buf, char value) {
  if (buf == NULL) raise %(bad-arg (operation "Buffer.write_char"));
  if (!value)
    raise %(bad-arg (operation "Buffer.write_char") (value 0));
  Block content = buf.content;
  if (content.length < content.cap)
    ((char *) content.bytes)[content.length++] = value;
  else content.append(&value, 1);
  _advance(buf, value, 1);
  return buf;
}

/* line state

   `pos` is the byte position in the final line, and `_indent` counts the
   spaces that open it. Writes advance both, and `Buffer.unwrite` recomputes
   them from the text. */

/* Moves the line state past `count` copies of `value`. */
static void _advance(Buffer buf, char value, size_t count) {
  if (value == '\n') buf.pos = buf._indent = 0;
  else {
    if (value == ' ' && buf.pos == buf._indent) buf._indent += count;
    buf.pos += count;
  }
}

/* The line state once `buf` holds `text` too. */
static _LineState _state_after(Buffer buf, const char *text, size_t length) {
  size_t start = _last_line_start(text, length);
  if (start != SIZE_MAX) {
    size_t pos = length - start;
    return (_LineState) {pos, _leading_spaces(text + start, pos)};
  }
  size_t indent = buf._indent;
  if (buf.pos == buf._indent) indent += _leading_spaces(text, length);
  return (_LineState) {buf.pos + length, indent};
}

/* The offset after the last newline in `text`, or SIZE_MAX without one. */
static size_t _last_line_start(const char *text, size_t length) {
  size_t start = SIZE_MAX;
  const char *newline = memchr(text, '\n', length);
  while (newline) {
    start = (size_t) (newline - text) + 1;
    newline = memchr(text + start, '\n', length - start);
  }
  return start;
}

static size_t _leading_spaces(const char *text, size_t limit) {
  size_t n = 0;
  while (n < limit && text[n] == ' ') n++;
  return n;
}

static void _recompute_line_state(Buffer buf) {
  const char *text = buf.content.bytes, size_t length = buf.content.length;
  size_t start = length;
  while (start && text[start - 1] != '\n') start--;
  buf.pos = length - start;
  buf._indent = _leading_spaces(text + start, buf.pos);
}
