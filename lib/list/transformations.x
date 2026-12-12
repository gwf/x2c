/*  transformations.x -- List transformations operations */

// callbacks

/** Applies `fn` to each element in order and returns the results as a
    canonical `List`.
    Each call passes the element by value. Mapping `nil` returns `nil` without
    checking or calling `fn`. A null `fn` on nonempty input raises `<bad-arg>`.
    If the callback returns `void`, constructing the result `List` raises
    `<void-op>`.
    Raises: those causes, whatever `Func.apply` or `fn` raises, or
    `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
List List.map(List lst, Func fn) {
  if (!lst) return NULL;
  Array values = auto [];
  foreach (Var value in lst) values.push(fn.apply_value(value));
  return values;
}

/** Returns the elements `pred` accepts by ordinary `Var` truthiness.
    Elements are passed as values, and filtering `nil` gives `nil` without
    invoking or checking `pred`.
    Raises: whatever `Func.apply`, `pred`, or result truthiness raises, or
    `<alloc-fail>` or `<size-limit>` while constructing the result. A null
    `pred` on nonempty input raises `<bad-arg>` from `Func.apply`.
*/
Self List.filter(Self lst, Func pred) {
  if (!lst) return NULL;
  Array values = auto [];
  foreach (Var value in lst) if (pred.apply_value(value)) values.push(value);
  return values;
}

/** Folds `fn` over `lst` from left to right, starting at `seed`.
    Each call to `fn` takes the accumulator and the next element, in that
    order, and returns the new accumulator. With a `void` seed, the first
    element becomes the accumulator and the fold starts at the second element.
    In that case, folding `nil` returns `void`.
    Empty input requires no call to `fn`. With a `void` seed, a single element
    also requires no call. A null `fn` raises `<bad-arg>` when combining an
    element with the accumulator. Any cause raised by `fn` propagates.
*/
Var List.foldl(List lst, Var seed, Func fn) {
  struct Iter storage;
  return lst.iter(&storage).foldl(seed, fn);
}

/** Returns the first element `pred` accepts by ordinary `Var` truthiness, or
    `void`.

    Searching `nil` returns `void` without invoking or checking `pred`. Any
    cause raised by `pred` or its result's truth operation propagates. A null
    `pred` on nonempty input raises `<bad-arg>` from `Func.apply`.
*/
Var List.find(List lst, Func pred) {
  struct Iter storage;
  return lst.iter(&storage).find(pred);
}

/** True when at least one element satisfies `pred` by ordinary `Var`
    truthiness. Stops at the first accepted element. Nil is false without
    invoking or checking `pred`.

    Any cause raised by `pred` or its result's truth operation propagates. A
    null `pred` on nonempty input raises `<bad-arg>` from `Func.apply`.
*/
int List.any(List lst, Func pred) {
  struct Iter storage;
  return lst.iter(&storage).any(pred);
}

/** True when every element satisfies `pred` by ordinary `Var` truthiness.
    Stops at the first rejection. For `nil`, returns true without invoking
    or checking `pred`.

    Any cause raised by `pred` or its result's truth operation propagates. A
    null `pred` on nonempty input raises `<bad-arg>` from `Func.apply`.
*/
int List.all(List lst, Func pred) {
  struct Iter storage;
  return lst.iter(&storage).all(pred);
}

/** Applies `fn` to successive pairs of elements from `a` and `b`.
    Each call passes the element from `a` first and the element from `b`
    second. The result is as long as the shorter input. If either input is
    empty, `List.map2` skips the callback check. Otherwise, a null `fn` raises
    `<bad-arg>` from `Func.apply` on the first pair.
    Raises: whatever `Func.apply`, `fn`, or result canonicalization raises.
*/
List List.map2(List a, List b, Func fn) {
  Array values = auto [];
  for (; a && b; a = a.cdr(), b = b.cdr())
    values.push(fn.apply_values(a.car, b.car));
  return values;
}

/** Combines aligned values from two `List`s with `fn`.
    A null `fn` produces two-element pair `List`s; otherwise this is
    `List.map2`. The shorter input determines the result length.
    Raises: whatever `Func.apply`, `fn`, or result canonicalization raises.
*/
List List.zip_with(List a, List b, Func fn) {
  if (fn) return a.map2(b, fn);
  Array values = auto [];
  for (; a && b; a = a.cdr(), b = b.cdr()) values.push($(a.car, b.car));
  return values;
}

