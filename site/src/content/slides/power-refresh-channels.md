---
slug: channels
aliases: [threads]
section: power
home: true
order: 7
tab: channels
title: Concurrently yours.
completeExample: tours/language/threads
---

```x2c
~#include "task.x"

~int main(void) {
  Channel reports = auto Channel.new(), stop = auto Channel.new();
~  Map report = {count: 12};
  Task.run([
    %!(void) => { reports.send_owned(report); },
    %!(void) => {
      ChannelCase inputs[] = {
        Channel.recv_case(reports), Channel.recv_case(stop)
      };
      if (Channel.select(inputs, 2, -1) == 0) {
        Map received = inputs[0].value;
        puts(%"Delivered count: $(received[<count>])");
      }
    }
  ], NULL);
~  return 0;
~}
```

A channel can connect cooperative tasks or native threads. In the
[task example](/examples/language/#tours-language-threads), `Task.run`
runs both jobs on one thread. The producer transfers its Map, and the
consumer waits for a report or a stop signal. The
[thread example](/examples/power/#power-channels) sends strings between
two workers and counts words as they arrive.
