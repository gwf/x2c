/*  test-net.x -- blocking TCP ownership, I/O, and cooperative stopping */

#include "net.x"
#include "test-support.x"
#include "test.x"
#include "test-macros.x"
#include <errno.h>
#include <time.h>
#include <unistd.h>

static void net_exchange_and_half_close(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  EXPECT_TRUE(listener.port() > 0);
  Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
  Socket peer = auto listener.accept();
  EXPECT_TRUE(client.peer().startswith("127.0.0.1:"));
  EXPECT_TRUE(peer.peer().startswith("127.0.0.1:"));
  EXPECT_TRUE(client.input.fileno() != client.output.fileno());
  int enabled = 0;
  socklen_t size = sizeof(enabled);
  EXPECT_INT_EQ(getsockopt(peer.fd, IPPROTO_TCP, TCP_NODELAY,
                          &enabled, &size), 0);
  EXPECT_TRUE(enabled != 0);
  client.output.puts("hello\n");
  EXPECT_INT_EQ(client.output.flush(), 0);
  EXPECT_STR_EQ(peer.input.readline(), "hello\n");
  peer.output.puts("world\n");
  EXPECT_INT_EQ(peer.output.flush(), 0);
  EXPECT_STR_EQ(client.input.readline(), "world\n");
  client.shutdown_write();
  EXPECT_NULL(peer.input.readline());
  EXPECT_TRUE(peer.input.eof());
  peer.output.puts("after eof\n");
  EXPECT_INT_EQ(peer.output.flush(), 0);
  EXPECT_STR_EQ(client.input.readline(), "after eof\n");
  peer.close();
  peer.close();
  EXPECT_INT_EQ(peer.fd, -1);
  EXPECT_NULL(peer.input);
  EXPECT_NULL(peer.output);
}

static void net_timeout_reports_errno(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
  Socket peer = auto listener.accept();
  peer.set_timeout(100);
  int caught = 0;
  try peer.input.readline();
  catch %(io-fail *detail): {
    caught++;
    int error = detail.assoc(<errno>);
    EXPECT_TRUE(error == EAGAIN || error == EWOULDBLOCK);
  }
  EXPECT_INT_EQ(caught, 1);
  peer.set_timeout(0);
  peer.input.clearerr();
  client.output.puts("again\n");
  client.output.flush();
  EXPECT_STR_EQ(peer.input.readline(), "again\n");
}

static void net_listener_repr_preserves_fields_and_stop(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Buffer expected = auto Buffer.new();
  expected.printf("Listener { fd: %d, host: \"127.0.0.1\", port: %d, stopped: 0 }",
                  listener.fd, listener.port());
  EXPECT_STR_EQ(listener.repr(), expected.str());
  listener.stop();
  expected.clear();
  expected.printf("Listener { fd: %d, host: \"127.0.0.1\", port: %d, stopped: 1 }",
                  listener.fd, listener.port());
  EXPECT_STR_EQ(listener.repr(), expected.str());
  EXPECT_STR_EQ(Listener.repr(NULL), Listener.str(NULL));
}

typedef struct NetAccept { Listener listener; Channel ready; int *cleaned; } NetAccept;

static Var _accept_worker(const void *input, size_t size) {
  (void) size;
  const NetAccept *request = input;
  Socket peer = auto request->listener.accept();
  return peer == NULL;
}

static Var _stop_worker(const void *input, size_t size) {
  (void) size;
  const NetAccept *request = input;
  request->listener.stop();
  return 1;
}

static void net_listener_stop_unblocks_accept(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  NetAccept request = {listener};
  Thread acceptor = Thread.start_raw(
    _accept_worker, &request, sizeof(request));
  Thread stopper = Thread.start_raw(_stop_worker, &request, sizeof(request));
  EXPECT_INT_EQ(stopper.join().integer(), 1);
  EXPECT_INT_EQ(acceptor.join().integer(), 1);
  stopper.free();
  acceptor.free();
  EXPECT_NULL(listener.accept());
}

static void net_thread_stop_cancels_accept(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  NetAccept request = {listener};
  Thread acceptor = Thread.start_raw(
    _accept_worker, &request, sizeof(request));
  acceptor.stop();
  int caught = 0;
  try acceptor.join();
  catch %(join-fail *): caught++;
  acceptor.free();
  EXPECT_INT_EQ(caught, 1);
}

