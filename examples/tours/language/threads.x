#include "system-macros.x"
#include "task.x"

static Var make_report(Var n) => {count: n};

/* One worker writes counts; main reads only after Thread.run joins both.
   The parent owns the Map and Channel throughout. Strings are canonical.
   Channel capacity bounds queued messages, not the canonical-value pool. */
int main(void) {
  Channel lines = auto Channel.new(<string>, 2);
  Map counts = {};
  Thread.run([
    %!() => {
      defer lines.close();
      foreach (String line in %("tea and cake" "more cake")) lines.send(line);
    },
    %!() => {
      foreach (String line in lines)
        foreach (String word in line.words()) counts[word] += 1;
    }
  ]);
  puts($dedent(%"
    Cake: $(counts["cake"])
    Tea: $(counts["tea"])"));
  Var total = counts["cake"] + counts["tea"];
  Thread worker = auto Thread.start_exported(make_report, total);
  Map report = worker.join();
  Channel reports = auto Channel.new(), stop = auto Channel.new();
  Task.run([
    %!(void) => { reports.send_owned(report); },
    %!(void) => {
      ChannelCase inputs[] = {Channel.recv_case(reports), Channel.recv_case(stop)};
      if (Channel.select(inputs, 2, -1) == 0) {
        Map received = inputs[0].value;
        puts(%"Delivered count: $(received[<count>])");
      }
    }
  ], NULL);
  return 0;
}
