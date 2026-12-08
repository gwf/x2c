---
slug: channels
aliases: [threads]
section: power
home: true
order: 7
tab: channels
title: Concurrently yours.
---

```x2c
#include "task.x"

~int main(void) {
  Channel reports = auto Channel.new(<map>);
  Task.run([
    %!(void) => {
      Map report = {station: "north", count: 12};
      reports.send_owned(report);
    },
    %!(void) => {
      Map report = reports.receive();
      printf("%s: %d readings\n", report[<station>], report[<count>]);
    }
  ], NULL);
~  return 0;
~}
```

These two tasks run on the calling thread. The producer hands its Map to the
consumer with `send_owned`. With no buffer, the send and receive complete
together. `Task.run` returns when both tasks finish.
