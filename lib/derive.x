/*  derive.x -- generate record mappings from declared fields

    Copyright (c) 2026 Gary William Flake.
*/

#pragma once
#include "meta.x"
#include "json.x"
#include "args.x"

meta List _derive_methods(
  Type type, List kinds, List options, Macro map, Macro json, Macro equal,
  Macro repr, Macro args, Macro row, Macro hash, Macro compare, Macro box,
  Macro export_value) {
  Array values = [];
  foreach (Code kind in kinds) {
    Var value = Code.value(kind);
    if (!(value in %<map json equal repr args row hash compare var export>))
      x2c_diagnostic_fail(%"derive: unknown kind $(value.repr())");
    values.push(value);
  }
  kinds = values.list_free();
  int keyed = <hash> in kinds || <var> in kinds;
  Array methods = [];
  if (<map> in kinds || <json> in kinds || <args> in kinds || <row> in kinds)
    methods.push(map(type, options));
  if (<json> in kinds) methods.push(json(type));
  if (<equal> in kinds || <var> in kinds) methods.push(equal(type, keyed));
  if (<repr> in kinds) methods.push(repr(type));
  if (<args> in kinds) methods.push(args(type, options));
  if (<row> in kinds) methods.push(row(type));
  if (keyed) methods.push(hash(type));
  if (<compare> in kinds) methods.push(compare(type, keyed));
  if (<export> in kinds) methods.push(export_value(type));
  if (<var> in kinds) {
    String name = type.car().str();
    methods.push(box(type, x2c_ident(name.lower()), name));
  }
  return methods.list_free();
}

meta List _derive_construct(Type type, List map) {
  List name = x2c_ident(%"$(type.car())_from_map");
  return $!( $name($map) );
}

meta List _derive_args_spec(Type type) {
  List name = x2c_ident(%"$(type.car())_args_spec");
  return $!( $name() );
}

meta Symbol _derive_field_kind(Type t) {
  if (t ~= %("String")) return <string>;
  if (t ~= %("Symbol")) return <symbol>;
  if (t ~= %("Array") || t ~= %("List") || t ~= %("Map")) return <value>;
  Type r = Type.resolve(t);
  if (r.car() == <*>) return <pointer>;
  if (r.car() == <struct>) return <struct>;
  if (Type.is_value(t)) return <scalar>;
  return <pointer>;
}

meta List _derive_fields(Type type, Symbol kind) {
  Array result = [];
  foreach (List field in Type.fields(type)) {
    Symbol category = _derive_field_kind(field.cadr());
    if (category == <pointer>)
      x2c_diagnostic_fail(
        %"derive: field '$(field.car())' of $(type.car()) has pointer type "
          + Type.spelling(field.cadr()));
    if ((kind == <args> && (category == <value> || category == <struct>)) ||
        (kind == <row> && category == <struct>))
      x2c_diagnostic_fail(
        %"derive: field '$(field.car())' of $(type.car()) "
          + %"is not supported by <$(kind)>");
    result.push($( @field, category ));
  }
  return result.list_free();
}

meta List _derive_puts(Type type, List v, List out) {
  Array puts = [];
  foreach (List field in _derive_fields(type, <map>)) {
    String key = field.car();
    List f = x2c_ident(key);
    if (field.caddr() == <struct>)
      puts.push($!{ $out[$key] = $v.$f.to_map(); });
    else puts.push($!{ $out[$key] = $v.$f; });
  }
  return puts.list_free();
}

meta List _derive_read(Type type, Symbol kind, List value) {
  switch (kind) {
    case <struct>: {
      List nested = x2c_ident(%"$(type.car())_from_map");
      return $!( $nested($value.map()) );
    }
    case <string>: return $!( $value.string() );
    case <symbol>: return $!( $value.convert(<symbol>).symbol() );
    case <value>:
      if (type ~= %("Array")) return $!( $value.array() );
      if (type ~= %("Map")) return $!( $value.map() );
      return $!( $value.list() );
    default: return value;
  }
}

meta Map _derive_defaults(Type type, List options) {
  Map defaults = {};
  foreach (List option in options) {
    if (option ~= %(map-entry (expr ? (literal ? "defaults" ?))
                    (expr ? (map *entries)))) {
      foreach (List row in entries)
        if (row ~= %(map-entry (expr ? (literal ? ?(String key) ?)) ?value)) {
          if (Type.fields(type).assoc(key) is void)
            x2c_diagnostic_fail(%"derive: unknown default field '$key'");
          defaults[key] = value;
        }
    }
    else x2c_diagnostic_fail("derive: expected defaults: { field: value }");
  }
  return defaults;
}

