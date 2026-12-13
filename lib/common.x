/*  common.x -- the `Var` encoding every runtime module shares

    Copyright (c) 2025 Gary William Flake.

    Every runtime module includes this one, so it owns what all of them
    share: the eight-byte `Var` encoding and its immediate boxing, and the
    declarations through which modules name each other's types and
    operations without an include cycle. Pointer-shaped `Var` extractors are
    ABI crossings whose callers establish the source kind; scalar readers
    convert other numeric tags under the `Var.convert` rules.
*/

#pragma once

#include "error-macros.x"
#include "common-types.x"

#include <float.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(CHAR_BIT == 8, "char is 8 bits");
_Static_assert(CHAR_MIN == -128 && CHAR_MAX == 127, "char is signed");
_Static_assert(sizeof(short) == 2, "short is 2 bytes");
_Static_assert(sizeof(unsigned short) == 2, "unsigned short is 2 bytes");
_Static_assert(sizeof(int) == 4, "int is 4 bytes");
_Static_assert(sizeof(unsigned) == 4, "unsigned is 4 bytes");
_Static_assert(
  SHRT_MAX == 0x7fff && SHRT_MIN == -0x7fff - 1 &&
  USHRT_MAX == 0xffffU, "short is two's complement 16-bit");
_Static_assert(
  INT_MAX == 0x7fffffff && INT_MIN == -0x7fffffff - 1 &&
  UINT_MAX == 0xffffffffU, "int is two's complement 32-bit");
_Static_assert(sizeof(float) == 4, "float is 4 bytes");
_Static_assert(sizeof(double) == 8, "double is 8 bytes");
_Static_assert(sizeof(unsigned long) == 8, "unsigned long is 8 bytes");
_Static_assert(sizeof(long long) == 8, "long long is 8 bytes");
_Static_assert(
  LONG_MAX == 0x7fffffffffffffffL &&
  LONG_MIN == -0x7fffffffffffffffL - 1L &&
  ULONG_MAX == 0xffffffffffffffffUL,
  "long is two's complement 64-bit");
_Static_assert(
  LLONG_MAX == 0x7fffffffffffffffLL &&
  LLONG_MIN == -0x7fffffffffffffffLL - 1LL &&
  ULLONG_MAX == 0xffffffffffffffffULL,
  "long long is two's complement 64-bit");
_Static_assert(sizeof(void *) == 8, "a pointer is 8 bytes");
_Static_assert(sizeof(Var) == 8, "Var is 8 bytes");
_Static_assert(
  FLT_RADIX == 2 && FLT_MANT_DIG == 24 && FLT_MAX_EXP == 128,
  "float is IEEE 754 binary32");
_Static_assert(
  DBL_MANT_DIG == 53 && DBL_MAX_EXP == 1024,
  "double is IEEE 754 binary64");

/** Data pointer into `Block`-owned raw element storage. */
typedef void *Bytes;
/** Opaque handle to `Scope`-owned mutable fixed-width storage. */
typedef struct Block *Block;
/** Opaque handle to a `Scope`-owned mutable text builder. */
typedef struct Buffer *Buffer;
/** Immediate compact name encoding with no allocation ownership. */
typedef unsigned long Symbol;
/** Borrowed immutable compiler-generated set of compact `Symbol`s. */
typedef unsigned char *SymbolSet;
/** Exact-name `Var` using a `Symbol` or a pooled canonical long spelling. */
typedef Var Atom;
/** `Scope`-owned mutable `Block` view whose elements are `Var`s. */
typedef Block Array;
/** Region owner for individually tracked runtime allocations. */
typedef struct Scope *Scope;
/** `Scope`-owned mutable table mapping `Var` keys to `Var` values. */
typedef struct Map *Map;
/** Nested canonicalization table with `Scope`-backed object storage. */
typedef struct Pool *Pool;
/** Bounded `Scope`, `Error`, `Match`, and optional canonical-pool state. */
typedef struct Context *Context;
/** Caller-owned handle to a `Context`-backed worker.
    Join the worker before freeing the handle.
*/
typedef struct Thread *Thread;
/** `Scope`-owned generic native-call adapter and optional bound context. */
typedef struct Func *Func;
/** Immutable canonical NUL-terminated bytes; NULL is the empty `String`.
    Its lifetime follows its owning `String` pool, which may be an ancestor.
*/
typedef char *String;
/** A native stdio stream handle. How the stream was opened determines who must
    close it.
*/
typedef FILE *File;
/** Mutable traversal state whose sources must outlive its iteration. */
typedef struct Iter *Iter;

// native aliases

/** Unsigned native character type. */
typedef unsigned char uchar;
/** Unsigned native short type. */
typedef unsigned short ushort;
/** Unsigned native int type. */
typedef unsigned int uint;
/** Unsigned native long type. */
typedef unsigned long ulong;

// Var descriptors

/** Caller-owned frame in this execution's active recursive rendering path. */
typedef struct RenderPath {
  const void *identity;
  struct RenderPath *previous;
} RenderPath;

int RenderPath.enter(RenderPath *path, const void *identity);
void RenderPath.leave(RenderPath *path);