static void net_invalid_arguments_and_names(void) {
  $test.scoped();
  int caught = 0;
  try Listener.bind("127.0.0.1", -1);
  catch %(bad-arg *): caught++;
  try Listener.bind("127.0.0.1", 65536);
  catch %(bad-arg *): caught++;
  try Socket.connect(NULL, 80, 100);
  catch %(bad-arg *): caught++;
  try Socket.connect("127.0.0.1", 80, -1);
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(caught, 4);
  int missing = 0;
  try Socket.connect("x2c-networking-test.invalid", 80, 100);
  catch %(not-found *): missing++;
  EXPECT_INT_EQ(missing, 1);
}

static void net_null_handle_contract(void) {
  Listener listener = NULL;
  Socket socket = NULL;
  String raised = NULL;
  $record_raise(raised, listener.accept());
  $record_raise(raised, listener.port());
  $record_raise(raised, listener.stop());
  $record_raise(raised, listener.close());
  $record_raise(raised, listener.cleanup());
  $record_raise(raised, socket.set_timeout(10));
  $record_raise(raised, socket.shutdown_write());
  $record_raise(raised, socket.peer());
  $record_raise(raised, socket.close());
  $record_raise(raised, socket.cleanup());
  EXPECT_STR_EQ(
    raised,
    "bad-arg Listener.accept; bad-arg Listener.port; "
    "bad-arg Listener.stop; bad-arg Socket.set_timeout; "
    "bad-arg Socket.shutdown_write; bad-arg Socket.peer; ");
}

static void net_refused_connection_reports_errno(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  int port = listener.port();
  listener.close();
  EXPECT_NULL(listener.accept());
  int caught = 0;
  try Socket.connect("127.0.0.1", port, 100);
  catch %(io-fail *detail): {
    caught++;
    EXPECT_INT_EQ(detail.assoc(<errno>).integer(), ECONNREFUSED);
  }
  EXPECT_INT_EQ(caught, 1);
}

static void net_adopt_failure_releases_descriptor(void) {
  $test.scoped();
  int fd = open("/dev/null", O_RDONLY);
  EXPECT_TRUE(fd >= 0);
  int caught = 0;
  try Socket.adopt(fd);
  catch %(io-fail *): caught++;
  EXPECT_INT_EQ(caught, 1);
  EXPECT_INT_EQ(fcntl(fd, F_GETFD), -1);
  EXPECT_INT_EQ(errno, EBADF);
}

static void net_ipv6_loopback(void) {
  $test.scoped();
  Listener listener = NULL;
  try listener = Listener.bind("::1", 0);
  catch %(io-fail *): {
    TestHarness_skip("net_ipv6_loopback", "IPv6 loopback unavailable");
    return;
  }
  catch %(not-found *): {
    TestHarness_skip("net_ipv6_loopback", "IPv6 resolution unavailable");
    return;
  }
  defer listener.close();
  Socket client = auto Socket.connect("::1", listener.port(), 1000);
  Socket peer = auto listener.accept();
  EXPECT_TRUE(client.peer().startswith("[::1]:"));
  client.output.puts("ipv6\n");
  EXPECT_INT_EQ(client.output.flush(), 0);
  EXPECT_STR_EQ(peer.input.readline(), "ipv6\n");
}

static void net_descriptor_handoff(void) {
  $test.scoped();
  Listener listener = auto Listener.bind(NULL, 0);
  Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
  int fd = _x2c_net_accept_fd(listener);
  EXPECT_TRUE(fd >= 0);
  Socket peer = auto Socket.adopt(fd);
  client.output.puts("handoff\n");
  EXPECT_INT_EQ(client.output.flush(), 0);
  EXPECT_STR_EQ(peer.input.readline(), "handoff\n");
  listener.stop();
  EXPECT_INT_EQ(_x2c_net_accept_fd(listener), -1);
}

/* The listener parks first. Its sibling writes the complete request before
   the accepted blocking stream reads it. The parent owns the listener. */
