/*  runtime.x -- runtime lifetime contracts */

// runtime effects

/* Transitional runtime rows keep the original headers usable while generating
   the first compiler that can read their declarations. */
static Map runtime = _typed_families(
  %{
    "Scope_malloc": (alloc),           "Scope_calloc": (alloc),
    "Scope_memdup": (alloc),           "Scope_malloc_finalized": (alloc),
    "xmalloc": (alloc),                "xcalloc": (alloc),
    "xmemdup": (alloc),                "xrealloc": (alloc moved),
    "Scope_realloc": (alloc moved),    "String_malloc": (alloc pool),
    "String_new": (alloc pool),        "String_new_len": (alloc pool),
    "String_new_fill": (alloc pool),
    "String_printf": (alloc pool),     "String_vprintf": (alloc pool),
    "MapSubInt_strings": (alloc),
    "Block_new": (alloc),              "Bytes_new": (alloc),
    "Array_new": (alloc),              "Map_new": (alloc),
    "Buffer_new": (alloc),             "Map_new_capacity": (alloc),
    "Array_copy": (alloc),             "Array_concat": (alloc),
    "Array_getslice": (alloc),         "Array_remslice": (alloc),
    "Array_splice": (alloc),           "Array_map": (alloc),
    "Array_map2": (alloc),             "Map_copy": (alloc),
    "List_array": (alloc),             "SymbolSet_encode": (alloc),
    "Url_parse_query": (alloc),        "Args_parse": (alloc),
    "String_base64_decode_bytes": (alloc),
    "String_base64url_decode_bytes": (alloc),
    "String_hex_decode_bytes": (alloc),
    "Scope_malloc_in": (alloc slot),   "Scope_calloc_in": (alloc slot),
    "Scope_memdup_in": (alloc slot),
    "Scope_malloc_finalized_in": (alloc slot),
    "cons": (summary 2 ((0 result) (1 result))),                    "Var_cons": (summary 2 ((0 result) (1 result))),
    "List_cons": (summary 2 ((0 result) (1 result))),
    "Array_push": (summary 0 ((1 (param 0)) (2 (param 0)))),             "Array_insert": (summary 0 ((1 (param 0)) (2 (param 0)))),
    "Array_unshift": (summary 0 ((1 (param 0)) (2 (param 0)))),          "Array_setindex": (summary 0 ((1 (param 0)) (2 (param 0)))),
    "Map_setindex": (summary 0 ((1 (param 0)) (2 (param 0)))),           "Map_set": (summary 0 ((1 (param 0)) (2 (param 0)))),
    "Map_setdefault": (summary 0 ((1 (param 0)) (2 (param 0)))),         "Var_setindex": (summary 0 ((1 (param 0)) (2 (param 0)))),
    "Var_map": (summary 0 ((0 return))),                 "Map_var": (summary 0 ((0 return))),
    "Symbol_var": (summary 0 ()),      "Var_integer": (summary 0 ()),
    "Var_is_row": (summary 0 ()),       "Var_kind": (summary 0 ()),
    "Var_int": (summary 0 ()),          "Var_is_void": (summary 0 ()),
    "Var_is_nil": (summary 0 ()),       "Var_is_atom": (summary 0 ()),
    "Map_len": (summary 0 ()),
    "List_append": (alloc pool), "Atom_intern": (alloc pool),
    "String_join": (alloc pool),       "List_len": (summary 0 ()),         "String_equal": (summary 0 ()),
    "Symbol_str": (alloc pool),
    "int_var": (summary 0 ()),          "uint_var": (summary 0 ()),
    "char_var": (summary 0 ()),         "uchar_var": (summary 0 ()),
    "short_var": (summary 0 ()),        "ushort_var": (summary 0 ()),
    "float_var": (summary 0 ()),        "double_var": (summary 0 ()),
    "long_var": (alloc),                "Var_box_long": (alloc),
    "ulong_var": (alloc),               "Var_box_ulong": (alloc),
    "Var_box_long_long": (alloc),       "Var_box_ulong_long": (alloc),
    "Var_box_long_double": (alloc),     "Var_clone_wide": (alloc),
    "Func_var": (summary 0 ((0 return))),
    "List_car": (summary 0 ((0 return))),
    "List_cdr": (summary 0 ((0 return))),
    "Array_getindex": (summary 0 (((element 0) return))),
    "Array_shift": (summary 0 (((element 0) return))),
    "Array_take_last": (summary 0 (((element 0) return))),
    "Array_remove": (summary 0 (((element 0) return))),
    "Map_getindex": (summary 0 (((element 0) return))),
    "Map_get": (summary 0 (((element 0) return))),
    "Map_del": (summary 0 (((element 0) return))),
    "Array_block": (summary 0 ((0 return))),              "Block_array": (summary 0 ((0 return))),
    "String_lower": (summary 2 ((0 return))),
    "String_upper": (summary 2 ((0 return))),
    "String_capitalize": (summary 2 ((0 return))),
    "String_strip": (summary 2 ((0 return))),
    "String_add": (summary 2 ((0 return) (1 return))),
    "puts": (summary 0 ()),             "File_puts": (summary 0 ()),
    "assert": (summary 0 ()),
    "Var_array": (summary 0 ((0 return))),               "Array_var": (summary 0 ((0 return))),
    "Var_list": (summary 0 ((0 return))),                "List_var": (summary 0 ((0 return))),
    "Var_string": (summary 0 ((0 return))),              "String_var": (summary 0 ((0 return))),
    "Var_block": (summary 0 ((0 return))),               "Block_var": (summary 0 ((0 return))),
    "Var_buffer": (summary 0 ((0 return))),              "Buffer_var": (summary 0 ((0 return))),
    "Array_free": (free),              "Array_list_free": (free pool),
    "Array_cleanup": (free),           "Map_cleanup": (free),
    "Block_free": (free),              "Block_cleanup": (free),
    "Bytes_cleanup": (free),           "Buffer_free": (free),
    "Buffer_cleanup": (free),          "Context_close": (free),
    "Context_cleanup": (free),         "Scope_free": (free scope),
    "xfree": (free scope),
    "Scope_destroy": (close local),        "Scope_cleanup": (close local),
    "Scope_open": (open scope),      "Scope_close": (close scope),
    "Pool_open": (open pool),          "Pool_close": (close pool),
    "Pool_open_named": (open pool),
    "Scope_push": (open slot),         "Scope_pop": (close slot),
    "Scope_move": (move),              "Context_export": (exit),
    "Block_move_to": (move),           "Buffer_move_to": (move),
    "Map_move_to": (move),             "Var_move_wide_to": (move),
    "List_promote": (exit),            "String_promote": (exit),
    "Atom_promote": (exit),
    "Var_as_iter": (summary 0 ((0 return))),             "Iter_var": (summary 0 ((0 return))),
    "Var_array_payload": (summary 0 ((0 return))),       "Var_block_payload": (summary 0 ((0 return))),
    "Var_buffer_payload": (summary 0 ((0 return))),      "Var_bytes_payload": (summary 0 ((0 return))),
    "Var_file_payload": (summary 0 ((0 return))),        "Var_iter_payload": (summary 0 ((0 return))),
    "Var_list_payload": (summary 0 ((0 return))),        "Var_map_payload": (summary 0 ((0 return))),
    "Var_adnode": (summary 0 ((0 return))),              "AdNode_var": (summary 0 ((0 return))),
    "Var_token": (summary 0 ((0 return))),               "Token_var": (summary 0 ((0 return))),
    "Var_file": (summary 0 ((0 return))),                "File_var": (summary 0 ((0 return))),
    "Var_job": (summary 0 ((0 return))),                 "Job_var": (summary 0 ((0 return))),
    "Var_jsonbool": (summary 0 ((0 return))),            "Var_regexcapture": (summary 0 ((0 return))),
    "Var_regexmatch": (summary 0 ((0 return))),          "Var_regex": (summary 0 ((0 return))),
    "List_job": (alloc final),
    "Job_start": (summary 0 ((0 return))),
    "String_lines": (summary 1 ((0 result))),
    "String_words": (summary 1 ((0 result))),
    "String_splits": (summary 1 ((0 result) (1 result))),
    "Var_fallback_iter": (summary 0 ((1 return))),
    "String_write_str": (summary 0 ((1 return))),
    "String_write_repr": (summary 0 ((1 return))),
    "List_write_str": (summary 0 ((1 return))),
    "List_write_repr": (summary 0 ((1 return))),
    "Var_write_str": (summary 0 ((1 return))),
    "Var_write_repr": (summary 0 ((1 return))),
    "Symbol_write_str": (summary 0 ((1 return))),
    "Symbol_write_repr": (summary 0 ((1 return))),
    "Atom_write_str": (summary 0 ((1 return))),
    "Atom_write_repr": (summary 0 ((1 return))),
    "Array_write_str": (summary 0 ((1 return))),
    "Array_write_repr": (summary 0 ((1 return))),
    "Map_write_str": (summary 0 ((1 return))),
    "Map_write_repr": (summary 0 ((1 return))),
    "Buffer_reserve": (summary 0 ((0 return))),
    "Buffer_clear": (summary 0 ((0 return))),
    "Buffer_write_len": (summary 0 ((0 return))),
    "Buffer_write": (summary 0 ((0 return))),
    "Buffer_write_char": (summary 0 ((0 return))),
    "Buffer_write_code_point": (summary 0 ((0 return))),
    "Buffer_write_repeat": (summary 0 ((0 return))),
    "Buffer_unwrite": (summary 0 ((0 return))),
    "Buffer_pad": (summary 0 ((0 return))),
    "Buffer_newline": (summary 0 ((0 return))),
    "Buffer_indent": (summary 0 ((0 return))),
    "Buffer_newline_indent": (summary 0 ((0 return))),
    "Buffer_push": (summary 0 ((0 return))),
    "Buffer_pop": (summary 0 ((0 return))),
    "Buffer_printf": (summary 0 ((0 return))),
    "Array_update_n": (summary 0 ((0 return))),
    "Array_reverse": (summary 0 ((0 return))),
    "Array_setslice": (summary 0 ((0 return))),
    "Array_sort": (summary 0 ((0 return))),
    "Array_sort_with": (summary 0 ((0 return))),
    "Array_sort_by": (summary 0 ((0 return))),
    "Map_update_n": (summary 0 ((0 return))),
    "Map_merge": (summary 1 ((0 return))),
    "Map_merge_with": (summary 1 ((0 return))),
    "Scope_new": (summary 0 ()),       "Scope_new_named": (summary 0 ()),
    "Context_open": (summary 0 ()),    "Context_current": (summary 0 ()),
    "Iter_new": (alloc),               "Iter_array": (alloc),
    "Iter_list": (alloc pool),
    "Iter_next": (summary 0 ()),       "Iter_count": (summary 0 ()),
    "Iter_sum": (summary 0 ()),        "Iter_product": (summary 0 ()),
    "Iter_max": (summary 0 ()),        "Iter_min": (summary 0 ()),
    "Array_iter": (summary 0 ((0 (param 1)) (1 return))),
    "List_iter": (summary 0 ((0 (param 1)) (1 return))),
    "Map_iter": (summary 0 ((0 (param 1)) (1 return))),
    "Map_keys": (summary 0 ((0 (param 1)) (1 return))),
    "Map_enumerate": (summary 0 ((0 (param 1)) (1 return))),
    "String_iter": (summary 0 ((0 (param 1)) (1 return))),
    "Var_iter": (summary 0 ((0 (param 1)) (1 return))),
    "range": (summary 0 ((3 return))),
    "Iter_map": (summary 0 ((0 (param 2)) (1 (param 2)) (2 return))),
    "Iter_filter": (summary 0 ((0 (param 2)) (1 (param 2)) (2 return))),
    "Iter_zip": (summary 0 ((0 (param 2)) (1 (param 2)) (2 return))),
    "Iter_chain": (summary 0 ((0 (param 2)) (1 (param 2)) (2 return))),
    "Iter_accumulate": (summary 0 ((0 (param 2)) (1 (param 2)) (2 return))),
    "Iter_enumerate": (summary 0 ((0 (param 2)) (2 return))),
    "Iter_repeat": (summary 0 ((0 (param 2)) (2 return))),
    "Iter_head": (summary 0 ((0 (param 2)) (2 return))),
    "Iter_unique": (summary 1 ((0 (param 1)) (1 return))),
    "Iter_zip_with":
      (summary 0 ((0 (param 3)) (1 (param 3)) (2 (param 3)) (3 return))),
    "Iter_map2":
      (summary 0 ((0 (param 3)) (1 (param 3)) (2 (param 3)) (3 return))),
    "Iter_scan":
      (summary 0 ((0 (param 3)) (1 (param 3)) (2 (param 3)) (3 return)))
  });

