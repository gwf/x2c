/*  array.x -- dynamic contiguous arrays of `Var` elements

    Copyright (c) 2025 Gary William Flake.

    `Array` is mutable, identity-bearing contiguous `Var` storage over `Block`.
    Every constructor returns an allocated object, including for an empty
    `Array`; assignment aliases that object, while `Array.copy` makes a shallow
    independent container. `Scope` owns its allocation unless `Array.free`
    shortens the lifetime. `Array` data may contain raw `Null` but never
    `void`.

    The declared `Block` protocol supplies `Array`'s generated `truth`, `pop`,
    `free`, and `truncate` members. `Array.pop` discards the final element;
    `Array.take_last` removes and returns it.

    Indexing and slicing normalize negative positions here. Positional
    mutation preserves the object identity, and structural mutation
    invalidates outstanding iterators.
 */

#pragma once

#include "error-macros.x"
module {
  "generics.x",
}
#include "private-keywords.x"
static keyword loop $private.loop;
#include "common.x"

/** Holds a mutable sequence of non-`void` `Var` elements. An `Array` and its
    `Block` view have the same identity. Assignment creates another alias.
    `Array.copy` creates a separate container that still borrows the objects
    its elements reference. The `Scope` active at construction owns the handle
    and backing storage. `Array.scope` creates a separate scope on first use
    for contents the array explicitly owns. `Array.free` destroys those
    contents, frees the record and backing storage, and invalidates all
    aliases.
*/
typedef Block Array;

protocol Cleanup(Array);

#include <string.h>
#include <stdarg.h>
#include <stdlib.h>
#include <limits.h>
#include <stdio.h>
#include "buffer.x"
#include "exception.x"
#include "func/func.x"
#include "iter.x"
#include "block.x"
#include "var/var.x"

$array.core.family(Array, Var);

$array.typed.operations(Array, Var, void, 0, 1);
Var Array.getindex(Array, int);
Var Array.setindex(Array, int, Var);
meta native Self Array.copy(Self);
meta native Self Array.getslice(Self, int, int, int);
meta native Self Array.setslice(Self, int, int, Self);
meta native Self Array.remslice(Self, int, int);
meta native Self Array.splice(Self, int, int, Self);
meta native int Array.index(Array, Var);
meta native int Array.count(Array, Var);
meta native Self Array.concat(Self, Self);
meta native Self Array.reverse(Self);
meta native Var Array.unshift(Array, Var);

/** Releases the `Array` and its backing storage, invalidating every alias.
    Call it to end the lifetime before the owning `Scope` does. Contents
    that the `Array` owns through `Array.scope` are destroyed with it.
*/
meta void Array.free(Array array);

$array.typed.observe(Array, Var, _compare_var);
$array.typed.iterate(Array, Var, array);

static struct ArraySortEntry {
  Var key;
  size_t index;
};

/** Reads `index`, counting negatives from the end.
    Returns `void` when the normalized index is outside the array; a null
    array reads as empty.
    Raises: `<size-limit>` outside the integer index domain.
*/
Var Array.getindex(Array array, int index) {
  if (array == NULL) return void;
  if (array.length > INT_MAX) _size_limit(0, array.length);
  index = x2c_normalize_index(index, (int) array.length);
  if (index < 0) return void;
  return ((Var *) array.bytes)[index];
}

/** Stores and returns `value`, counting negatives from the end.
    Raises: `<bad-arg>` for a null `Array` or an index outside it,
    `<size-limit>` when its length cannot be indexed, or `<void-op>` for a
    `void` value. The element is unchanged on failure.
*/
Var Array.setindex(Array array, int index, Var value) {
  if (array == NULL) raise %(bad-arg (operation "Array.setindex"));
  int requested = index, length = _int_length(array);
  index = x2c_normalize_index(index, length);
  if (index < 0)
    raise %(bad-arg (operation "Array.setindex") (index $requested));
  if (value is void) raise %(void-op (operation "Array.setindex"));
  return ((Var *) array.bytes)[index] = value;
}

/** Returns the same object as a `Block` view; no copy or transfer occurs. */
inline Block Array.block(Array x)         => (Block) x;

/** Returns the same object as an `Array` view; mutations remain shared. */
inline Array Block.array(Block x)         => (Array) x;

