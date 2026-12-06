/*  protocols.x -- built-in runtime protocol declarations

    Copyright (c) 2026 Gary William Flake.

    Declares `Block` storage views, `Iter` traversal, and `Var` boxing for
    built-in runtime types. Each declaration generates its static
    adapters and dynamic descriptor rows.
 */

#pragma once
#include "common.x"

protocol Cleanup(T) {
  void T.cleanup(T);
}

protocol Block(T) {
  void   T.clear(T);
  size_t T.len(T);
  size_t T.capacity(T);
  int    T.truth(T);
  void   T.pop(T);
  void   T.free(T);
  void   T.truncate(T, size_t length);
}

protocol Iter(T) {
  Iter T.iter(T, Iter dest);
}

/* Membership for a type that is not a `Var` container. `Var` participants
   already declare `contains`; this adoption gives the `in` operator to a
   type that holds members without boxing them. */
protocol Contains(T) {
  associated Needle = Var;
  int T.contains(T, Needle);
}

protocol Index(T) {
  associated Key = Var;
  associated Value = Var;
  Value T.getindex(T, Key);
  Value T.setindex(T, Key, Value);
  Value T.updateindex(T, Key, Symbol, Value);
  Value T.postfixindex(T, Key, Symbol);
}

protocol Container(T) {
  int T.truth(T);
  int T.equal(T, T);
  int T.compare(T, T);
}

/* Participation is explicit. The Var forward converters, Iter methods, and
   Block storage-view converters below are declared in common.x and resolve
   within this unit. Adoptions whose converters are defined elsewhere remain
   beside those converters in tokenizer.x, file.x, and string.x. A `meta`
   adoption also lets compile-time code call the members it implements. */

meta protocol Block(Array);  protocol Block(Bytes);
meta protocol Iter(Array);  protocol Iter(File);  meta protocol Iter(List);
meta protocol Iter(Map);    meta protocol Iter(String);

meta protocol Var(Array);  protocol Var(Block);  meta protocol Var(Buffer);
protocol Var(Bytes);   protocol Var(File);   protocol Var(Iter);
protocol Var(List);    meta protocol Var(Map);  protocol Var(String);
protocol Var(Symbol);  protocol Var(ulong);
protocol Var(uchar) tag <u8>;
protocol Var(ushort) tag <u16>;
protocol Var(uint) tag <u32>;

protocol Var(T) {
  associated Key = Var;
  associated Value = Var;
  associated Needle = Var;

  String T.str(T);
  String T.repr(T);
  Buffer T.write_str(T, Buffer);
  Buffer T.write_repr(T, Buffer);
  unsigned T.hash(T);
  int T.equal(T, T);
  int T.compare(T, T);
  int T.truth(T);
  Iter T.iter(T, Iter dest);
  int T.contains(T, Needle);
  T T.add(T, T);
  T T.sub(T, T);
  T T.mul(T, T);
  T T.div(T, T);
  T T.mod(T, T);
  T T.matmul(T, T);
  T T.neg(T);
  Value T.getindex(T, Key);
  Value T.setindex(T, Key, Value);
  Value T.updateindex(T, Key, Symbol, Value);
  Value T.postfixindex(T, Key, Symbol);
  T T.export_context(T, Context source);
}
