---
slug: channels
section: power
home: false
tab: thread channels
title: Share work between threads.
---

```x2c
#include <assert.h>

int main(void) {
  // A bounded channel carries values between worker threads.
  Channel lines = auto Channel.new(<string>, 4);
  Map counts = {};

  // Thread.run starts every worker and joins them all before returning.
  Thread.run([
    %!(void) => {
      foreach (String line in %("tea and cake" "cake and more cake"))
        lines.send(line);
      lines.close();
    },
    %!(void) => {
      foreach (String line in lines)
        foreach (String word in line.words()) counts[word] += 1;
    }
  ]);

  assert(counts["cake"] == 3 && counts["and"] == 2);
  printf("cake: %s, tea: %s\n", counts["cake"], counts["tea"]);
  return 0;
}
```

`Thread.run` joins two workers. A bounded channel carries text to the
consumer, which counts words after the producer closes the channel.