static void net_task_accept_services_queued_client(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Channel reply = auto Channel.new(1), traffic = auto Channel.new();
  int transfers = 0, before_accept = -1;
  Task.run([
    %!(void) using &before_accept, &transfers => {
      Socket peer = auto listener.accept();
      before_accept = transfers;
      Block request = Block.new(sizeof(char));
      peer.input.readline_into(request);
      reply.send_owned(request);
      return void;
    },
    %!(void) => {
      Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
      client.output.puts("GET /health\n");
      client.output.flush();
      for (int i = 0; i < 200; i++) traffic.send(1);
      traffic.close();
      return void;
    },
    %!(void) using &transfers => {
      while (traffic.receive() is not void) transfers++;
      return void;
    }
  ]);
  EXPECT_INT_EQ(transfers, 200);
  EXPECT_TRUE(before_accept >= 0 && before_accept < transfers);
  Block request = reply.receive();
  EXPECT_INT_EQ(request.length, sizeof("GET /health\n") - 1);
  EXPECT_TRUE(!memcmp(request.bytes, "GET /health\n", request.length));
  EXPECT_PTR_EQ(Scope.owner(request), *Scope.top());
}

static Var _task_accept_worker(const void *input, size_t size) {
  (void)size;
  const NetAccept *request = input;
  Listener listener = request->listener;
  Channel ready = request->ready;
  int *cleaned = request->cleaned;
  Task.run([
    %!(void) => {
      defer (*cleaned)++;
      return listener.accept() == NULL;
    },
    %!(void) => { ready.send(<ready>); return void; }
  ]);
  return void;
}

static void net_task_owner_stop_cancels_accept(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Channel ready = auto Channel.new(2);
  int cleaned = 0;
  NetAccept request = {listener, ready, &cleaned};
  Thread owner = Thread.start_raw(_task_accept_worker, &request, sizeof(request));
  EXPECT_TRUE(ready.receive() == <ready>);
  owner.stop();
  int caught = 0;
  try owner.join();
  catch %(join-fail *): caught++;
  owner.free();
  EXPECT_INT_EQ(caught, 1);
  EXPECT_INT_EQ(cleaned, 1);
  EXPECT_TRUE(fcntl(listener.fd, F_GETFD) >= 0);
}

static void net_cooperative_socket_read_and_half_close(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
  Socket peer = auto listener.accept();
  int received = 0, eof = 0;
  int flags = fcntl(client.fd, F_GETFL, 0);
  Task.run([
    %!(void) using &received, &eof => {
      char buffer[3];
      for (;;) {
        size_t count = peer.read_some(buffer, sizeof(buffer));
        if (!count) break;
        for (int i = 0; i < count; i++)
          if (buffer[i] != "hello"[received++]) raise %(invariant);
      }
      eof = 1;
      return void;
    },
    %!(void) => {
      int offset = 0;
      while (offset < 5) offset += client.write_some(&"hello"[offset], 5 - offset);
      client.shutdown_write();
      return void;
    }
  ]);
  EXPECT_INT_EQ(received, 5);
  EXPECT_INT_EQ(eof, 1);
  EXPECT_INT_EQ(fcntl(client.fd, F_GETFL, 0), flags);
  EXPECT_TRUE(client.input.fileno() != client.output.fileno());
}

static void net_cooperative_socket_timeout(void) {
  $test.scoped();
  Listener listener = auto Listener.bind("127.0.0.1", 0);
  Socket client = auto Socket.connect("127.0.0.1", listener.port(), 1000);
  Socket peer = auto listener.accept();
  peer.set_timeout(15);
  int error = 0;
  Task.run([%!(void) using &error => {
    char byte;
    try peer.read_some(&byte, 1);
    catch %(io-fail *detail): error = detail.assoc(<errno>).integer();
    return void;
  }]);
  EXPECT_TRUE(error == EAGAIN || error == EWOULDBLOCK);
  EXPECT_INT_EQ(peer.read_some(NULL, 0), 0);
  EXPECT_INT_EQ(client.write_some(NULL, 0), 0);
}

void net_suite(void) {
  $test.run(net_cooperative_socket_read_and_half_close);
  $test.run(net_cooperative_socket_timeout);
  $test.run(net_task_accept_services_queued_client);
  $test.run(net_task_owner_stop_cancels_accept);
  $test.run(net_listener_repr_preserves_fields_and_stop);
  $test.run(net_exchange_and_half_close);
  $test.run(net_timeout_reports_errno);
  $test.run(net_listener_stop_unblocks_accept);
  $test.run(net_thread_stop_cancels_accept);
  $test.run(net_invalid_arguments_and_names);
  $test.run(net_refused_connection_reports_errno);
  $test.run(net_adopt_failure_releases_descriptor);
  $test.run(net_ipv6_loopback);
  $test.run(net_descriptor_handoff);
  $test.run(net_null_handle_contract);
}