/** Reports whether `value` is a valid `$region.effect` contract datum. */
int Compiler.valid_region_effect(Var value) {
  if (value in %((alloc) (alloc slot) (alloc pool) (alloc final)
                 (alloc moved) (free)
                 (free scope) (free pool) (close local) (open scope)
                 (open pool) (open slot) (close scope) (close pool) (close slot)
                 (move) (exit)))
    return 1;
  match (value) case %(summary ?(int owner) ?(List sinks)): {
    if (owner < 0 || owner > 3) return 0;
    foreach (Var row in sinks) {
      match (row) {
        case %(?(int index) ?target)
          if (index >= 0 && _valid_sink(target)): continue;
        case %((element ?(int index)) ?target)
          if (index >= 0 && _valid_sink(target)): continue;
      }
      return 0;
    }
    return 1;
  }
  return 0;
}

/** Installs cross-unit `$region.effect` rows from `globs` onto `c`. */
void Compiler.install_region_effects(Compiler c, Map globs) {
  if (globs == NULL) return;
  foreach (Var (key, value) in globs)
    if (key ~= %("source-node" (region-effect ?)) &&
        value ~= %(region-effect ?(String name) ?effect))
      c.region_effects[name] = effect;
}

/** The owner of the storage the operation `name` returns: `<scope>` for
    the active Scope, `<slot>` for the Scope its first argument names,
    `<pool>` for the canonical-value pool, or 0 when nothing is known. What
    the operation does to its arguments is a separate fact.
*/
Symbol Compiler.region_result(Compiler c, String name) {
  match (_lookup_effect(c, name)) {
    case %(alloc slot): return <slot>;
    case %(alloc pool): return <pool>;
    case %(alloc *): return <scope>;
    case %(free pool): return <pool>;
    case %(summary ?(int owner) *): {
      if (owner & 1) return <scope>;
      if (owner & 2) return <pool>;
      return 0;
    }
  }
  return 0;
}

