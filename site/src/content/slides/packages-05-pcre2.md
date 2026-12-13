---
slug: pcre2
section: packages
run: |
  (cd packages/pcre2 &&
    make builds/parse-log && ./builds/parse-log)
tab: PCRE2
title: Matchmaker, matchmaker.
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/pcre2/examples/parse-log.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/pcre2/README.md
---

<!-- ignore: source excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
import "pcre2" with Regexp, RegexpMatch;

Regexp entry = auto Regexp.compile(
  "^(?<time>\\d\\d:\\d\\d:\\d\\d) "
  "(?<program>\\w+)\\[\\d+\\]: (?<text>.*)$",
  0
);
Regexp fields = auto Regexp.compile("\\s*\\|\\s*", 0);

Map counts = {};
foreach (String line, %(
  "09:14:02 sshd[441]: accepted key | user=ada | port=22"
  "09:14:07 cron[88]: ran backup | status=ok"
  "09:15:31 sshd[512]: refused password | user=root | port=22"
  "-- rotated --"
)) {
  RegexpMatch found = entry.match(line);
  if (!found) continue;

  Var seen = 0;
  counts.try_get(found[<program>], seen);
  counts[found[<program>]] = seen + 1;
  printf("%s %s\n", found[<time>], found[<program>]);
  foreach (String field, fields.split(found[<text>]))
    printf("    %s\n", field);
}
```

Named captures pick out the time, program, and message from each log
entry. Access captures by name, then split the message on vertical bars,
consuming the surrounding whitespace. Lines that do not match, such as
the log's rotation marker, are skipped.

The complete example also counts entries by program in a Map. Two entries came from `sshd` and one from `cron`.

```text
09:14:02 sshd
    accepted key
    user=ada
    port=22
09:14:07 cron
    ran backup
    status=ok
09:15:31 sshd
    refused password
    user=root
    port=22
lines from sshd: 2
lines from cron: 1
```
