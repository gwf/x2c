---
slug: sqlite
section: packages
run: |
  (cd packages/sqlite &&
    make builds/observations && ./builds/observations)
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
  db.execute("CREATE TABLE observation(url TEXT, status INTEGER, us INTEGER)");
  Prepared insert = auto db.prepare("INSERT INTO observation VALUES (?, ?, ?)");
  insert.bind("/reference", 503, 40000).execute();

  Prepared report = auto db.prepare("SELECT url FROM observation WHERE us > ?");
  report.bind(30000);
  foreach (List row in report) puts(row[0].string());
~  return 0;
~}
```

Bind the latency threshold as an integer. Each matching row contains a
copy of the selected values. At block exit, `auto` finalizes the prepared
statements before closing the database.

The complete program lists the slow and failed requests in descending order of latency.

```text
/source: HTTP 200, 3100000 us
/reference: HTTP 503, 40000 us
```

To wrap another C library, use `x2c bind --package NAME --header FILE` to
generate its raw bindings. SQLite itself is a source package. See the
package guide for its checkout build.
