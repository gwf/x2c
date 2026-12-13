---
slug: libuv
section: packages
run: |
  (cd packages/libuv &&
    make builds/process-report && ./builds/process-report)
tab: libuv
title: Spawn to be wild.
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/libuv/examples/process-report.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/libuv/README.md
---

<!-- ignore: source excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
~#include "system-macros.x"
import "libuv" with UvLoop, UvProcess;

UvLoop loop = auto UvLoop.new();

UvProcess normalized =
  auto loop.spawn(%("/usr/bin/tr" "[:lower:]" "[:upper:]"));

normalized.write($dedent(%"
  alpha
  beta
  gamma
")).close_stdin();

UvProcess counted = auto loop.spawn(%("/usr/bin/wc" "-l"));
// ... write the same three lines and close its input ...
loop.run(UV_RUN_DEFAULT);

printf("normalized:\n");
foreach (String line, normalized.stdout().lines())
  printf("  %s\n", line);

printf("line count: %s", counted.stdout());
```

Start two child processes and send each the same three lines. `tr`
converts them to uppercase while `wc` counts them. Close each input
stream so the commands can finish, then run the event loop to collect
their output and exit statuses.

Both children start before the loop runs. Their captured output remains
available afterward, and both exit successfully. The complete example
also prints their process IDs before collecting the results.

Output after the process IDs:

```text
normalized:
  ALPHA
  BETA
  GAMMA
line count:        3
exits: normalized=0 counted=0
```