meta List _derive_gets(Type type, List v, List m, List options) {
  Map defaults = _derive_defaults(type, options);
  Array gets = [];
  foreach (List field in _derive_fields(type, <map>)) {
    String key = field.car();
    List name = x2c_ident(key);
    List read = _derive_read(field.cadr(), field.caddr(), $!( $m[$key] ));
    if (key in defaults) {
      List fallback = defaults[key];
      gets.push(
        $!{
        if (!($key in $m) || $m[$key].is_null()) $v.$name = $fallback;
        else $v.$name = $read;
      });
    }
    else {
      gets.push(
        $!{
        if (!($key in $m))
          raise %(bad-arg (operation "from_map")
                          (field $($(key))) (reason "missing"));
      });
      gets.push($!{ $v.$name = $read; });
    }
  }
  return gets.list_free();
}

/* A descriptor with no hash uses the Var encoding as its hash key. */
static int _identity_key(Var value) {
  if (value is <array> || value is <map>) return 1;
  VarDescriptor *descriptor = x2c_var_custom_descriptor(value);
  return descriptor && !descriptor.methods.hash;
}

/** Compares two derived-key `Var` values using handle identity for mutable
    handles and map key equality otherwise.
*/
int x2c_derive_key_equal(Var a, Var b) {
  if (_identity_key(a)) return a.same(b);
  return x2c_typed_map_equal_keys(a, b);
}

/** Orders two derived-key `Var` values consistently with
    `x2c_derive_key_equal`.
*/
int x2c_derive_key_compare(Var a, Var b) {
  if (x2c_derive_key_equal(a, b)) return 0;
  return _identity_key(a) || _identity_key(b)
    ? Var.fallback_compare(a, b) : Var.compare(a, b);
}

meta int _derive_mutable(Type type) =>
  type.is_named("Array") || type.is_named("Map");

meta List _derive_equal(Type type, List a, List b, int keyed) {
  List equal = $!( 1 );
  foreach (List field in _derive_fields(type, <map>)) {
    List f = x2c_ident(field.car());
    List e;
    Type member_type = field.cadr();
    if (keyed && _derive_mutable(member_type))
      e = $!( (void *) $a.$f == (void *) $b.$f );
    else if (keyed && member_type.is_named("Var"))
      e = $!( x2c_derive_key_equal($a.$f, $b.$f) );
    else if (keyed && _container_kind(member_type) == <float>)
      e = $!( $a.$f == $b.$f || Var.same($a.$f, $b.$f) );
    else switch ((Symbol) field.caddr()) {
      case <struct>: case <string>: e = $!( $a.$f.equal($b.$f) ); break;
      case <value>: e = $!( ((Var) $a.$f).equal((Var) $b.$f) ); break;
      default: e = $!( $a.$f == $b.$f );
    }
    equal = $!( $equal && $e );
  }
  return equal;
}

meta List _derive_repr(Type type, List a) {
  Array parts = [];
  foreach (List field in _derive_fields(type, <map>)) {
    List f = x2c_ident(field.car());
    String label = %"$(field.car()): ";
    List text = field.caddr() == <struct>
      ? $!( $a.$f.repr() ) : $!( ((Var) $a.$f).repr() );
    parts.push($!( $label + $text ));
  }
  List items = parts.list_free();
  String open = %"$(type.car()){ ";
  return $!( $open + ", ".join(%[@items]) + " }" );
}

meta List _derive_list(List expressions) {
  List result = $!List{ 0 };
  for (int i = expressions.len() - 1; i >= 0; i--)
    result = $!( cons($(expressions[i]), $result) );
  return result;
}

meta List _derive_spec(Type type, List options) {
  Map defaults = _derive_defaults(type, options);
  Array rows = [];
  foreach (List field in _derive_fields(type, <args>)) {
    String option = "--" + field.car().str();
    String placeholder = field.car().str().upper();
    if (field.car() in defaults)
      rows.push(
        $!( %($($(option)) (value $($(placeholder))) (default missing)) ));
    else rows.push($!( %($($(option)) (value $($(placeholder))) required) ));
  }
  return _derive_list(rows.list_free());
}

