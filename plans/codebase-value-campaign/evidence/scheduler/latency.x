#include "net.x"
#include "task.x"

extern int sampling_probe_dispatches(void);
extern int sampling_probe_ready(void);

static int trial(int phase, int peer_first) {
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Channel tokens = auto Channel.new();
  int rounds = 0, before = 0, when_ready = 0, after = 0, got = -1;
  Func acceptor = %!(void) using &rounds, &when_ready, &after, &got => {
    Socket peer = auto listener.accept();
    when_ready = sampling_probe_ready();
    after = sampling_probe_dispatches();
    got = rounds;
    return void;
  };
  Func client = %!(void) using &before => {
    for (int i = 0; i < phase; i++) tokens.send(1);
    Socket peer = auto Socket.connect("127.0.0.1",listener.port(),1000);
    before = sampling_probe_dispatches();
    for (int i = 0; i < 200; i++) tokens.send(1);
    tokens.close();
    return void;
  };
  Func recipient = %!(void) using &rounds => {
    while (tokens.receive() is not void) rounds++;
    return void;
  };
  if (peer_first) Task.run([acceptor, recipient, client]);
  else Task.run([acceptor, client, recipient]);
  printf("%d\t%d\t%d\t%d\t%d\n",phase,peer_first,when_ready-before,after-before,got-phase);
  return rounds != phase+200 || got < 0 || when_ready < before || after < when_ready;
}

int main(void) {
  int failed = 0;
  for (int i = 0; i < 64; i++) {
    failed += trial(i,0);
    failed += trial(i,1);
  }
  return failed != 0;
}
