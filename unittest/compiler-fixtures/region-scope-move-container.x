#include "typed-array.x"

// Scope.move relinks only the record; the buffers stay in the region.
Array moved_array(Scope *keep) {
  auto {
    Array values = [1, 2, 3];
    Scope.move(values, keep);
    return values;
  }
  return NULL;
}

Map moved_map(Scope *keep) {
  auto {
    Map names = {"a": 1};
    Scope.move(names, keep);
    return names;
  }
  return NULL;
}

Buffer moved_buffer(Scope *keep) {
  auto {
    Buffer text = Buffer.new(0);
    Scope.move(text, keep);
    return text;
  }
  return NULL;
}

// A record with no buffers of its own moves whole.
typedef struct Entry { int id; } *Entry;

Entry moved_record(Scope *keep) {
  auto {
    Entry entry = xcalloc(1, sizeof(struct Entry));
    Scope.move(entry, keep);
    return entry;
  }
  return NULL;
}

// A packed array keeps its Block storage even with a family-specific tag.
$array.of(Counts, unsigned, box: 1);

ArrayInt moved_packed(Scope *keep) {
  auto {
    ArrayInt ints = ArrayInt.new();
    Scope.move(ints, keep);
    return ints;
  }
  return NULL;
}

Counts moved_boxed(Scope *keep) {
  auto {
    Counts counts = Counts.new();
    Scope.move(counts, keep);
    return counts;
  }
  return NULL;
}

Counts kept_boxed(Scope *keep) {
  auto {
    Counts counts = Counts.new();
    counts.block().move_to(keep);
    return counts;
  }
  return NULL;
}

// A Func moves its snapshots. A shared cell stays at its declaration.
Func moved_reference(Scope *keep) {
  auto {
    int n = 1;
    Func bump = %!(void) using &n => ++n;
    Scope.move(bump, keep);
    return bump;
  }
  return NULL;
}

Func moved_snapshot(Scope *keep) {
  auto {
    int n = 1;
    Func read = %!(void) => n;
    Scope.move(read, keep);
    return read;
  }
  return NULL;
}

Func outer_reference(Scope *keep) {
  int n = 1;
  auto {
    Func bump = %!(void) using &n => ++n;
    Scope.move(bump, keep);
    return bump;
  }
  return NULL;
}