/** The runtime's transparent representation conversions preserve the handle
    itself. A return sink permits an alias of an argument. */
int Compiler.region_wrapper(Compiler c, String name) =>
  _lookup_effect(c, name) == %(summary 0 ((0 return))) && name in %(
    "ArrayChar_block" "ArrayChar_var" "ArrayDbl_block" "ArrayDbl_var"
    "ArrayFloat_block" "ArrayFloat_var" "ArrayInt_block" "ArrayInt_var"
    "ArrayLong_block" "ArrayLong_var" "ArrayShort_block" "ArrayShort_var"
    "ArrayString_block" "ArrayString_var" "Array_block" "Array_var"
    "Block_array" "Block_var" "Buffer_var" "File_var" "Func_var" "Iter_var"
    "Job_var" "List_var" "MapIntInt_var" "MapLongDouble_var"
    "MapStringInt_var" "MapStringString_var" "MapSubInt_var" "Map_var"
    "String_var" "Token_var" "Var_array" "Var_array_payload" "Var_arraychar"
    "Var_arraydbl" "Var_arrayfloat" "Var_arrayint" "Var_arraylong"
    "Var_arrayshort" "Var_arraystring" "Var_as_iter" "Var_block"
    "Var_block_payload" "Var_buffer" "Var_buffer_payload"
    "Var_bytes_payload" "Var_file" "Var_file_payload" "Var_iter_payload"
    "Var_job" "Var_jsonbool" "Var_list" "Var_list_payload" "Var_map"
    "Var_map_payload" "Var_mapintint" "Var_maplongdouble" "Var_mapstringint"
    "Var_mapstringstring" "Var_mapsubint" "Var_regex" "Var_regexcapture"
    "Var_regexmatch" "Var_string" "Var_token");