/** Appends exactly `element_count` variadic values to `array`.
    Values appended before a later `<void-op>`, `<size-limit>`, or
    `<alloc-fail>` remain in `array`. The caller must supply that many `Var`
    arguments.
    Raises: `<bad-arg>` for a null `array` with a positive `element_count`,
    or any cause from `Array.push`.
*/
Self Array.update_n(Self array, unsigned element_count, ...) {
  va_list ap;
  va_start(ap, element_count);
  for (unsigned i = 0; i < element_count; i++) {
    Var elem = va_arg(ap, Var);
    array.push(elem);
  }
  va_end(ap);
  return array;
}

/** Updates one boxed element while preserving its Var tag.
    Raises: `<bad-arg>` for a null `Array` or invalid index, `<size-limit>`
    when its length cannot be indexed, `<void-op>` for a `void` operand, or
    any cause from `Var.update`. The element is unchanged on failure.
*/
Var Array.updateindex(Array array, int index, Symbol op, Var rhs) {
  if (array == NULL) raise %(bad-arg (operation "Array.updateindex"));
  int requested = index, length = _int_length(array);
  index = x2c_normalize_index(index, length);
  if (index < 0)
    raise %(bad-arg (operation "Array.updateindex") (index $requested));
  if (rhs is void)
    raise %(void-op (operation "Array.updateindex") (index $requested));
  Var *arr = (Var *) array.bytes;
  return Var.update(arr[index], op, rhs);
}

/** Increments or decrements an `Array` element and returns its original value.
    An invalid index or operation leaves the element unchanged.
    Raises: `<bad-arg>` for a null `Array` or invalid index, `<size-limit>`
    when its length cannot be indexed, or any cause from `Var.postfix`.
    The element is unchanged on failure.
*/
Var Array.postfixindex(Array array, int index, Symbol op) {
  if (array == NULL) raise %(bad-arg (operation "Array.postfixindex"));
  int requested = index, length = _int_length(array);
  index = x2c_normalize_index(index, length);
  if (index < 0)
    raise %(bad-arg (operation "Array.postfixindex") (index $requested));
  Var *arr = (Var *) array.bytes;
  return Var.postfix(arr[index], op);
}

/** Returns a new `Array` holding `func` applied to each element of `array`.
    `array` itself is untouched, and elements are passed as values. An empty
    input returns a fresh empty `Array` without invoking or checking `func`.
    The callback runs front to back and is not retained. It must not mutate
    `array` during the walk; `Func` rejects a `void` result.
    Raises: whatever `Func.apply` or `func` raises, or an allocation cause
    while constructing the result. The partial result is freed.
*/
Array Array.map(Array array, Func func) {
  Array output = [], result = NULL;
  defer if (result == NULL) output.free();
  foreach (Var item in array) output.push(func.apply_value(item));
  return result = output;
}

/** Maps `func` over corresponding elements up to the shorter `Array`.
    The callback receives left then right, runs front to back, and is not
    retained. An empty input does not invoke or check it; neither input may be
    structurally mutated during the walk.
    Raises: whatever `Func.apply` or `func` raises, or an allocation cause
    while constructing the result. The partial result is freed.
*/
Array Array.map2(Array a, Array b, Func func) {
  Array output = [], result = NULL;
  defer if (result == NULL) output.free();
  size_t an = a.len(), bn = b.len(), n = (an < bn) ? an : bn;
  for (size_t i = 0; i < n; i++) output.push(func.apply_values(a[i], b[i]));
  return result = output;
}

/** Folds `fn` over `array` from `seed`, front to back. If `seed` is `void`,
    the first element becomes the accumulator and the fold starts at the second
    element. In that case an empty `Array` returns `void`. If no elements
    remain to fold, `fn` is neither checked nor called. Each call receives the
    accumulator followed by the next element, passed by value. The callback is
    not retained and must not structurally mutate `array` during the fold. Any
    cause from `Func.apply` or `fn` propagates without changing `array`.
*/
Var Array.foldl(Array array, Var seed, Func fn) {
  size_t n = array.len(), i = 0;
  Var acc = seed;
  if (acc is void) {
    if (n == 0) return void;
    acc = array[i++];
  }
  for (; i < n; i++) acc = fn.apply_values(acc, array[i]);
  return acc;
}