meta List _derive_parse_args(Type type, List map, List options) {
  Map defaults = _derive_defaults(type, options);
  Array statements = [];
  foreach (List field in _derive_fields(type, <args>)) {
    String key = field.car();
    List convert = NULL;
    switch ((Symbol) field.caddr()) {
      case <scalar>:
        convert = $!{ $map[$key] = Json.parse($map[$key].str()); };
        break;
      case <symbol>:
        convert = $!{ $map[$key] = Symbol.parse($map[$key].str()); };
        break;
    }
    if (key in defaults) {
      if (convert) statements.push(
        $!{
        if ($map[$key] is <symbol>) $map.del($key);
        else $convert
      });
      else statements.push(
        $!{
        if ($map[$key] is <symbol>) $map.del($key);
      });
    }
    else if (convert) statements.push(convert);
  }
  return statements.list_free();
}

meta List _derive_columns(Type type) {
  Array columns = [];
  foreach (List field in _derive_fields(type, <row>))
    columns.push($!String{ $(field.car()) });
  return _derive_list(columns.list_free());
}

meta List _derive_row(Type type, List value) {
  Array entries = [];
  foreach (List field in _derive_fields(type, <row>)) {
    List name = x2c_ident(field.car());
    entries.push($!( $value.$name ));
  }
  return _derive_list(entries.list_free());
}

meta List _derive_from_row(Type type, List value, List row) {
  Array statements = [];
  foreach (List field in _derive_fields(type, <row>)) {
    List name = x2c_ident(field.car());
    List read = _derive_read(field.cadr(), field.caddr(), $!( $row.car() ));
    statements.push($!{ $value.$name = $read; });
    statements.push($!{ $row = $row.cdr(); });
  }
  return statements.list_free();
}

static macro Unit $derive.map(Type $type, Entry @options) {
  using $value, $out, $map;
  Map $type.to_map($type $value) {
    Map $out = {};
    @_derive_puts($type, $value, $out)
    return $out;
  }
  $type $type.from_map(Map $map) {
    $type $value = { 0 };
    @_derive_gets($type, $value, $map, $options)
    return $value;
  }
}

meta List _derive_json_fields(Type type, List value, List out, int depth) {
  Array fields = [];
  foreach (List field in _derive_fields(type, <json>)) fields.push(field);
  fields.sort_by(%!(List field) => field.car());
  Array writes = [$!{ _x2c_json_begin_record($out, $depth); }];
  int index = 0, nested_depth = depth + 1;
  foreach (List field in fields) {
    String key = field.car();
    String prefix = (index++ ? "," : "") + "\"" + key + "\":";
    writes.push($!{ $out.write($prefix); });
    List name = x2c_ident(key), member = $!( $value.$name );
    if (field.caddr() == <struct>) {
      Type nested = field.cadr();
      if (Type.resolve_member(nested, "write_json", 1)) {
        foreach (List statement in _derive_json_fields(
          nested, member, out, nested_depth)) writes.push(statement);
        continue;
      }
      member = $!( $member.to_map() );
    }
    writes.push($!{ _x2c_json_write_at($out, $member, 0, $nested_depth); });
  }
  writes.push($!{ $out.write_char('}'); });
  return writes.list_free();
}

static macro Unit $derive.json(Type $type) {
  using $value, $text, $map, $out;
  Buffer $type.write_json($type $value, Buffer $out) {
    @_derive_json_fields($type, $value, $out, 0)
    return $out;
  }
  String $type.json($type $value) {
    auto { return $value.write_json(Buffer.new()).str(); }
  }
  $type $type.from_json(String $text) {
    Map $map = Json.parse($text).map();
    return $_derive_construct($type, $map);
  }
}

static macro Unit $derive.equal(Type $type, Literal $keyed) {
  using $a, $b;
  int $type.equal($type $a, $type $b) =>
    $_derive_equal($type, $a, $b, $keyed);
}

static macro Unit $derive.repr(Type $type) {
  using $value;
  String $type.repr($type $value) => $_derive_repr($type, $value);
}

static macro Unit $derive.args(Type $type, Entry @options) {
  using $args, $map;
  List $type.args_spec(void) => $_derive_spec($type, $options);
  $type $type.from_args(List $args) {
    Map $map = Args.parse($args, $_derive_args_spec($type));
    @_derive_parse_args($type, $map, $options)
    return $_derive_construct($type, $map);
  }
}

static macro Unit $derive.row(Type $type) {
  using $value, $row;
  List $type.columns(void) => $_derive_columns($type);
  List $type.row($type $value) => $_derive_row($type, $value);
  $type $type.from_row(List $row) {
    $type $value = { 0 };
    @_derive_from_row($type, $value, $row)
    return $value;
  }
}