/** Reports whether a declared contract or runtime row proves the lifetime
    effects of `name`.
*/
int Compiler.has_region_row(Compiler c, String name) =>
  (c && c.region_effects && name in c.region_effects) || name in runtime;

/** The declared or runtime effect row for `name`, such as `(open scope)` or
    `(exit)`, or void when no row applies.
*/
Var Compiler.region_effect(Compiler c, String name) =>
  _lookup_effect(c, name);

// runtime lifetime contracts

module Var _effect(Walk &w, String name) {
  Var effect;
  if (w.audit && w.effects && w.effects.try_get(name, effect))
    return effect;
  return _lookup_effect(w.c, name);
}

static Var _lookup_effect(Compiler c, String name) {
  Var effect;
  if (c && c.region_effects && c.region_effects.try_get(name, effect))
    return effect;
  return runtime[name];
}

static int _valid_sink(Var value) {
  if (value in %(return result static unknown retained)) return 1;
  match (value) case %((!or param raw) ?(int index)): return index >= 0;
  return 0;
}

/* typed families

   The macros that generate `Array` and `Map` also generate each typed
   family, so a typed member has the row of the boxed member of the same
   name, as `ArrayInt_copy` has the row of `Array_copy`. A typed family
   crosses to `Var` as its boxed family does, and a conversion between the
   two families allocates. */
static Map _typed_families(Map rows) {
  List names = rows.keys();
  foreach (List family in %(
      ("Array" "ArrayChar" "ArrayShort" "ArrayInt" "ArrayLong" "ArrayFloat"
       "ArrayDbl" "ArrayString")
      ("Map" "MapIntInt" "MapLongDouble" "MapStringString" "MapStringInt"
       "MapSubInt")))
    foreach (String typed in family.cdr())
      _typed_family(rows, names, family.car(), typed);
  return rows;
}

static void _typed_family(Map rows, List names, String boxed, String typed) {
  String prefix = %"$(boxed)_", lower = boxed.lower();
  foreach (String name in names)
    if (name.startswith(prefix)) rows[typed + name[boxed.len():]] = rows[name];
  rows[%"Var_$(typed.lower())"] = rows[%"Var_$lower"];
  rows[%"$(typed)_$lower"] = %(alloc);
  rows[%"$(boxed)_$(typed.lower())"] = %(alloc);
}