/** Sorts `array` in place in ascending order and returns that same `Array`.
    Call `Array.copy` first to preserve the original order. Ordering is
    `Var.compare`, which compares numbers numerically and `String`s, `Symbol`s,
    and `Atom`s by content. The sort is `qsort`, so it is not stable, and a
    null or one-element `array` is returned unchanged.

    ```x2c
    ~Array numbers = [5, 3, 9, 1];
    Array sorted = numbers.sort();
    printf("%s %d\n", numbers.repr(), sorted == numbers);
    ```
    Comparisons run inside libc `qsort` and must return normally. If an Error
    or another nonlocal exit crosses `qsort`, cleanup, memory safety, and
    container state are not guaranteed.
*/
meta native Self Array.sort(Self array) {
  if (!array || array.length < 2) return array;
  qsort(array.bytes, array.length, sizeof(Var), _sort_compare);
  return array;
}

/** Sorts `array` in place with a stable sort and returns the same `Array`. The
    borrowed comparator runs synchronously and receives two values. Its result
    converts to `int`. Return a negative value if the first comes before the
    second, zero if they compare equal, and a positive value otherwise. The
    comparator must order values consistently and must not mutate this Array.
    It may sort a different Array. A null Array or one with fewer than two
    elements returns unchanged without a call to the comparator.
    Raises: allocation, `Func.apply`, conversion, or callback causes. Failure
    leaves the original Array unchanged; temporary storage is released.
    Callback side effects are not undone.
*/
Self Array.sort_with(Self array, Func compare) {
  if (!array || array.length < 2) return array;
  size_t count = array.length;
  Array source = auto array.copy();
  Array target = auto [];
  target.resize(count);
  for (size_t width = 1; width < count; width *= 2) {
    for (size_t base = 0; base < count; base += 2 * width) {
      size_t middle = base + width < count ? base + width : count;
      size_t end = base + 2 * width < count ? base + 2 * width : count;
      size_t left = base, right = middle;
      for (size_t index = base; index < end; index++) {
        int take_right = right < end &&
          (left == middle ||
           _sort_order(compare, source[left], source[right]) > 0);
        target[index] = take_right ? source[right++] : source[left++];
      }
    }
    Array swap = source;
    source = target;
    target = swap;
  }
  memcpy(array.bytes, source.bytes, count * sizeof(Var));
  return array;
}

/** Resizes `arr`, truncating or appending `Null` elements as needed.
    Raises: `<size-limit>` when `size` exceeds the `Array` index domain, plus
    any cause from `Block` growth. Allocation and size failure do not return
    here. A growth failure leaves the length and existing elements unchanged.
*/
meta native void Array.resize(Array arr, size_t size) {
  if (size > INT_MAX) raise %(size-limit (size $size));
  if (size < arr.length) Block.truncate(arr, size);
  else if (size > arr.length) Block.append(arr, NULL, size - arr.length);
}

/** Stably sorts `array` by keys produced once per value, returning the Array.
    The borrowed callback runs front to back and must not mutate this Array.
    Keys use `Var.compare`; equal keys preserve the original element order.
    A null or empty Array invokes no callback. Sorting another Array inside
    the callback is valid. Raises: allocation, `Func.apply`, or key-extraction
    causes. Failure during key extraction leaves the original Array unchanged;
    callback side effects are not undone. Key comparisons run inside libc
    `qsort` and must return normally. If an Error or another nonlocal exit
    crosses `qsort`, cleanup, memory safety, and container state are not
    guaranteed.
*/
Self Array.sort_by(Self array, Func key) {
  if (!array) return array;
  size_t count = array.length;
  struct ArraySortEntry *entries =
    xcalloc(count, sizeof(struct ArraySortEntry));
  defer xfree(entries);
  for (size_t index = 0; index < count; index++) {
    entries[index].key = key.apply_value(array[index]);
    entries[index].index = index;
  }
  qsort(entries, count, sizeof(struct ArraySortEntry), _sort_key_compare);
  /* Each sorted index names the element to move into this position. Close
     each permutation cycle in place, marking its positions as settled. */
  for (size_t start = 0; start < count; start++) {
    if (entries[start].index == start) continue;
    Var saved = array[start];
    size_t dest = start;
    while (entries[dest].index != start) {
      size_t from = entries[dest].index;
      array[dest] = array[from];
      entries[dest].index = dest;
      dest = from;
    }
    array[dest] = saved;
    entries[dest].index = dest;
  }
  return array;
}

// binary min-heap

