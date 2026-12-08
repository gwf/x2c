---
slug: sqlite
section: packages
tab: SQLite
title: A SELECT few.
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/sqlite/examples/observations.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/sqlite/README.md
---

<!-- ignore: this example imports the source-only SQLite package and needs its prepared native library. -->
```x2c,ignore
import "sqlite" with Database, Prepared;

~int main(void) {
  Database db = auto Database.open(":memory:");
  Prepared query = auto db.prepare("SELECT upper(?)");
  query.bind("north");
  foreach (List row in query)
    puts(row[0].string());
~  return 0;
~}
```

SQLite returns `NORTH`. At block exit, `auto` finalizes the prepared
statement before closing the database. The [full example](https://github.com/gwf/x2c/blob/main/packages/sqlite/examples/observations.x)
uses the same scoped handles to insert and query endpoint observations.

To wrap another C library, use `x2c bind --package NAME --header FILE` to
generate its raw bindings. SQLite itself is a source package. See the
package guide for its checkout build.
