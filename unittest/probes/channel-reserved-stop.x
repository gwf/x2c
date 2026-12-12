/* Optional: stop a reserved receiver before the sender commits.
   Run with builds/0/x2c run unittest/probes/channel-reserved-stop.x. */
#include "channel.x"
#include "system-macros.x"
#include <sched.h>

class Parcel struct { Thread receiver; int exports; } *;

static void Parcel.init(Parcel p, Thread receiver) {
  p.receiver = receiver;
  p.exports = 0;
}

static Parcel Parcel.export_context(Parcel p, Context source) {
  if (!p || !source.owns(p)) return p;
  if (!p.exports) p.receiver.stop();
  p.exports++;
  source.move_allocation(p);
  return p;
}

static Var _receive(Var input) {
  List args = input;
  Channel ch = args[0];
  try {
    if (args[1].int()) {
      ChannelCase arm = Channel.recv_case(ch);
      Channel.select(&arm, 1, -1);
    }
    else ch.receive();
    return 1;
  }
  catch %(bad-state (operation "Thread.stop") (cancelled 1)): return -1;
}

static int _cancel_reserved(int selecting) {
  Channel ch = Channel.new();
  Thread receiver = Thread.start(_receive, $(ch, selecting));
  Parcel p = Parcel.new(receiver);
  Scope owner = Scope.owner(p);
  long long deadline = x2c_wait_deadline(2000);
  int sent;
  do {
    sent = ch.try_send_owned(p);
    if (sent || p.exports) break;
    sched_yield();
  } while (x2c_wait_now() < deadline);
  if (!sent && !p.exports) receiver.stop();
  int result = receiver.join().int();
  receiver.free();
  ch.free();
  if (sent) return 0;
  int restored = p.exports == 2 && Scope.owner(p) == owner;
  xfree(p);
  return restored && result == -1;
}

int main(void) => !(_cancel_reserved(0) && _cancel_reserved(1));