/** Renders one `Var` as a display or readable `String`. */
typedef String (*VarStrFn)(Var);
/** Appends one `Var` rendering to a caller-owned `Buffer` and returns it. */
typedef Buffer (*VarWriteFn)(Var, Buffer);
/** Computes one `Var` hash; `Var.hash` normalizes a zero result. */
typedef unsigned (*VarHashFn)(Var);
/** Reports value equality for two `Var`s with the same descriptor. */
typedef int (*VarEqualFn)(Var, Var);
/** Initializes traversal in caller-provided `Iter` storage and returns it.
    The storage and any retained receiver state must outlive traversal.
*/
typedef Iter (*VarIterIntoFn)(Var, Iter);
/** Returns negative, zero, or positive for two `Var`s of one descriptor. */
typedef int (*VarCompareFn)(Var, Var);
/** Reports whether a `Var` is true. */
typedef int (*VarTruthFn)(Var);
/** Reports whether `receiver` contains `needle`. */
typedef int (*VarContainsFn)(Var receiver, Var needle);
/** Applies one descriptor-owned binary operation and returns its result. */
typedef Var (*VarBinaryFn)(Var lhs, Var rhs);
/** Applies one descriptor-owned unary operation and returns its result. */
typedef Var (*VarUnaryFn)(Var value);
/** Reads one dynamically indexed value. */
typedef Var (*VarGetIndexFn)(Var receiver, Var key);
/** Stores an indexed value and returns the assignment result. */
typedef Var (*VarSetIndexFn)(Var receiver, Var key, Var value);
/** Applies an indexed compound operation and returns the stored result. */
typedef Var (*VarUpdateIndexFn)(Var receiver, Var key, Symbol op, Var rhs);
/** Applies an indexed postfix operation and returns the prior value. */
typedef Var (*VarPostfixIndexFn)(Var receiver, Var key, Symbol op);
/** Exports a custom value from `source` into its destination `Context`.
    Implementations move owned storage and recursively export nested values.
*/
typedef Var (*VarExportContextFn)(Var value, Context source);

/* Compiler-generated TYPE.shutdown registration crosses every runtime unit.
   Declare the C ABI here instead of adding a second x2c method for it. */
void Scope_shutdown_hook(void (*hook)(void));

/** Sparse process-global callback row for one `Var` descriptor.
    Registration stores each non-NULL function pointer without ownership and
    leaves existing slots unchanged for NULL fields. Callback code must remain
    loaded until its pointer is replaced or the process ends. Callbacks run
    synchronously when their operation dispatches; registration invokes none
    and retains no callback context.
*/
typedef struct VarMethods {
  VarStrFn str, repr, VarHashFn hash, VarEqualFn equal, VarCompareFn compare;
  VarTruthFn truth, VarIterIntoFn iter, VarWriteFn write_str, write_repr;
  VarContainsFn contains, VarBinaryFn add, sub, mul, div, mod, matmul;
  VarUnaryFn neg;
  VarGetIndexFn getindex, VarSetIndexFn setindex, VarUpdateIndexFn updateindex;
  VarPostfixIndexFn postfixindex, VarExportContextFn export_context;
} VarMethods;

/** Process-global dispatch row for one `Var` tag, never freed.
    It borrows native function pointers and the canonical `name`: callback
    code must remain loaded, and the name's owning pool must outlive every
    later use of the row. A custom descriptor's `row` is -1 until its first
    box assigns one.
*/
typedef struct VarDescriptor {
  Symbol tag, int row, value_dispatch;
  VarMethods methods;
  String name;
} VarDescriptor;

#include "protocols.x"

// runtime ABI

/* Compiler-emitted raises cross every runtime unit through this ABI. */
/** Borrowed source location supplied during one compiler-generated raise.
    The pointed-to file and function spellings must outlive that call.
    `runtime` is set for a site compiled inside the runtime library.
*/
typedef struct X2CErrorSite {
  const char *file, *function, int line, runtime;
} X2CErrorSite;

/* Pass native source text before allocator diagnostics allocate. */
meta String x2c_invocation_file(void);
meta int x2c_invocation_line(void);

/* Builds native source text for internal allocator diagnostics. */
meta List _error_native_file(void) {
  String literal = x2c_invocation_file().repr();
  return %(expr (* char) (literal (* char) $literal));
}

void x2c_error_raise_operation(
  const X2CErrorSite *site, Symbol code, const char *operation);

macro Stmt $scope.fail(Expr $code, Expr $operation) {
  using _error_native_file, x2c_error_raise_operation;
  using $site;
  {
    const X2CErrorSite $site = {
      .file = $_error_native_file(), .function = __func__,
      .line = $x2c_invocation_line(), .runtime = 1};
    x2c_error_raise_operation(&$site, $code, $operation);
    __builtin_unreachable();
  }
}

#define VAR_NULL_BITS 0ul
#define VAR_VOID_BITS 0xFFFFFFFFFFFFFFFFul
#define VAR_I8_PREFIX  0x8002000200000000ul
#define VAR_U8_PREFIX  0x8002000100000000ul
#define VAR_I16_PREFIX 0x8002000400000000ul
#define VAR_U16_PREFIX 0x8002000300000000ul
#define VAR_I32_PREFIX 0x8002000600000000ul
#define VAR_U32_PREFIX 0x8002000500000000ul
#define VAR_F32_PREFIX 0x8002000700000000ul
#define VAR_LIST_PREFIX 0x0009000000000004ul
#define VAR_STRING_PREFIX 0x000B000000000001ul
#define VAR_SYMBOL_OFFSET 0x8004000000000000ul
#define VAR_NAN_BITS   0x8003000100000000ul
#define VAR_NEGINF_BITS 0x8003000200000000ul
#define VAR_POSINF_BITS 0x8003000300000000ul
#define VAR_F64_SHIFT          (1ul << 52)
#define VAR_F64_NEG_MAX_RAW    0xFFEFFFFFFFFFFFFFul
#define VAR_F64_NEG_MAX_ESCAPE 0x8003000400000000ul

void x2c_scope_thread_release(void);
void x2c_match_thread_release(void);
void x2c_static_thread_release(void);
void x2c_static_shutdown(void);
void x2c_thread_state_release(void);

/** Zero-initialized compiler storage for one dynamic local static.
    The runtime owns its fields. `payload` becomes available to the winning
    initializer before publication; an acquire returning zero observes the
    committed value. Failed attempts retain their address until teardown.
    Payload storage retains no referenced runtime objects.
*/
typedef struct X2CStatic {
  int ready;
  void *payload, *owner;
  struct X2CStatic *next;
} X2CStatic;

int x2c_static_acquire(
  X2CStatic *guard, size_t size, size_t alignment, int per_thread);
void x2c_static_commit(X2CStatic *guard);
void x2c_static_abort(void *guard);

