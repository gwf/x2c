/*  runtime.x -- runtime lifetime contracts */

// runtime effects

/* Core C stdlib operations that have no x2c header to carry `$region.effect`.
   Runtime library contracts live beside their declarations in `lib/` and
   reach callers through unit interfaces. */
static Map runtime = %{
  "puts": (summary 0 ()),
  "assert": (summary 0 ())
};

/** Reports whether `value` is a valid `$region.effect` contract datum. */
int Compiler.valid_region_effect(Var value) {
  if (value in %((alloc) (alloc slot) (alloc pool) (alloc final)
                 (alloc moved) (free)
                 (free scope) (free pool) (close local) (open scope)
                 (open pool) (open slot) (close scope) (close pool)
                 (close slot) (move) (exit)))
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