meta List _derive_hash_fields(Type type, List value, List hash) {
  Array statements = [];
  foreach (List field in _derive_fields(type, <hash>)) {
    List name = x2c_ident(field.car()), member = $!( $value.$name );
    List part;
    Type member_type = field.cadr();
    if (_derive_mutable(member_type))
      part = $!( x2c_hash_word((uintptr_t) $member) );
    else if (field.caddr() == <struct>) part = $!( $member.hash() );
    else if (member_type.is_named("Var"))
      part = $!( $member.hash() );
    else if (field.caddr() == <scalar>)
      part = $!( $member == 0 ? 0u : ((Var) $member).hash() );
    else part = $!( ((Var) $member).hash() );
    statements.push($!{ $hash = x2c_hash_word($hash ^ $part); });
  }
  return statements.list_free();
}

meta List _derive_compare_fields(
  Type type, List a, List b, List order, int keyed) {
  Array statements = [];
  foreach (List field in _derive_fields(type, <compare>)) {
    List name = x2c_ident(field.car());
    List left = $!( $a.$name ), right = $!( $b.$name );
    Type member_type = field.cadr();
    List cmp;
    if (keyed && _derive_mutable(member_type))
      cmp = $!( ((uintptr_t) $left > (uintptr_t) $right)
                - ((uintptr_t) $left < (uintptr_t) $right) );
    else if (keyed && member_type.is_named("Var"))
      cmp = $!( x2c_derive_key_compare($left, $right) );
    else if (field.caddr() == <struct>) cmp = $!( $left.compare($right) );
    else if (member_type.numeric())
      cmp = $!( $left == $right ? 0 : Var.compare($left, $right) );
    else cmp = $!( Var.compare($left, $right) );
    statements.push($!{ if (($order = $cmp)) return $order; });
  }
  return statements.list_free();
}

meta List _derive_export_fields(Type type, List value, List source) {
  Array statements = [];
  foreach (List field in _derive_fields(type, <export>)) {
    List name = x2c_ident(field.car()), member = $!( $value.$name );
    Type member_type = field.cadr();
    Symbol kind = field.caddr();
    if (kind == <struct>)
      statements.push($!{ $member = $member.export_context($source); });
    else if (kind == <string> || kind == <value> || member_type.is_named("Var"))
      statements.push($!{ $member = $source.export_nested($member); });
  }
  return statements.list_free();
}

static macro Unit $derive.hash(Type $type) {
  using $value, $hash;
  unsigned $type.hash($type $value) {
    unsigned $hash = 1;
    @_derive_hash_fields($type, $value, $hash)
    return $hash;
  }
}

static macro Unit $derive.compare(Type $type, Literal $keyed) {
  using $a, $b, $order;
  int $type.compare($type $a, $type $b) {
    int $order;
    @_derive_compare_fields($type, $a, $b, $order, $keyed)
    return 0;
  }
}

static macro Unit $derive.export(Type $type) {
  using $value, $source;
  $type $type.export_context($type $value, Context $source) {
    @_derive_export_fields($type, $value, $source)
    return $value;
  }
}

static macro Unit $derive.box(Type $type, Name $unbox, Literal $owner) {
  Var $type.var($type value) =>
    Var.box_record($var.tag($type), &value, sizeof($type));
  $type Var.$unbox(Var value) {
    Symbol source = value.tag();
    if (source != $var.tag($type))
      raise %(no-convert (source $source) (target $($owner)));
    return *(($type *) value.pointer());
  }
  protocol Var($type);
}

/** Generates the requested record methods. Kinds are Symbol literals:
    `<map>`, `<json>`, `<equal>`, `<repr>`, `<args>`, `<row>`, `<hash>`,
    `<compare>`, `<var>`, and `<export>`. JSON, arguments, and rows also
    generate the Map methods. The `defaults:` option supplies expressions
    for missing fields. Var boxing generates equality and hashing.
    Derive nested structs first. Arguments require scalar fields. Rows cannot
    contain nested structs. Pointer fields are rejected.
*/
macro Unit $derive(Type $type, Literal @kinds, Entry @options) {
  @_derive_methods($type, $kinds, $options,
    $derive.map, $derive.json, $derive.equal, $derive.repr,
    $derive.args, $derive.row, $derive.hash, $derive.compare,
    $derive.box, $derive.export)
}