Pool Pool.current(void);
Pool Pool.root(void);
void Pool.initialize(void);
void Pool.thread_initialize(void);
void Pool.shutdown(void);
Pool Pool.open_named(const char *name);
Pool Pool.open(void);
void Pool.close(void);
Pool Pool.detach(void);
int Pool.is_permanent(Var value);
void Pool.thread_start(void);
void x2c_descriptor_thread_start_begin(void);
void x2c_descriptor_thread_start_end(int success);
int x2c_descriptor_registration_frozen(void);

/* Read by Exception, Scope, and Pool on paths that run before Error is
   initialized, so callers read the storage itself; no accessor wraps it. */
extern threaded int x2c_error_runtime_ready;

extern File Stdin, Stdout, Stderr;
extern Var Void;
extern List nil;

int Var.is(Var v, Symbol tag);
Symbol Var.kind(Var v);

// operations other modules define

void *Var.pointer(Var var);
long Var.integer(Var v);
double Var.floating(Var v);
int Var.integer_compare(Var a, Var b);
int Var.integer_floating_compare(Var integer, Var floating);
unsigned Var.wide_hash(Var v);
int Var.wide_equal(Var a, Var b);
int Var.wide_compare(Var a, Var b);
long Var.long_value(Var v);
unsigned long Var.ulong_value(Var v);
long long Var.long_long_value(Var v);
unsigned long long Var.ulong_long_value(Var v);
long double Var.long_double_value(Var v);
Var Var.box_long(long value);
Var Var.box_ulong(unsigned long value);
Var Var.box_long_long(long long value);
Var Var.box_ulong_long(unsigned long long value);
Var Var.box_long_double(long double value);

/* x87 stores ten value bytes followed by ABI padding. */
macro Expression $var.ldouble.bytes() =>
  LDBL_MANT_DIG == 64 && LDBL_MAX_EXP == 16384 ? 10 : sizeof(long double);

String Var.str(Var v);
String Var.repr(Var v);
String Var.fallback_str(Var v);
String Var.fallback_repr(Var v);
Buffer Var.fallback_write_str(Var v, Buffer out);
Buffer Var.write_str(Var v, Buffer out);
Buffer Var.fallback_write_repr(Var v, Buffer out);
Var Var.new(Symbol tag, ...);
Symbol Symbol.new(const char *);
String String.new(const char *);
String String.join(String, List);
String String.format(String, List @);
List Var.cons(Var, List);
List List.cons(Var, List);
List cons(Var, List);

String Array.str(Array);
String Array.repr(Array);
Buffer Array.write_str(Array, Buffer);
Buffer Array.write_repr(Array, Buffer);
int Array.equal(Array, Array);
int Array.compare(Array, Array);
Iter Array.iter(Array, Iter);
int Array.contains(Array, Var);
Var Array.getindex(Array, int);
Var Array.setindex(Array, int, Var);
Var Array.updateindex(Array, int, Symbol, Var);
Var Array.postfixindex(Array, int, Symbol);

String Buffer.str(Buffer);
String Buffer.repr(Buffer);
int Buffer.truth(Buffer);

int Block.truth(Block);
void Block.free(Block);

String File.str(File);
String File.repr(File);
Buffer File.write_repr(File, Buffer);
unsigned File.hash(File f);
int File.equal(File, File);
Iter File.iter(File, Iter);

Iter Iter.iter(Iter, Iter);

String List.str(List);
String List.repr(List);
Buffer List.write_str(List, Buffer);
Buffer List.write_repr(List, Buffer);
unsigned List.hash(List l);
int List.equal(List, List);
int List.compare(List, List);
Iter List.iter(List, Iter);
int List.contains(List, Var);
Var List.getindex(List, int);

String Map.str(Map);
String Map.repr(Map);
Buffer Map.write_str(Map, Buffer);
Buffer Map.write_repr(Map, Buffer);
int Map.equal(Map, Map);
int Map.compare(Map, Map);
int Map.truth(Map);
Iter Map.iter(Map, Iter);
Iter Map.keys(Map, Iter);
Iter Map.enumerate(Map, Iter);
int Map.contains(Map, Var);
Var Map.getindex(Map, Var);
Var Map.setindex(Map, Var, Var);
Var Map.updateindex(Map, Var, Symbol, Var);
Var Map.postfixindex(Map, Var, Symbol);

String String.str(String);
String String.repr(String);
Buffer String.write_str(String, Buffer);
Buffer String.write_repr(String, Buffer);
unsigned String.hash(String s);
int String.equal(String, String);
int String.compare(String, String);
Iter String.iter(String, Iter);
int String.contains(String, String);
int String.getindex(String, int);

String Symbol.str(Symbol);
String Symbol.repr(Symbol);
Buffer Symbol.write_str(Symbol, Buffer);
Buffer Atom.write_str(Atom, Buffer);
Buffer Symbol.write_repr(Symbol, Buffer);
int Symbol.compare(Symbol, Symbol);

unsigned Var.hash(Var v);
unsigned Var.fallback_hash(Var v);
int Var.equal(Var a, Var b);
int Var.fallback_equal(Var a, Var b);
int Var.same(Var a, Var b);
int Var.compare(Var a, Var b);
int Var.fallback_compare(Var a, Var b);
int x2c_var_equal(Var a, Var b);
int x2c_var_identical(Var a, Var b);
double x2c_var_order(Var a, Var b);

