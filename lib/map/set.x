/*  set.x -- native key-only sets over grouped table storage

    Copyright (c) 2026 Gary William Flake.
*/

macro Unit $set.family.record(Name $name, Type $key, Type $unused) {
  struct $name { $key key; };
}

macro Unit $set.family.cached_record(Name $name, Type $key, Type $unused) {
  struct $name { $key key; unsigned cached_hash; };
}

macro Unit $set.family.ops(
  Type $family, Type $key, Type $unused, Literal $owner
) {
  /** Returns an empty set in the active Scope. */
  $family $family.new(void) {
    $family set = NULL;
    return set.new_table(2);
  }

  /** Returns a fresh set with a power-of-two capacity of at least two. */
  $family $family.new_capacity(unsigned capacity) {
    if (capacity < 2 || (capacity & (capacity - 1)))
      raise %(bad-arg (operation $($owner)) (capacity $capacity));
    $family set = NULL;
    return set.new_table(capacity);
  }

  /** Returns the member count. A null handle has zero members. */
  unsigned $family.len($family set) => set ? set.used : 0;

  /** Reports whether the set has members. */
  int $family.truth($family set) => set.has_entries();

  /** Reports whether the set holds a key equal to `key`. */
  int $family.contains($family set, $key key) =>
    (void *) set != NULL && set.find_index(&key) >= 0;

  /** Adds a new key and reports whether the membership changed. */
  int $family.insert($family set, $key key) {
    if ((void *) set == NULL)
      raise %(bad-arg (operation $($owner)) (action insert));
    int inserted;
    set.get_or_insert(&key, &key, &inserted);
    return inserted;
  }

  /** Removes a key and reports whether the set contained it. */
  int $family.del($family set, $key key) {
    $key removed;
    return set.try_del_entry(&key, &removed);
  }

  /** Removes every member and retains the current capacity. */
  void $family.clear($family set) {
    if ((void *) set != NULL) set.clear_entries();
  }

  /** Reads one key in bucket order and advances the cursor. */
  int $family.try_next($family set, unsigned &?cursor, $key &?out) =>
    set.try_next_entry(cursor, out, out);

  /** Makes a shallow copy of the keys in independent table storage. */
  $family $family.copy($family set) => set.copy_entries();

  /** Reports whether every member of the receiver belongs to `other`. */
  int $family.is_subset($family set, $family other) {
    if (set.len() > other.len()) return 0;
    foreach ($key key in set) if (!other.contains(key)) return 0;
    return 1;
  }

  /** Reports whether two sets have the same members. */
  int $family.equal($family set, $family other) =>
    set.len() == other.len() && set.is_subset(other);

  /** Adds every member of `other` to the receiver and returns it. */
  $family $family.unite($family set, $family other) {
    if ((void *) set == (void *) other) return set;
    foreach ($key key in other) set.insert(key);
    return set;
  }

  static $family $family.select_members(
    $family set, $family other, int intersect) {
    $family result = NULL, complete = NULL;
    result = result.new_table(2);
    defer if ((void *) complete == NULL) result.free_table();
    foreach ($key key in set)
      if (other.contains(key) == intersect) result.insert(key);
    return complete = result;
  }

  /** Returns a new set of keys present in both inputs. */
  $family $family.intersect($family set, $family other) =>
    set.select_members(other, 1);

  /** Returns a new set of receiver keys absent from `other`. */
  $family $family.difference($family set, $family other) =>
    set.select_members(other, 0);

  /** Releases the set's owned table and storage. */
  void $family.cleanup($family set) { set.free_table(); }
  protocol Cleanup($family);

  $region.effect($family.new, %(alloc));
  $region.effect($family.new_capacity, %(alloc));
  $region.effect($family.copy, %(alloc));
  $region.effect($family.intersect, %(alloc));
  $region.effect($family.difference, %(alloc));
  $region.effect($family.len, %(summary 0 ()));
  $region.effect($family.insert, %(summary 0 ((1 (param 0)))));
  $region.effect($family.unite,
    %(summary 0 ((0 return) ((element 1) (param 0)))));
  $region.effect($family.cleanup, %(free));
}

macro Unit $set.family.protocols(Type $family) {
  protocol Contains($family);
  protocol Container($family);
}

macro Unit $set.family.publish(
  Type $family, Type $key, Type $unused, Type $entry, Name $unbox,
  Literal $tag, Literal $exports, Literal $pool_only
) {
  Var $family.var($family);
  $family Var.$unbox(Var);

  Var $family.var($family set) => Var_new($tag, set);
  $family $_set_payload_name($family)(Var value) =>
    value.tag() == $tag ? ($family) value.pointer() : NULL;
  $family Var.$unbox(Var value) {
    Symbol source = value.tag();
    if (source != $tag)
      raise %(no-convert (source $source) (target $($_set_owner($family))));
    return ($family) value.pointer();
  }

  static int _next_key(Iter iter, Var *out) {
    $family set = iter.obj.$unbox();
    $key key;
    unsigned cursor = iter.state;
    if (!set.try_next(cursor, key)) return 0;
    iter.state = cursor;
    *out = key;
    return 1;
  }

  Iter $family.iter($family set, Iter dest) {
    if ((void *) set == NULL) return Iter_init(dest, void, NULL, 0);
    return Iter_init(dest, set, _next_key, 0);
  }

  static Buffer $family.write_keys($family set, Buffer out, int repr) {
    RenderPath path;
    if (!path.enter(set)) return out.printf("<set: 0x%012lX>", (long) set);
    defer path.leave();
    out.write("{ ");
    int count = 0;
    foreach ($key key in set) {
      if (count++) out.write(", ");
      Var item = key;
      if (repr) item.write_repr(out);
      else item.write_str(out);
    }
    return out.write(" }");
  }

  Buffer $family.write_str($family set, Buffer out) =>
    set.write_keys(out, 0);
  Buffer $family.write_repr($family set, Buffer out) =>
    set.write_keys(out, 1);
  String $family.str($family set) =>
    set.write_str(Buffer_new()).str_free();
  String $family.repr($family set) =>
    set.write_repr(Buffer_new()).str_free();

  static $family _prepare_keys($family set, Context source) {
    if (!$exports || ($pool_only && !source.pool())) return NULL;
    Scope owner = Scope_owner(set);
    $family staged, result = NULL;
    auto (&owner) staged = set.new_table(set.capacity);
    defer if ((void *) result == NULL) staged.free_table();
    foreach ($key key in set) staged.insert(source.export_nested(key));
    return result = staged;
  }

  $map.export_table($family, _prepare_keys);
  protocol Iter($family);
  protocol Var($family) tag $tag;

  $region.effect($family.var, %(wrap));
  $region.effect($_set_payload_name($family), %(wrap));
  $region.effect(Var.$unbox, %(wrap));
  $region.effect($family.iter, %(summary 0 ((0 (param 1)) (1 return))));
  $region.effect($family.write_str, %(summary 0 ((1 return))));
  $region.effect($family.write_repr, %(summary 0 ((1 return))));
}
