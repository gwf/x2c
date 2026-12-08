/*  names.x -- private C spellings and anonymous aggregate identities */

/** Returns the next private C name for a block-scope declaration. */
String Compiler.fresh_local(Compiler c) =>
  "_%d".printf(_next_name(c, ":local"));

/** Returns the next private C name for a file-scope declaration. */
String Compiler.fresh_global(Compiler c) =>
  "__%d".printf(_next_name(c, ":global"));

/** Allocates a name in the current declaration scope. */
String Compiler.fresh_scoped(Compiler c) =>
  c.sym.at_file_scope() ? c.fresh_global() : c.fresh_local();

/** Identifies a private numeric spelling by its one or two leading
    underscores. Returns zero for any other spelling.
*/
int Compiler.generated_scope(String spelling) {
  if (!spelling || spelling[0] != '_') return 0;
  int prefix = spelling[1] == '_' ? 2 : 1;
  const char *digit = spelling + prefix;
  if (!*digit) return 0;
  for (; *digit; digit++) if (*digit < '0' || *digit > '9') return 0;
  return prefix;
}

/** Returns the file-scope spelling of a support declaration shared across
    translations. The producer supplies its complete stable identity.
    The high bit keeps this range separate from sequential file names.
*/
String Compiler.stable_global(Compiler c, String key) {
  (void)c;
  uint64_t hash = fnv_bytes(FNV_OFFSET_BASIS, key, key.len());
  return "__%llu".printf((unsigned long long)(hash | (UINT64_C(1) << 63)));
}

/** Returns a fresh internal marker for macro syntax. */
String Compiler.fresh_name(Compiler c, String stem) =>
  %"_x2c_gensym_$(stem)_$(_next_name(c, stem))";

/** Returns a fresh semantic identity for an anonymous aggregate.
    Identities are scoped to the compiler's current file and numbered per
    file, so every process mints the same sequence for one file and two
    files never share an identity. No emission path prints one.
*/
List Compiler.gensym(Compiler c) {
  String owner = c.filename
    ? Compiler.portable_path(c.canonical_path(c.filename)) : "";
  String key = %"gensym:$owner";
  int count = _next_name(c, key) + 1;
  return %((gensym $owner $count));
}

static int _next_name(Compiler c, String key) {
  int number = c.names.counters.getdefault(key, 0);
  c.names.counters[key] = number + 1;
  c.names.issued++;
  return number;
}