Var Var.convert(Var value, Symbol target);
Var Var.convert_at(Var value, Symbol target, const X2CErrorSite *site);
long Var.long_at(Var value, const X2CErrorSite *site);
ulong Var.ulong_at(Var value, const X2CErrorSite *site);
long long Var.long_long_at(Var value, const X2CErrorSite *site);
unsigned long long Var.ulong_long_at(Var value, const X2CErrorSite *site);
long double Var.long_double_at(Var value, const X2CErrorSite *site);
int Var.truth(Var value);
int Var.fallback_truth(Var value);
meta Iter Var.fallback_iter(Var value, Iter dest);
int Var.contains(Var value, Var needle);
Var Var.add(Var lhs, Var rhs);
Var Var.sub(Var lhs, Var rhs);
Var Var.mul(Var lhs, Var rhs);
Var Var.div(Var lhs, Var rhs);
Var Var.mod(Var lhs, Var rhs);
Var Var.neg(Var value);
Var Var.getindex(Var value, Var key);
Var Var.setindex(Var value, Var key, Var replacement);
Var Var.updateindex(Var value, Var key, Symbol op, Var rhs);
Var Var.postfixindex(Var value, Var key, Symbol op);
Var Var.binary(Var lhs, Symbol op, Var rhs);
Var Var.update(Var &?lhs, Symbol op, Var rhs);
Var x2c_var_update_volatile(volatile Var &?lhs, Symbol op, Var rhs);
Var Var.postfix(Var &?lhs, Symbol op);
Var x2c_var_postfix_volatile(volatile Var &?lhs, Symbol op);

// truth and hashing

/** Returns nonzero when `iter` is not null. */
inline int Iter.truth(Iter iter) => iter != NULL;

/** Returns nonzero when `list` is not `nil`, the null empty List. */
inline int List.truth(List list) => list != NULL;

/** Returns nonzero when `string` contains at least one byte.
    The canonical empty String is null, with no allocated storage.
*/
inline int String.truth(String string) => string != NULL && *string != '\0';

/** Returns `string` as nonnull C text: "" for the empty String. A
    printf-family `%s` reads a `String` value through it.
*/
inline const char *x2c_string_text(String string) => string ? string : "";

/** Hashes an arbitrary byte block through the shared 64-bit mixer.
    `seed` distinguishes callers that hash the same bytes under different
    types; the byte width distinguishes a final partial word from zero
    padding.
*/
inline unsigned x2c_hash_bytes(
  unsigned long seed, const void *data, size_t width) {
  const unsigned char *bytes = data;
  unsigned long mixed = x2c_mix64(seed ^ (unsigned long) width);
  size_t offset = 0;
  for (; width - offset >= sizeof(unsigned long);
       offset += sizeof(unsigned long)) {
    unsigned long word;
    memcpy(&word, bytes + offset, sizeof word);
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    word = __builtin_bswap64(word);
#endif
    mixed = x2c_mix64(mixed ^ word);
  }
  if (offset < width) {
    unsigned long word = 0;
    for (unsigned shift = 0; offset < width; offset++, shift += 8)
      word |= (unsigned long) bytes[offset] << shift;
    mixed = x2c_mix64(mixed ^ word);
  }
  return x2c_hash_word(mixed);
}

/** Hashes the content of a `String` or `Substring`.
    Text under 64 bytes has its `x2c_hash_bytes` hash. Longer text is read 32
    bytes at a time in four independent lanes, which a processor runs side by
    side. Each lane takes one word with the round of XXH64, and
    `x2c_hash_bytes` then hashes the bytes that remain.
*/
unsigned x2c_hash_text(const void *text, size_t width) {
  if (width < 64) return x2c_hash_bytes(0, text, width);
  const unsigned char *bytes = text;
  unsigned long mixed = x2c_mix64((unsigned long) width);
  unsigned long lanes[4] = {
    mixed, mixed + 0x9e3779b185ebca87ul,
    mixed + 0xc2b2ae3d27d4eb4ful, mixed - 0x9e3779b185ebca87ul
  };
  for (; width >= sizeof lanes; width -= sizeof lanes, bytes += sizeof lanes)
    for (int i = 0; i < 4; i++) {
      unsigned long word;
      memcpy(&word, bytes + i * sizeof word, sizeof word);
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
      word = __builtin_bswap64(word);
#endif
      word = lanes[i] + word * 0xc2b2ae3d27d4eb4ful;
      lanes[i] = (word << 31 | word >> 33) * 0x9e3779b185ebca87ul;
    }
  mixed = lanes[0];
  for (int i = 1; i < 4; i++) mixed = x2c_mix64(mixed) ^ lanes[i];
  return x2c_hash_bytes(x2c_mix64(mixed), bytes, width);
}

/** Narrows a mixed word to the nonzero 32-bit hash the tables expect.
    The root Pool index reserves zero for an empty slot, so it maps to all
    ones; grouped Map storage marks occupancy in control bytes instead.
*/
inline unsigned x2c_hash_word(unsigned long word) {
  unsigned hash = (unsigned) x2c_mix64(word);
  return hash ? hash : -1;
}

/** Avalanches one 64-bit word.
    This is MurmurHash3's fmix64 finalizer, the shared mixer behind every
    fixed-width hash in the runtime. It is six instructions, and its low bits
    are as well distributed as its high ones, which is what `Map` masks. Use
    `x2c_hash_bytes` for a block that spans several words.
*/
inline unsigned long x2c_mix64(unsigned long word) {
  word ^= word >> 33;
  word *= 0xff51afd7ed558ccdul;
  word ^= word >> 33;
  word *= 0xc4ceb9fe1a85ec53ul;
  word ^= word >> 33;
  return word;
}

// builtins to Var

/** Reports whether `v` uses a scope-owned wide numeric box. */
inline int Var.is_wide(Var v) {
  unsigned top = v.u64 >> 48, bottom = v.u64 & 0x7;
  return (top == 0x0005 && bottom >= 0x5) || (top == 0x0007 && bottom >= 0x6);
}

/** Decodes an immediate `<f32>` `Var`. */
inline float Var.decode_f32(Var value) {
  unsigned raw = value.payload32();
  float result;
  memcpy(&result, &raw, sizeof result);
  return result;
}

/** Returns the low 32 payload bits of an immediate `Var`. */
inline unsigned Var.payload32(Var value) => (unsigned) value.u64;

