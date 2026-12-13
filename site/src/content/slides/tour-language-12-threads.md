---
slug: language-threads
section: language
tab: Threads and channels
order: 12
home: false
---
Send lines between two workers through a bounded channel. Read the counts after both workers finish. Then collect a report with `join` and transfer it to a reader with `send_owned`.

[View source](https://github.com/gwf/x2c/blob/main/examples/tours/language/threads.x).
