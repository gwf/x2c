#include "net.x"
#include "task.x"

static const char request[] = "GET /health\n";

int main(void) {
  Listener listener = auto Listener.bind("127.0.0.1",0);
  Socket client = auto Socket.connect("127.0.0.1",listener.port(),1000);
  Socket server = auto listener.accept();
  int small = 4096;
  if (setsockopt(server.fd,SOL_SOCKET,SO_SNDBUF,&small,sizeof(small))) return 1;
  int total = 2 << 20, sent = 0, consumed = 0;
  int reads_during_send = 0, partial = 0, valid = 1, eof = 0, parked_read = 0;
  server.set_timeout(1500);
  client.set_timeout(1500);
  Task.run([
    %!(void) using &sent,&partial,&valid,&parked_read => {
      char head[20], chunk[32768];
      parked_read = 1;
      int n = 0;
      while (n < sizeof(request)-1) {
        int size = server.read_some(head+n,sizeof(request)-1-n);
        if (!size) break;
        n += size;
      }
      if (n != sizeof(request)-1 || memcmp(head,request,n)) valid = 0;
      memset(chunk,'H',sizeof(chunk));
      while (sent < total) {
        int want = total-sent < sizeof(chunk) ? total-sent : sizeof(chunk);
        int size = server.write_some(chunk,want);
        if (size < want) partial++;
        sent += size;
      }
      server.shutdown_write();
      return void;
    },
    %!(void) using &sent,&consumed,&reads_during_send,&valid,&eof,&parked_read => {
      if (!parked_read) valid = 0;
      int written = 0;
      while (written < sizeof(request)-1)
        written += client.write_some(request+written,sizeof(request)-1-written);
      char data[8192];
      for (;;) {
        size_t n = client.read_some(data,sizeof(data));
        if (!n) { eof = 1; break; }
        if (sent < total) reads_during_send++;
        for (size_t i=0; i<n; i++) if (data[i] != 'H') valid = 0;
        consumed += n;
      }
      return void;
    }
  ]);
  printf("sent=%d received=%d short-writes=%d reads-while-writer-pending=%d eof=%d valid=%d descriptors=%d,%d\n",
          sent,consumed,partial,reads_during_send,eof,valid,server.input.fileno(),server.output.fileno());
  return !(consumed==total && valid && partial && reads_during_send && eof);
}