/** Decodes an immediate `<f64>` `Var`. */
inline double Var.decode_f64(Var value) {
  switch (value.u64) {
    case VAR_NAN_BITS:    return __builtin_nan("");
    case VAR_NEGINF_BITS: return -1.0 / 0.0;
    case VAR_POSINF_BITS: return 1.0 / 0.0;
  }
  unsigned long raw = value.u64 == VAR_F64_NEG_MAX_ESCAPE
                    ? VAR_F64_NEG_MAX_RAW : value.u64 - VAR_F64_SHIFT;
  double result;
  memcpy(&result, &raw, sizeof result);
  return result;
}

macro Unit $var.immediate(
  Type $type, Name $method, Expr $prefix, Type $payload, Name $value) {
  inline Var Var.$method($type $value) {
    return (Var) { .u64 = $prefix | ($payload) $value };
  }
}
/** Boxes a native `char` as an immediate `<i8>` `Var`. */
$var.immediate(char, box_i8, VAR_I8_PREFIX, unsigned char, value);
/** Boxes a native `uchar` as an immediate `<u8>` `Var`. */
$var.immediate(uchar, box_u8, VAR_U8_PREFIX, uchar, value);
/** Boxes a native `short` as an immediate `<i16>` `Var`. */
$var.immediate(short, box_i16, VAR_I16_PREFIX, unsigned short, value);
/** Boxes a native `ushort` as an immediate `<u16>` `Var`. */
$var.immediate(ushort, box_u16, VAR_U16_PREFIX, ushort, value);
/** Boxes an unsigned 32-bit pattern as an immediate `<i32>` `Var`. */
$var.immediate(unsigned, box_i32_bits, VAR_I32_PREFIX, unsigned, value);
/** Boxes a native `uint` as an immediate `<u32>` `Var`. */
$var.immediate(unsigned, box_u32, VAR_U32_PREFIX, unsigned, value);

/** Boxes a native `float` as an immediate `<f32>` `Var`. */
inline Var Var.box_f32(float value) {
  unsigned raw;
  memcpy(&raw, &value, sizeof raw);
  return (Var) { .u64 = VAR_F32_PREFIX | raw };
}

/** Boxes a native `double` as an immediate `<f64>` `Var`. */
inline Var Var.box_f64(double value) {
  unsigned long raw;
  memcpy(&raw, &value, sizeof raw);
  if (value != value)                 return (Var) { .u64 = VAR_NAN_BITS };
  if (value > 0 && value == 1.0/0.0)  return (Var) { .u64 = VAR_POSINF_BITS };
  if (value < 0 && value == -1.0/0.0) return (Var) { .u64 = VAR_NEGINF_BITS };
  return (Var) { .u64 = raw == VAR_F64_NEG_MAX_RAW
                       ? VAR_F64_NEG_MAX_ESCAPE : raw + VAR_F64_SHIFT };
}

/** Boxes an `Array` value as `Var`. */
inline Var    Array.var(Array x)         => Var.new(<array>, x);
/** Boxes a `Block` value as `Var`. */
inline Var    Block.var(Block x)         => Var.new(<block>, x);
/** Boxes a `Buffer` value as `Var`. */
inline Var    Buffer.var(Buffer x)       => Var.new(<buffer>, x);
/** Boxes a `Bytes` value as `Var`. */
inline Var    Bytes.var(Bytes x)         => Var.new(<bytes>, x);
/** Boxes a `List` value as `Var`. */
inline Var    List.var(List x)           =>
  (Var) { .u64 = (unsigned long) x | VAR_LIST_PREFIX };
/** Boxes a `File` value as `Var`. */
inline Var    File.var(File x)           => Var.new(<file>, x);
/** Boxes a `Map` value as `Var`. */
inline Var    Map.var(Map x)             => Var.new(<map>, x);
/** Boxes a `String` value as `Var`. */
inline Var    String.var(String x)       =>
  (Var) { .u64 = (unsigned long) x | VAR_STRING_PREFIX };
/** Boxes a `Symbol` value as `Var`. */
inline Var    Symbol.var(Symbol x)       => x < (1ul << 51)
  ? (Var) { .u64 = x + VAR_SYMBOL_OFFSET } : Var.new(<symbol>, x);
/** Boxes an `Iter` value as `Var`. */
inline Var    Iter.var(Iter x)           => Var.new(<iter>, x);

// primitive conversions

macro Unit $scalar(Type $type, Expr $box, Expr @prefix) {
  /** Boxes a native `$type` value as `Var`. */
  inline Var $type.var($type x) => $box(@prefix, x);
  $region.effect($type.var, %(summary 0 ()));
  /** Returns the display `String` of `$type`. */
  inline String $type.str($type x) => $box(@prefix, x).str();
  /** Returns the readable representation of `$type`. */
  inline String $type.repr($type x) => $box(@prefix, x).repr();
}

$scalar(char, Var.box_i8);
$scalar(uchar, Var.box_u8);
$scalar(short, Var.box_i16);
$scalar(ushort, Var.box_u16);
$scalar(int, Var.box_i32_bits);
$scalar(uint, Var.box_u32);
$scalar(unsigned, Var.box_u32);
// Var.new keeps the float promotion that quiets signaling NaNs.
$scalar(float, Var.new, <f32>);
$scalar(double, Var.box_f64);

// indirect primitives to Var

/** Boxes a `ulong` value as `Var`. */
inline Var    ulong.var(ulong x)         => Var.box_ulong(x);

/** Returns the display `String` of `long`. */
inline String long.str(long l)           => l.var().str();

/** Returns the readable representation of `long`. */
inline String long.repr(long l)          => l.var().repr();

/** Boxes a long value as `Var`. */
inline Var    long.var(long x)           => Var.box_long(x);

// Var to builtins

/** Reports whether `value` occupies the encoding row at `top`/`bottom`. Within
    the group selected by `top`, `mask` selects the bits that distinguish the
    row. If you already have the row, you can test it with two comparisons
    without decoding the value. `var-tags.x` projects the eligible rows. If the
    decoded form includes a validity clause, use `Var.is` instead.
*/
inline int Var.is_row(
  Var value, unsigned top, unsigned long mask, unsigned long bottom) =>
  value.u64 >> 48 == top && (value.u64 & mask) == bottom;

