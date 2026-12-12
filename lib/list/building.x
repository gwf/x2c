/*  building.x -- List building operations */

// conversion

/** Returns a new `List` holding the elements of `arr` in order. Building the
    cells with `cons` from the last element to the first gives a canonical
    result. Any tail common to this result and another `List` is shared. The
    call neither consumes nor frees `arr`.
    Raises: `<alloc-fail>` while constructing the result.
*/
List Array.list(Array arr) => _prepend_array(arr, NULL);

/** Returns a new `Array` holding the elements of `lst` in order. Use the
    `Array` for indexed access or in-place mutation. You own the new container
    and should free it. Only the `Var` values are copied, so the elements
    remain shared.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
    The partial result is freed.
*/
Array List.array(List lst) {
  Array output = [], result = NULL;
  defer if (result == NULL) output.free();
  foreach (Var value in lst) output.push(value);
  return result = output;
}

/** Returns the entries of `map` as a `List` of two-element `(key value)`
    `List`s, in the map's iteration order.
    This is the eager form of `Map.enumerate`: the pairs arrive as ordinary
    `List` data instead of through a cursor. An empty `map` returns nil. The
    pair cells are new; the keys and values are shared.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
meta native List Map.list(Map map) {
  Array pairs = [];
  foreach (Var (key, value) in map) pairs.push($(key, value));
  return pairs.list_free();
}

/** Returns `arr.list()` and frees `arr`.
    The conversion uses `Array.list`, so the result is canonical and may
    share existing cells, including cells owned by an ancestor pool.
    It does not adopt the `Array`'s storage. `arr` is released on success
    and when the conversion transfers an `Error`.
    Raises: `<alloc-fail>` while constructing the result.
*/
List Array.list_free(Array arr) {
  defer arr.free();
  return arr;
}

/** Collects the remaining elements of `iter` in a new `List` in iteration
    order. The call exhausts the iterator, so you can collect its elements only
    once. The call never returns for an infinite source.
    Raises: whatever the iterator's source raises, or `<alloc-fail>` while
    constructing the result.
*/
meta native List Iter.list(Iter iter) {
  Array values = auto [];
  foreach (Var item in iter) values.push(item);
  return values;
}

// building

/** Returns the concatenation of the List arguments in order.
    Each argument is one List; `@lists` splices a List of Lists. No arguments
    returns nil. The final nonempty List becomes the shared tail, and only
    preceding cells are rebuilt. Inputs are not modified.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
List List.concat(List @lists) {
  Array values = auto lists;
  return _concat_lists(values);
}

/** Returns the concatenation of exactly `list_count` `List` arguments.
    Nil is a valid argument, no sentinel is read, and the final nonempty `List`
    becomes the shared tail of the result.
    Raises: `<size-limit>` when `list_count` exceeds the supported index
    range, or `<alloc-fail>` while constructing the result.
*/
List List.concat_n(unsigned list_count, ...) {
  va_list ap;
  va_start(ap, list_count);
  List out = _concat_va(list_count, ap);
  va_end(ap);
  return out;
}

/** Returns the concatenation of `a` and `b`.
    Neither input is modified. `b` becomes the shared tail of the result, so
    only `a`'s cells are rebuilt, O(len(a)) of them. When either side is `nil`
    the other side is returned as it stands.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the copied
    prefix.
*/
Self List.append(Self a, Self b) {
  if (!a) return b;
  if (!b) return a;
  Array values = auto a;
  return _prepend_array(values, b);
}

/** Builds a `List` from exactly `element_count` `Var` arguments.
    Every argument is data, so `void` raises instead of being read as a
    terminator. A zero count returns `nil`.
    Raises: `<void-op>` when an argument is `void`, or `<alloc-fail>` or
    `<size-limit>` while constructing the result.
*/
List List.list_n(unsigned element_count, ...) {
  va_list ap;
  va_start(ap, element_count);
  List out = _list_va(element_count, ap);
  va_end(ap);
  return out;
}

/** Returns a canonical `List` with `lst`'s elements reversed.
    `cons` may reuse existing cells, and `lst` is unchanged. Reversing `nil`
    gives `nil`.
    Raises: `<alloc-fail>` while constructing the result.
*/
Self List.reverse(Self lst) {
  List rev = NULL;
  foreach (Var value in lst) rev = cons(value, rev);
  return rev;
}

static List _prepend_array(Array values, List tail) {
  Var *items = values.bytes;
  for (size_t i = values.len(); i; i--) tail = cons(items[i - 1], tail);
  return tail;
}

/* Each List is prepended to the concatenation of the ones after it. */
static List _concat_lists(Array lists) {
  List tail = NULL;
  for (int i = (int) lists.len() - 1; i >= 0; i--) {
    List current = lists[i];
    tail = current.append(tail);
  }
  return tail;
}

static List _concat_va(unsigned n, va_list ap) {
  if (n > INT_MAX) raise %(size-limit (operation "List.concat_n") (count $n));
  Array lists = auto [];
  for (unsigned i = 0; i < n; i++) lists.push(va_arg(ap, List));
  return _concat_lists(lists);
}

static List _list_va(unsigned n, va_list ap) {
  Array values = auto [];
  for (unsigned i = 0; i < n; i++) {
    Var value = va_arg(ap, Var);
    if (value is void) raise %(void-op (operation "List.list_n") (index $i));
    values.push(value);
  }
  return values;
}
