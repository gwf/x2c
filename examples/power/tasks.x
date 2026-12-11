#include "task.x"

int main(void) {
  Channel reports = auto Channel.new(), stop = auto Channel.new();
  Map report = {count: 12};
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
  return 0;
}