/* Each boxed-class accessor reads its tag's encoding fields from the
   compiled ledger through `Var.tag_top` and `Var.tag_bottom`. */

/* Object rows carry their payload pointer in the low 48 bits with the
   bottom three bits reserved for the row selector, so reading one back is
   the row's top and bottom columns and a mask. */
meta unsigned long Var_tag_top(Symbol tag);
meta unsigned long Var_tag_bottom(Symbol tag);

meta static int _var_tag_top(List tag) => (int) Var_tag_top(_literal_tag(tag));

meta static int _var_tag_bottom(List tag) =>
  (int) Var_tag_bottom(_literal_tag(tag));

/* A `Literal` tag argument arrives as its resolved Symbol expression,
   `(expr TYPE (literal TYPE TEXT SYMBOL))`; the tables read the Symbol. */
meta static Symbol _literal_tag(List tag) {
  if (tag ~= %(expr ? (literal ? ? ?key))) return key;
  return 0;
}

static macro Unit $var.tag.unbox(Type $type, Name $method, Literal $tag) {
  $type Var.$method(Var);
  $region.effect(Var.$method, %(summary 0 ((0 return))));

  /** Extracts the `$type` payload of `value`, or NULL for another tag. */
  inline $type Var.$method(Var value) {
    if (value.u64 >> 48 != $_var_tag_top($tag) ||
        (value.u64 & 0x7) != $_var_tag_bottom($tag)) return NULL;
    return ($type) (value.u64 & 0x0000FFFFFFFFFFF8ul);
  }
}

$var.tag.unbox(String, string_payload, <string>);
$var.tag.unbox(Array, array_payload, <array>);
$var.tag.unbox(Block, block_payload, <block>);
$var.tag.unbox(Buffer, buffer_payload, <buffer>);
$var.tag.unbox(Bytes, bytes_payload, <bytes>);
$var.tag.unbox(File, file_payload, <file>);
$var.tag.unbox(Iter, iter_payload, <iter>);
$var.tag.unbox(List, list_payload, <list>);
$var.tag.unbox(Map, map_payload, <map>);

meta Iter Var.as_iter(Var value);
meta File Var.file(Var value);
meta Block Var.block(Var value);

// startup

/* Source-only declarations for centrally declared Block adoptions. Static
   inline definitions are in array.x/block.x; placing these at the public
   boundary keeps them in the protocol declaration view without changing C
   linkage or the generated header. */
static inline Block Array.block(Array);
static inline Block Bytes.block(Bytes);
static inline void Block.pop(Block);
static inline void Block.truncate(Block, size_t);

/** Extracts the `symbol` payload after the caller establishes the matching
    `Var` kind.
*/
inline Symbol Var.symbol(Var x) {
  Symbol symbol = x.u64 - VAR_SYMBOL_OFFSET;
  return symbol < 1ul << 51 ? symbol : 0;
}

/* Scalar readers apply the Var.convert rules. Each direct branch is a fast
   path for a tag it already recognizes and gives the same result as
   converting. The fallback converts to the named target and reads the raw
   payload; a scalar reader after conversion would recurse. Converting to a
   wide target would box, so the wide readers are their site-carrying forms
   without a site. */

/** Returns `x` as a native `char` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native char Var.char(Var x) {
  if (x is <i8> || x is <u8>) return (char) x.integer();
  return (char) x.convert(<i8>).integer();
}

/** Returns `x` as a native `uchar` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native uchar Var.uchar(Var x) {
  if (x is <u8>) return (uchar) x.integer();
  return (uchar) x.convert(<u8>).integer();
}

/** Returns `x` as a native `short` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native short Var.short(Var x) {
  if (x is <i16>) return (short) x.integer();
  return (short) x.convert(<i16>).integer();
}

/** Returns `x` as a native `ushort` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native ushort Var.ushort(Var x) {
  if (x is <u16>) return (ushort) x.integer();
  return (ushort) x.convert(<u16>).integer();
}

/** Returns `x` as a native `int` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
inline int Var.int(Var x) {
  if ((x.u64 >> 32) == (VAR_I32_PREFIX >> 32))
    return (int) x.payload32();
  return (int) x.convert(<i32>).integer();
}

/** Returns `x` as a native `uint` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native uint Var.uint(Var x) {
  if (x is <u32>) return (uint) x.integer();
  return (uint) x.convert(<u32>).integer();
}

/** Returns `x` as a native `unsigned` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native unsigned Var.unsigned(Var x) {
  if (x is <u32>) return (unsigned) x.integer();
  return (unsigned) x.convert(<u32>).integer();
}

/** Returns `x` as a native `long` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native long Var.long(Var x) => Var.long_at(x, NULL);

/** Returns `x` as a native `ulong` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native ulong Var.ulong(Var x) => Var.ulong_at(x, NULL);

/** Returns `x` as a native `long long` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native long long Var.long_long(Var x) => Var.long_long_at(x, NULL);

/** Returns `x` as a native `unsigned long long` under the `Var.convert`
    rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, out
    of floating range, or invalidly encoded.
*/
meta native unsigned long long Var.ulong_long(Var x) =>
  Var.ulong_long_at(x, NULL);

/** Returns `x` as a native `long double` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, or
    invalidly encoded.
*/
meta native long double Var.long_double(Var x) =>
  Var.long_double_at(x, NULL);

/** Returns `x` as a native `float` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, or
    invalidly encoded.
*/
meta native float Var.float(Var x) {
  if (x is <f32>) return (float) x.floating();
  return (float) x.convert(<f32>).floating();
}

/** Returns `x` as a native `double` under the `Var.convert` rules.
    Raises: `Var.convert`'s causes when the source is nonnumeric, `void`, or
    invalidly encoded.
*/
meta native double Var.double(Var x) {
  if (x is <f64>) return x.floating();
  return x.convert(<f64>).floating();
}