/** Adds `val` to `heap`, an `Array` maintained as a binary min-heap.
    The heap operations arrange an `Array` as a priority queue in place, with
    no second data structure and no extra allocation. The elements stay in
    the `Array` with the smallest at index 0. Ordering is `Var.compare`, the
    same rule `Array.sort` uses.

    `heap_push` and `Array.heap_pop` maintain the invariant, but the
    positional operations do not. After a plain `Array.push`, an assignment
    through `Array.setindex`, or any slicing, call `Array.heapify` before
    popping again.

    ```x2c
    ~Array heap = [];
    heap.heap_push(30);
    heap.heap_push(10);
    heap.heap_push(20);
    printf("%s %s\n", heap.heap_pop().repr(), heap.heap_pop().repr());
    ```
    Raises: `<bad-arg>` for a null `heap`, `<void-op>` when `val` is `void`,
    `<size-limit>` when the heap cannot grow within the `Array` index domain,
    `<alloc-fail>` when storage cannot grow, or a cause from element
    comparison. A value or earlier swap may remain when comparison fails;
    pre-insertion failures leave the heap unchanged.
*/
meta native void Array.heap_push(Array heap, Var val) {
  heap.push(val);
  int n = _int_length(heap);
  _heap_shift_up(heap, n - 1);
}

/** Removes and returns the smallest element of `heap`, or `void` if empty.
    Restoring the heap takes O(log n). Repeated calls return the elements in
    ascending order. If you built the `Array` without `Array.heap_push`, call
    `Array.heapify` first. Popping from an `Array` that never satisfied the
    heap invariant gives an unreliable result without reporting an error.
    Raises: any cause reported by element comparison while restoring the heap.
    The heap may already have removed its root when a catch receives the error.
*/
meta native Var Array.heap_pop(Array heap) {
  if (!heap.len()) return void;
  Var root = heap[0], last = heap.take_last();
  if (heap.len()) {
    heap[0] = last;
    _heap_shift_down(heap, 0);
  }
  return root;
}

/** Rearranges `heap` in place to satisfy the min-heap invariant. Call this
    before `Array.heap_pop` if you loaded the `Array` from another source,
    built it with `Array.push`, or changed it with a positional operation.
    Building the heap takes O(n), less work than pushing the elements one at a
    time.
    Raises: `<size-limit>` when `heap` exceeds the `INT_MAX` index limit that
    `Array.getindex` describes, or a cause from element comparison. Comparison
    failure may leave a partially rearranged `Array`.
*/
meta native void Array.heapify(Array heap) {
  int n = _int_length(heap);
  for (int i = (n / 2) - 1; i >= 0; i--) _heap_shift_down(heap, i);
}

/** Joins the elements of `array` into one `String` separated by `separator`.
    Elements are converted with their `str` form, so a `String` element
    contributes its bytes without quotes and a number contributes its
    digits. A null `separator` joins with nothing between elements, and an
    empty array yields the empty `String`.

    The receiver here is the `Array`. In `String.join` the separator is the
    receiver and the elements arrive as a `List`. Raises: `<alloc-fail>` or
    `<size-limit>` while rendering or canonicalizing the result, or a cause
    from an element's `write_str`.
*/
meta native String Array.join(Array array, String separator) {
  size_t n = array.length;
  if (n == 0) return "";
  Buffer buf = Buffer.new();
  for (size_t i = 0; i < n; i++) {
    Var elem = ((Var *) array.bytes)[i];
    elem.write_str(buf);
    if (separator && i < n - 1) buf.write(separator);
  }
  return buf.str_free();
}

/** Drains `iter` into a fresh `Array`. */
meta native Array Iter.array(Iter iter) {
  Array output = [], result = NULL;
  defer if (result == NULL) output.free();
  foreach (Var item in iter) output.push(item);
  return result = output;
}

/** Ends the owned lifetime when a managed local leaves its block. */
meta native void Array.cleanup(Array value) { value.free(); }

static void _size_limit(String owner, size_t size) {
  (void) owner;
  raise %(size-limit (size $size));
}

static int _int_length(Array array) {
  if (array.length > INT_MAX) {
    size_t size = array.length;
    raise %(size-limit (size $size));
  }
  return (int) array.length;
}

static int _sort_compare(const void *ap, const void *bp) {
  Var a = *(const Var *) ap, b = *(const Var *) bp;
  return a.compare(b);
}