// reshaping

/** Returns a copy of `lst` ordered by `Var.compare`.
    `lst` is unchanged. There is no comparator parameter. `Var.compare` orders
    the element tags involved, so a mixed-kind `List` still sorts. A `List` of
    fewer than two cells is returned as it stands.
    Comparisons follow `Array.sort`'s libc `qsort` contract, including its
    exception for nonlocal exits. Raises: `<alloc-fail>` while constructing
    the result.
*/
Self List.sort(Self lst) {
  if (!lst || !lst.cdr()) return lst;
  Array values = auto lst;
  values.sort();
  return values;
}

/** Returns a stable sorted copy using `Array.sort_with`'s callback contract.
    The input List is unchanged. Fewer than two cells return unchanged without
    a callback. Raises: allocation and the comparator's ordinary causes.
*/
Self List.sort_with(Self lst, Func compare) {
  if (!lst || !lst.cdr()) return lst;
  Array values = auto lst;
  values.sort_with(compare);
  return values;
}

/** Returns a stable sorted copy using `Array.sort_by`'s callback contract.
    Calls `key` once per element in input order and skips the callback for
    empty input. The input List is unchanged. Raises: allocation and the key's
    ordinary causes during key extraction. Key comparisons follow
    `Array.sort_by`'s libc `qsort` exception for nonlocal exits.
*/
Self List.sort_by(Self lst, Func key) {
  if (!lst) return lst;
  Array values = auto lst;
  values.sort_by(key);
  return values;
}

/** Returns a copy of `lst` with later duplicates removed.
    The first occurrence of each value is kept and the original order is
    preserved. Duplicate detection runs through `Iter.unique`, whose state is
    held inside a `Scope` bracket that is released before returning. A `List`
    of fewer than two cells is returned as it stands.
    Raises: causes from `Map` hashing or equality, or `<alloc-fail>` or
    `<size-limit>` while constructing the result.
*/
meta native Self List.unique(Self lst) {
  if (!lst || !lst.cdr()) return lst;
  auto {
    struct Iter iter_storage, unique_storage;
    Iter iter = lst.iter(&iter_storage);
    Iter unique = iter.unique(&unique_storage);
    return unique;
  }
}

/** Flattens one level of nested `List`s into a canonical result.
    A nested `nil` contributes no element, non-`List` values retain their
    identity, and `nil` returns `nil`.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
meta native Self List.flatten(Self lst) {
  if (!lst) return lst;
  Array values = auto [];
  foreach (Var head in lst) {
    if (head is <list>) {
      List inner = head;
      foreach (Var item in inner) values.push(item);
    }
    else values.push(head);
  }
  return values;
}

/** Recursively flattens every nested `List` into a canonical result.
    Nested `nil` contributes no element and `nil` returns `nil`.
    Raises: `<alloc-fail>` or `<size-limit>` while constructing the result.
*/
meta native Self List.flatten_all(Self lst) {
  if (!lst) return lst;
  Array values = auto [];
  _flatten_into(values, lst);
  return values;
}

/** Recursively substitutes non-`List` nodes in `tree` from `alist`.
    Each association is a `List` whose first value is the key and whose second
    value is the replacement. Unmatched leaves are shared; `List` structure is
    rebuilt canonically, and `nil` returns `nil`.
    Raises: a cause from key equality, or `<alloc-fail>` or `<size-limit>`
    while constructing the result.
*/
meta native List List.sublis(List alist, List tree) {
  if (!tree) return NULL;
  return _sublis_node(alist, tree);
}

static void _flatten_into(Array values, List lst) {
  foreach (Var head in lst) {
    if (head is <list>) _flatten_into(values, head);
    else values.push(head);
  }
}

static Var _sublis_node(List alist, Var node) {
  if (node is not <list>) {
    Var replacement = alist.assoc(node);
    return replacement is void ? node : replacement;
  }
  List list = node;
  if (!list) return list;
  Array items = auto [];
  foreach (Var source in list) items.push(_sublis_node(alist, source));
  return items.list();
}