/** Initializes the x2c runtime once for the current process. */
void x2c_initialize(void) {
  void Atom.initialize(void), File.initialize(void);
  void Pool.initialize(void), Scope.initialize(void);
  void x2c_match_initialize(void), Logger_initialize(void);
  Scope Scope.new(void), *Scope.top(void);
  static int initialized = 0;
  if (initialized) return;
  initialized = 1;
  x2c_initialize_protocols();
  Scope.initialize();
  if (!*Scope.top()) *Scope.top() = Scope.new();
  Pool.initialize();
  Atom.initialize();
  x2c_match_initialize();
  File.initialize();
  Logger_initialize();
}

/** Runs compiler-generated runtime protocol registration. */
void x2c_initialize_protocols(void) {
}

// dynamic operator lanes

/* The compiler calls these lanes for a literal arithmetic or comparison
   operator with a `Var` operand. Two immediate `<i32>` operands compute
   here when the native result is exact; any other pair, an overflow, a zero
   divisor, or `INT_MIN / -1` takes the general operation, which owns
   promotion, wrapping, protocols, and failure. */

/** Reports whether both operands are immediate `<i32>` values. */
inline int x2c_var_i32_pair(Var lhs, Var rhs) =>
  (lhs.u64 >> 32) == (VAR_I32_PREFIX >> 32) &&
  (rhs.u64 >> 32) == (VAR_I32_PREFIX >> 32);

/** Returns `Var.add(lhs, rhs)`, adding two `<i32>` operands inline. */
inline Var x2c_var_add_lane(Var lhs, Var rhs) {
  int a = (int) lhs.payload32(), b = (int) rhs.payload32(), result;
  if (x2c_var_i32_pair(lhs, rhs) && !__builtin_add_overflow(a, b, &result))
    return Var.box_i32_bits((unsigned) result);
  return lhs.add(rhs);
}

/** Returns `Var.sub(lhs, rhs)`, subtracting two `<i32>` operands inline. */
inline Var x2c_var_sub_lane(Var lhs, Var rhs) {
  int a = (int) lhs.payload32(), b = (int) rhs.payload32(), result;
  if (x2c_var_i32_pair(lhs, rhs) && !__builtin_sub_overflow(a, b, &result))
    return Var.box_i32_bits((unsigned) result);
  return lhs.sub(rhs);
}

/** Returns `Var.mul(lhs, rhs)`, multiplying two `<i32>` operands inline. */
inline Var x2c_var_mul_lane(Var lhs, Var rhs) {
  int a = (int) lhs.payload32(), b = (int) rhs.payload32(), result;
  if (x2c_var_i32_pair(lhs, rhs) && !__builtin_mul_overflow(a, b, &result))
    return Var.box_i32_bits((unsigned) result);
  return lhs.mul(rhs);
}

/** Returns `Var.div(lhs, rhs)`, dividing two `<i32>` operands inline. */
inline Var x2c_var_div_lane(Var lhs, Var rhs) {
  int a = (int) lhs.payload32(), b = (int) rhs.payload32();
  if (x2c_var_i32_pair(lhs, rhs) && b && !(a == INT_MIN && b == -1))
    return Var.box_i32_bits((unsigned) (a / b));
  return lhs.div(rhs);
}

/** Returns `Var.mod(lhs, rhs)`, taking two `<i32>` operands' remainder
    inline.
*/
inline Var x2c_var_mod_lane(Var lhs, Var rhs) {
  int a = (int) lhs.payload32(), b = (int) rhs.payload32();
  if (x2c_var_i32_pair(lhs, rhs) && b && !(a == INT_MIN && b == -1))
    return Var.box_i32_bits((unsigned) (a % b));
  return lhs.mod(rhs);
}

/** Returns `x2c_var_equal(lhs, rhs)`, comparing two `<i32>` operands
    inline.
*/
inline int x2c_var_equal_lane(Var lhs, Var rhs) =>
  x2c_var_i32_pair(lhs, rhs) ? lhs.u64 == rhs.u64 : x2c_var_equal(lhs, rhs);

/** Returns `x2c_var_order(lhs, rhs)`, ordering two `<i32>` operands
    inline.
*/
inline double x2c_var_order_lane(Var lhs, Var rhs) {
  if (!x2c_var_i32_pair(lhs, rhs)) return x2c_var_order(lhs, rhs);
  int a = (int) lhs.payload32(), b = (int) rhs.payload32();
  return (a > b) - (a < b);
}

// index normalization

/** Normalizes one element index against `length`.
    Negative indices count once from the end. Returns -1 when the normalized
    index is outside the concrete element range.
    Raises: `<bad-arg>` when length is negative.
*/
int x2c_normalize_index(int index, int length) {
  if (length < 0)
    raise %(bad-arg (operation "x2c_normalize_index") (length $length));
  if (index < 0) index += length;
  if (index < 0 || index >= length) return -1;
  return index;
}

/** Protects an explicit slice `bound` from being treated as omitted.
    `x2c_normalize_slice` uses INT_MIN for an omitted bound, so this function
    maps INT_MIN to INT_MIN + 1. For collections shorter than INT_MAX, both
    values clamp to the same endpoint.
*/
int x2c_slice_bound(int bound) => bound == INT_MIN ? bound + 1 : bound;