static int _sort_order(Func compare, Var left, Var right) =>
  compare.apply_values(left, right);

static int _sort_key_compare(const void *ap, const void *bp) {
  const struct ArraySortEntry *a = ap, *b = bp;
  int order = a.key.compare(b.key);
  return order ? order : (a.index > b.index) - (a.index < b.index);
}

static void _heap_shift_up(Array heap, int i) {
  while (i > 0) {
    int p = (i - 1) / 2;
    if (heap[p].compare(heap[i]) <= 0) break;
    Var tmp = heap[p]; heap[p] = heap[i]; heap[i] = tmp;
    i = p;
  }
}

static void _heap_shift_down(Array heap, int i) {
  int n = _int_length(heap);
  loop {
    int l = (i * 2) + 1, r = l + 1, mini = i;
    if (l < n && heap[l].compare(heap[mini]) < 0) mini = l;
    if (r < n && heap[r].compare(heap[mini]) < 0) mini = r;
    if (mini == i) break;
    Var tmp = heap[i]; heap[i] = heap[mini]; heap[mini] = tmp;
    i = mini;
  }
}

static void _bad_operation(String owner, Symbol operation) {
  (void) owner;
  raise %(bad-arg (operation "Array") (action $operation));
}

static void _bad_index(String owner, int index, size_t size) {
  (void) owner;
  raise %(bad-arg (operation "Array") (index $index) (size $size));
}

static void _bad_step(String owner, int step) {
  (void) owner;
  raise %(bad-arg (operation "Array.getslice") (step $step));
}

static int _compare_var(Var a, Var b) => a.compare(b);

$region.effect(Array.free, %(free));
$region.effect(Array.cleanup, %(free));
$region.effect(Array.block, %(wrap));
$region.effect(Block.array, %(wrap));
$region.effect(Array.map, %(alloc));
$region.effect(Array.map2, %(alloc));
$region.effect(Iter.array, %(alloc));
$region.effect(Array.update_n, %(summary 0 ((0 return))));
$region.effect(Array.sort, %(summary 0 ((0 return))));
$region.effect(Array.sort_with, %(summary 0 ((0 return))));
$region.effect(
  Array.sort_by, %(summary 0 ((0 return) ((element 0) (param 0)))));

/** Raises `<bad-arg>` for an out-of-range packed-array index. */
void x2c_packed_bad_index(String owner, int index, size_t size) {
  raise %(bad-arg (operation $owner) (index $index) (size $size));
}

/** Raises `<bad-arg>` for an invalid packed-array operation. */
void x2c_packed_bad_operation(String owner, Symbol operation) {
  raise %(bad-arg (operation $owner) (action $operation));
}

/** Raises `<size-limit>` when a packed-array size exceeds bounds. */
void x2c_packed_size_limit(String owner, size_t size) {
  raise %(size-limit (operation $owner) (size $size));
}

/** Raises `<bad-arg>` for a zero or invalid packed-array slice step. */
void x2c_packed_bad_step(String owner, int step) {
  raise %(bad-arg (operation $owner) (step $step));
}

#include "meta.x"

meta List _container_option(List options, String name) {
  foreach (List row in options)
    if (row ~= %(map-entry (expr ? (literal ? ?(String key) ?)) ?value) &&
        key == name) return value;
  return NULL;
}

meta Symbol _container_kind(Type element) {
  if (element.is_named("String")) return <string>;
  if (element.is_named("Var")) return <var>;
  Type numeric = element.numeric();
  if (numeric) {
    if (numeric.car() == <float> || numeric.car() == <double>)
      return <float>;
    return <int>;
  }
  if (Type.resolve(element).car() == <*>) return <pointer>;
  return <record>;
}

meta int _container_boxable(Type element) =>
  Type.is_value(element) || Type.resolve_member(element, "var", 1);

meta Code _container_binary(Type element, String operation, Code a, Code b) {
  Symbol kind = _container_kind(element);
  if (kind == <record> || kind == <var> || kind == <string>) {
    List method = x2c_ident(operation);
    if (kind != <record> || Type.resolve_member(element, operation, 1))
      return $!( $a.$method($b) );
    return NULL;
  }
  if (operation == "equal") return $!( $a == $b );
  if (kind == <float>) return $!( Var.compare($a, $b) );
  if (kind == <pointer>)
    return $!( ((uintptr_t) $a > (uintptr_t) $b) -
               ((uintptr_t) $a < (uintptr_t) $b) );
  return $!( ($a > $b) - ($a < $b) );
}

/* A new boxed family uses handle identity for Map keys. */
meta Code _container_identity(String name, Symbol tag) {
  List binding = x2c_binding_for(%(boxed-identity $name), "registered");
  return $!Unit{
    static int $binding = (x2c_register_tagged_descriptor(
      $tag, $name, (VarMethods){
        .equal = Var_fallback_equal, .hash = Var_fallback_hash,
        .compare = Var_fallback_compare }), 1);
  };
}

macro Unit $array.packed.search(Type $family, Type $element,
  Literal $owner
) {
  static inline int _packed_same($element a, $element b) =>
    $_container_binary($element, "equal", a, b);
  $array.core.search($family, $element, _packed_same);
  $array.search($family, $element, $owner, x2c_packed_size_limit);
}

macro Unit $array.packed.observe(Type $family, Type $element) {
  static inline int _packed_compare($element a, $element b) =>
    $_container_binary($element, "compare", a, b);
  $array.typed.observe($family, $element, _packed_compare);
}

macro Unit $array.packed.ordering(Type $family, Type $element) {
  static inline int _packed_compare($element a, $element b) =>
    $_container_binary($element, "compare", a, b);
  $array.core.compare($family, $element, _packed_compare);
  int $family.compare($family a, $family b) => a.compare_elements(b);
}

/* Keep a named template call compact in the public macro definition. */
meta List _container_call(String name, List arguments) =>
  $("x2c.template", name, arguments);

meta List _packed_array(String name, Type element, List options, int builtin) {
  Type family = $(name);
  Symbol kind = _container_kind(element);
  Code box = _container_option(options, "box");
  Code tag = _container_option(options, "tag");
  int boxed = tag || (box && Code.value(box).truth());
  if (boxed && !_container_boxable(element))
    x2c_diagnostic_fail(%"array.of: $(element.spelling()) cannot be boxed");
  List types = $(family, element), named = $(family, element, name);
  Array methods = [];
  if (!builtin)
    methods.push(_container_call("array.packed.typedef", $(x2c_ident(name))));
  methods.push(_container_call("array.packed.sequence", named));
  int comparable =
    kind != <record> || Type.resolve_member(element, "equal", 1);
  if (comparable)
    methods.push(_container_call("array.packed.search", named));
  if (kind != <record> || Type.resolve_member(element, "compare", 1)) {
    if (boxed)
      methods.push(_container_call("array.packed.observe", types));
    else
      methods.push(_container_call("array.packed.ordering", types));
  }
  if (kind == <int>)
    methods.push(_container_call("array.typed.update.integer", types));
  if (kind == <float>)
    methods.push(_container_call("array.typed.update.floating", types));
  if (kind == <string>)
    methods.push(_container_call("array.typed.update.string", $(family)));
  if (!builtin)
    methods.push(_container_call("array.packed.views", types));
  if (boxed) {
    List unbox = x2c_ident(name.lower());
    List prepare = x2c_binding_for(%(array-export $name), "prepare");
    if (kind == <string> || kind == <var> || kind == <record> ||
        element.is_named("Array") || element.is_named("Map") ||
        element.is_named("List")) {
      List args = $(family, element, prepare, kind == <string>);
      methods.push(_container_call("array.packed.prepared", args));
    }
    else
      methods.push(_container_call("array.packed.movable", $(family, prepare)));
    Symbol symbol = tag ? Code.value(tag) : name.lower().symbol();
    List args = $(family, element, name, unbox, symbol, prepare);
    methods.push(_container_call("array.packed.publish", args));
    if (builtin)
      methods.push(_container_call("array.packed.meta", $(family, unbox)));
    else methods.push(_container_identity(name, symbol));
  }
  else {
    methods.push(_container_call("array.packed.protocols", $(family)));
    if (comparable)
      methods.push(_container_call("array.packed.contains", $(family)));
  }
  return methods.list_free();
}

macro Unit $array.of(Name $name, Type $element, Entry @options) {
  @_packed_array($name, $element, $options, 0)
}

macro Unit $array.builtin(Name $name, Type $element, Entry @options) {
  @_packed_array($name, $element, $options, 1)
}