/** Normalizes slice bounds and returns the resulting element count.
    Bounds change in place following x2c conventions:
    - Forward negative stops use the endpoint after the final element, so -1
      becomes len and larger magnitudes move left.
    - Start uses the concrete element domain (0..len-1) and stays within
      [-1, len], depending on step direction.
    - INT_MIN marks a missing bound. Start defaults to 0 or len - 1; stop
      defaults to the forward endpoint or the reverse sentinel before zero.
    Returns 0 if the slice is empty.
    Raises: `<bad-arg>` when step is zero or length is negative.
*/
int x2c_normalize_slice(int &start, int &stop, int step, int length) {
  if (!step || length < 0)
    raise %(bad-arg (operation "x2c_normalize_slice"));
  int orig_stop = stop;
  if (start == INT_MIN) start = (step > 0) ? 0 : length - 1;
  if (stop == INT_MIN) stop = -1;
  // normalize start against the concrete element range
  if (start < 0) {
    start += length;
    if (start < 0) start = (step < 0) ? -1 : 0;
  }
  else if (start >= length)
    start = (step < 0) ? length - 1 : length;

  // normalize negative forward stops against the endpoint after the last item
  if (stop < 0) {
    if (step > 0) stop = stop + (long long) length + 1;
    else {
      // preserve the default -1 sentinel so a reverse slice includes index 0
      if (orig_stop != INT_MIN)
        stop += length;  // explicit negative stop is relative to len
    }
  }
  // Only reverse slices have a sentinel before the first element.
  if (stop < 0) stop = step < 0 ? -1 : 0;
  if (stop > length) stop = length;
  /* The span must be strictly positive before it is counted. C division
     truncates toward zero, so an empty or reversed range would otherwise
     count one element and the caller would read a position outside the
     value. */
  long long newlen = 0;
  if (step < 0 && start > stop)
    newlen = ((long long) start - stop - 1) / -(long long) step + 1;
  else if (step > 0 && start < stop)
    newlen = ((long long) stop - start - 1) / step + 1;
  return newlen;
}

// runtime failures

/* A failed native primitive leaves shared runtime state unknown, so the
   runtime reports it on native stderr and aborts. Neither function below
   allocates, so both serve before Error is ready and while Scope or Error
   is failing. */

/** Prints `message` on native stderr and aborts. */
void x2c_fatal(const char *message) {
  fprintf(stderr, "%s\n", message);
  abort();
}

/** Aborts with `failure` and the native error number when `error` is
    nonzero.
*/
void x2c_native_check(int error, const char *failure) {
  if (!error) return;
  fprintf(stderr, "%s (%d)\n", failure, error);
  abort();
}

/** Raises `<io-fail>` for a failed native handle call, with `operation`
    naming the call as a String or Symbol and `errno` holding `error`.
*/
void x2c_io_fail(Var operation, int error) {
  raise %(io-fail (operation $operation) (errno $error));
}

#include "dispatch.x"

File Stdin, Stdout, Stderr;
/* Sentinel symmetry for Var encoding:
   - Null: all bits 0 (0x0000000000000000), raw pointer null and external nil
   - void: all bits 1 (0xFFFFFFFFFFFFFFFF), in-band "no value" sentinel */
Var Void = (Var) { .u64 = VAR_VOID_BITS };
List nil = NULL;

$region.effect(Pool.open, %(open pool));
$region.effect(Pool.open_named, %(open pool));
$region.effect(Pool.close, %(close pool));
$region.effect(Array.var, %(wrap));
$region.effect(Block.var, %(wrap));
$region.effect(Bytes.var, %(wrap));
$region.effect(Buffer.var, %(wrap));
$region.effect(List.var, %(wrap));
$region.effect(File.var, %(wrap));
$region.effect(Map.var, %(wrap));
$region.effect(String.var, %(wrap));
$region.effect(Iter.var, %(wrap));
$region.effect(Symbol.var, %(summary 0 ()));
$region.effect(long.var, %(alloc));
$region.effect(ulong.var, %(alloc));
$region.effect(Var.box_long, %(alloc));
$region.effect(Var.box_ulong, %(alloc));
$region.effect(Var.box_long_long, %(alloc));
$region.effect(Var.box_ulong_long, %(alloc));
$region.effect(Var.box_long_double, %(alloc));
$region.effect(Var.is_row, %(summary 0 ()));
$region.effect(Var.int, %(summary 0 ()));
$region.effect(Var.integer, %(summary 0 ()));
$region.effect(Var.kind, %(summary 0 ()));
$region.effect(Var.setindex,
  %(summary 0 ((2 return) (1 (param 0)) (2 (param 0)))));
$region.effect(Var.cons, %(summary 2 ((0 result) (1 result))));
$region.effect(List.cons, %(summary 2 ((0 result) (1 result))));
$region.effect(cons, %(summary 2 ((0 result) (1 result))));
$region.effect(Var.write_str, %(summary 0 ((1 return))));
$region.effect(Var.fallback_iter, %(summary 0 ((1 return))));
$region.effect(Var.as_iter, %(wrap));
$region.effect(Var.file, %(wrap));
$region.effect(Var.block, %(wrap));
$region.effect(String.new, %(alloc pool));
$region.effect(String.join, %(alloc pool));
$region.effect(String.equal, %(summary 0 ()));
$region.effect(String.write_str, %(summary 0 ((1 return))));
$region.effect(String.write_repr, %(summary 0 ((1 return))));
$region.effect(String.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(Symbol.str, %(alloc pool));
$region.effect(Symbol.write_str, %(summary 0 ((1 return))));
$region.effect(Symbol.write_repr, %(summary 0 ((1 return))));
$region.effect(Atom.write_str, %(summary 0 ((1 return))));
$region.effect(Block.free, %(free));
$region.effect(Array.getindex, %(summary 0 (((element 0) return))));
$region.effect(Array.setindex, %(summary 0 ((2 return) (2 (param 0)))));
$region.effect(Array.write_str, %(summary 0 ((1 return))));
$region.effect(Array.write_repr, %(summary 0 ((1 return))));
$region.effect(Array.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(List.write_str, %(summary 0 ((1 return))));
$region.effect(List.write_repr, %(summary 0 ((1 return))));
$region.effect(List.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(Map.getindex, %(summary 0 (((element 0) return))));
$region.effect(Map.setindex,
  %(summary 0 ((2 return) (1 (param 0)) (2 (param 0)))));
$region.effect(Map.write_str, %(summary 0 ((1 return))));
$region.effect(Map.write_repr, %(summary 0 ((1 return))));
$region.effect(Map.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(Map.keys, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(Map.enumerate, %(summary 0 ((0 (param 1)) (1 return))));
