/*  net.x -- TCP sockets backed by File streams and cooperative byte I/O

    Copyright (c) 2026 Gary William Flake.

    Each socket owns separate input and output streams because stdio update
    streams require positioning between reading and writing. Listener.stop
    and Thread.stop are observed within one 50 ms poll interval. Close the
    listener only after its accepting thread has finished.
*/

#pragma once
#include "x2c.x"
#include "time.x"
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

/** An owned TCP listener. `stop` may be called from another thread;
    `accept` and `close` each have one owner. */
class Listener struct { int fd; String host; int port, stopped; } *;

/** An owned TCP connection. Use ordinary File operations on `input` and
    `output`, and flush output at message boundaries. The socket's Scope or
    `close` releases both streams. */
class Socket struct { int fd; File input, output; String peer; } *;

protocol Cleanup(Listener);
protocol Cleanup(Socket);

/** Releases the listener when a managed local leaves its block. */
void Listener.cleanup(Listener listener) { listener.close(); }

/** Releases both streams when a managed local leaves its block. */
void Socket.cleanup(Socket socket) { socket.close(); }

static pthread_once_t sigpipe_once = (pthread_once_t) PTHREAD_ONCE_INIT;

// listeners

/** Binds a TCP listener. Port zero selects an available port; a null host
    binds passive addresses. IPv6 listeners request dual-stack operation.
    The first bind or connect ignores SIGPIPE process-wide.
    Raises: `<bad-arg>` for an invalid port, `<not-found>` on resolution
    failure, or `<io-fail>` with operation and errno on a host failure. */
Listener Listener.bind(String host, int port) {
  _port(port, "Listener.bind");
  _ignore_sigpipe();
  struct addrinfo *addresses = _resolve(host, port, AI_PASSIVE);
  defer freeaddrinfo(addresses);
  int fd = -1, error = EADDRNOTAVAIL;
  for (struct addrinfo *at = addresses; at; at = at->ai_next) {
    fd = _bind(at);
    if (fd >= 0) break;
    error = errno;
  }
  if (fd < 0) x2c_io_fail("Listener.bind", error);
  defer if (fd >= 0) close(fd);
  int bound_port = _bound_port(fd);
  Listener listener = Scope.malloc_finalized(
    sizeof(struct Listener), _drop_listener);
  *listener = (struct Listener) {
    .fd = fd, .host = host, .port = bound_port, .stopped = 0
  };
  fd = -1;
  return listener;
}

/** Accepts a connection, or returns NULL after stop or close. Thread.stop
    transfers its cooperative cancellation cause, like a Channel wait.
    Raises: `<bad-arg>` for NULL, or `<io-fail>` on a native accept or poll
    failure. */
Socket Listener.accept(Listener listener) {
  if (!listener) raise %(bad-arg (operation "Listener.accept"));
  int fd = _x2c_net_accept_fd(listener);
  return fd < 0 ? NULL : Socket.adopt(fd);
}

/* Internal descriptor handoff for the HTTP acceptor. Returns an owned fd,
   or -1 after Listener.stop, with the same failure behavior as accept. */
int _x2c_net_accept_fd(Listener listener) {
  struct pollfd wait = { .fd = listener.fd, .events = POLLIN };
  while (!_stopped(listener)) {
    int ready;
#ifndef __EMSCRIPTEN__
    if (x2c_task_current()) ready = x2c_task_poll_fd(wait.fd, wait.events, 50);
    else
#endif
      ready = poll(&wait, 1, 50);
    if (ready < 0 && errno == ECANCELED) x2c_thread_cancel();
    if (ready < 0 && errno == EINTR) continue;
    if (ready < 0) x2c_io_fail("Listener.accept", errno);
    if (!ready || _stopped(listener)) continue;
    int fd = accept(listener.fd, NULL, NULL);
    if (fd < 0 &&
        (errno == EINTR || errno == EAGAIN || errno == ECONNABORTED)) continue;
    if (fd < 0) x2c_io_fail("Listener.accept", errno);
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags < 0 || fcntl(fd, F_SETFL, flags & ~O_NONBLOCK)) {
      int error = errno;
      close(fd);
      x2c_io_fail("Listener.accept", error);
    }
    return fd;
  }
  return -1;
}

/** Returns the actual bound port, including when bind requested port zero.
    Raises: `<bad-arg>` for NULL. */
int Listener.port(Listener listener) {
  if (!listener) raise %(bad-arg (operation "Listener.port"));
  return listener.port;
}

/** Writes the listener's fields, reading its stop state atomically. */
Buffer Listener.write_repr(Listener listener, Buffer out) {
  if (!listener) return listener.write_str(out);
  out.printf("Listener { fd: %d, host: ", listener.fd);
  listener.host.write_repr(out);
  int stopped = __atomic_load_n(&listener.stopped, __ATOMIC_ACQUIRE);
  return out.printf(", port: %d, stopped: %d }", listener.port, stopped);
}

/** Requests that the listener stop accepting connections. You can call this
    from any thread. A blocked accept returns within one poll interval. The
    listener retains its descriptor until close.
    Raises: `<bad-arg>` for NULL. */
void Listener.stop(Listener listener) {
  if (!listener) raise %(bad-arg (operation "Listener.stop"));
  __atomic_store_n(&listener.stopped, 1, __ATOMIC_RELEASE);
}

/** Releases the listener. Call after its accepting thread has finished.
    Repeated calls are harmless. */
void Listener.close(Listener listener) {
  if (listener) _drop_listener(listener);
}

// connections

/** Connects to host, trying resolved addresses in order. A positive timeout
    bounds each connection attempt in milliseconds; zero waits indefinitely.
    The returned connection uses blocking File operations. The first bind or
    connect ignores SIGPIPE process-wide.
    Raises: `<bad-arg>` for a null host, invalid port, or negative timeout,
    `<not-found>` on resolution failure, or `<io-fail>` with errno. */
Socket Socket.connect(String host, int port, int timeout_ms) {
  _port(port, "Socket.connect");
  if (!host || timeout_ms < 0)
    raise %(bad-arg (operation "Socket.connect"));
  _ignore_sigpipe();
  struct addrinfo *addresses = _resolve(host, port, 0);
  defer freeaddrinfo(addresses);
  int error = ECONNREFUSED;
  for (struct addrinfo *at = addresses; at; at = at->ai_next) {
    int fd = _connect(at, timeout_ms);
    if (fd >= 0) return Socket.adopt(fd);
    error = errno;
    if (error == ECANCELED) x2c_thread_cancel();
  }
  x2c_io_fail("Socket.connect", error);
}

/** Takes ownership of fd, including on failure, and creates separate File
    streams. The descriptor must name a connected TCP socket. This operation
    enables TCP_NODELAY. Raises: `<io-fail>` on a host failure. */
Socket Socket.adopt(int fd) {
  File input = NULL, output = NULL;
  int copy = -1;
  defer {
    if (input) input.close();
    else if (fd >= 0) close(fd);
    if (output) output.close();
    else if (copy >= 0) close(copy);
  }
  int enabled = 1;
  if (setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &enabled, sizeof(enabled)))
    x2c_io_fail("Socket.adopt", errno);
  String peer = _peer(fd);
  copy = dup(fd);
  if (copy < 0) x2c_io_fail("Socket.adopt", errno);
  input = File.fdopen(fd, "r");
  output = File.fdopen(copy, "w");
  Socket socket = Socket.new();
  *socket = (struct Socket) {
    .fd = fd, .input = input, .output = output, .peer = peer
  };
  fd = copy = -1;
  input = output = NULL;
  return socket;
}

/** Reads up to `capacity` bytes, parking a native Task while it waits for
    data. For a nonzero capacity, a zero result means EOF. A positive result
    can be less than `capacity`. The buffering owner uses byte operations for
    the whole connection, including any duplicate descriptor.
    Socket.set_timeout applies to this call.
    Raises: bad-arg for NULL and io-fail for a host error or timeout. */
size_t Socket.read_some(Socket socket, void *bytes, size_t capacity) =>
  _transfer(socket, bytes, capacity, POLLIN);

/** Writes up to size bytes, parking a native Task on backpressure. The
    caller advances by the returned count after a partial write. Bytes reach
    the socket directly. Socket.set_timeout applies to this call.
    Raises: bad-arg for NULL and io-fail for a host error or timeout. */
size_t Socket.write_some(Socket socket, const void *bytes, size_t size) =>
  _transfer(socket, (void *)bytes, size, POLLOUT);

static size_t _transfer(
  Socket socket, void *bytes, size_t size, short events) {
  int writing = events == POLLOUT;
  String operation = writing ? "Socket.write_some" : "Socket.read_some";
  if (!socket || (!bytes && size)) raise %(bad-arg (operation $operation));
  if (!size) return 0;
  void *task = x2c_task_current();
  int flags = task ? MSG_DONTWAIT : 0;
  long long deadline = 0;
  for (;;) {
    if (x2c_task_stopping(task) || x2c_thread_stopping()) x2c_thread_cancel();
    ssize_t count = writing ? _send(socket.fd, bytes, size, flags) :
                              recv(socket.fd, bytes, size, flags);
    if (count >= 0) return count;
    int error = errno;
    if (error == EINTR) continue;
    if (!task || (error != EAGAIN && error != EWOULDBLOCK))
      x2c_io_fail(operation, error);
    if (!deadline) deadline = _io_deadline(socket, writing, operation);
    long long left = deadline < 0 ? -1 :
      deadline - Time.monotonic().total_milliseconds();
    if (deadline >= 0 && left <= 0) x2c_io_fail(operation, EAGAIN);
    int ready = x2c_task_poll_fd(
      socket.fd, events, left > INT_MAX ? INT_MAX : (int) left);
    if (ready < 0 && errno == ECANCELED) x2c_thread_cancel();
    if (ready < 0) x2c_io_fail(operation, errno);
    if (!ready && left <= INT_MAX) x2c_io_fail(operation, EAGAIN);
  }
}

/* Darwin may block a large per-call MSG_DONTWAIT send. Temporarily set the
   descriptor flag for this syscall and restore it before any task can park. */
static ssize_t _send(int fd, const void *bytes, size_t size, int flags) {
  flags |= MSG_NOSIGNAL;
#ifdef __APPLE__
  if (flags & MSG_DONTWAIT) {
    int previous = fcntl(fd, F_GETFL, 0);
    if (previous < 0) return -1;
    if (!(previous & O_NONBLOCK)) {
      _set_status(fd, previous | O_NONBLOCK);
      ssize_t count = send(fd, bytes, size, flags);
      int error = errno;
      _set_status(fd, previous);
      errno = error;
      return count;
    }
  }
#endif
  return send(fd, bytes, size, flags);
}

#ifdef __APPLE__
static void _set_status(int fd, int flags) {
  int result;
  do result = fcntl(fd, F_SETFL, flags);
  while (result < 0 && errno == EINTR);
  if (result < 0) x2c_io_fail("Socket.write_some", errno);
}
#endif

static long long _io_deadline(Socket socket, int writing, String operation) {
  struct timeval span;
  socklen_t size = sizeof(span);
  int option = writing ? SO_SNDTIMEO : SO_RCVTIMEO;
  if (getsockopt(socket.fd, SOL_SOCKET, option, &span, &size))
    x2c_io_fail(operation, errno);
  if (!span.tv_sec && !span.tv_usec) return -1;
  return Time.monotonic().total_milliseconds() +
    span.tv_sec * 1000LL + (span.tv_usec + 999) / 1000;
}

/** Sets receive and send timeouts in milliseconds. Zero disables timeouts.
    A timed-out File or cooperative byte operation raises `<io-fail>` with
    EAGAIN or EWOULDBLOCK.
    Raises: `<bad-arg>` for NULL or negative milliseconds, or `<io-fail>`. */
void Socket.set_timeout(Socket s, int ms) {
  if (!s || ms < 0) raise %(bad-arg (operation "Socket.set_timeout"));
  struct timeval timeout = { .tv_sec = ms / 1000,
                            .tv_usec = (ms % 1000) * 1000 };
  if (setsockopt(s.fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) ||
      setsockopt(s.fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout)))
    x2c_io_fail("Socket.set_timeout", errno);
}

/** Flushes output and sends EOF to the peer while retaining input.
    Raises: `<bad-arg>` for NULL, or `<io-fail>` if flushing or shutdown
    fails. */
void Socket.shutdown_write(Socket s) {
  if (!s) raise %(bad-arg (operation "Socket.shutdown_write"));
  if (s.output.flush()) x2c_io_fail("Socket.shutdown_write", errno);
  if (shutdown(s.fd, SHUT_WR)) x2c_io_fail("Socket.shutdown_write", errno);
}

/** Returns numeric host:port text, with IPv6 in brackets.
    Raises: `<bad-arg>` for NULL. */
String Socket.peer(Socket socket) {
  if (!socket) raise %(bad-arg (operation "Socket.peer"));
  return socket.peer;
}

/** Closes both streams. Repeated calls are harmless. Like File.close, this
    operation discards the close result. To report write errors, flush
    explicitly before closing.
*/
void Socket.close(Socket socket) {
  if (socket) _drop_socket(socket);
}

$region.effect(Listener.bind, %(summary 1 ((0 result))));
$region.effect(Listener.accept, %(alloc));
$region.effect(Socket.connect, %(alloc));
$region.effect(Socket.adopt, %(alloc));
$region.effect(Listener.write_repr, %(summary 0 ((1 return))));
$region.effect(Socket.peer, %(summary 0 (((element 0) return))));
$region.effect(Listener.close, %(summary 0 ()));
$region.effect(Listener.cleanup, %(summary 0 ()));
$region.effect(Socket.close, %(summary 0 ()));
$region.effect(Socket.cleanup, %(summary 0 ()));

// listener setup and stopping

static int _bind(struct addrinfo *address) {
  int fd = socket(address->ai_family, SOCK_STREAM, 0);
  if (fd < 0) return -1;
  int enabled = 1, disabled = 0;
  if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &enabled, sizeof(enabled)))
    return _failed(fd);
  if (address->ai_family == AF_INET6 &&
      setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &disabled, sizeof(disabled)))
    return _failed(fd);
  /* Readiness can disappear before accept; never block past the stop poll. */
  int flags = fcntl(fd, F_GETFL, 0);
  if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK)) return _failed(fd);
  if (bind(fd, address->ai_addr, address->ai_addrlen) || listen(fd, SOMAXCONN))
    return _failed(fd);
  return fd;
}

static int _bound_port(int fd) {
  struct sockaddr_storage address;
  socklen_t length = sizeof(address);
  if (getsockname(fd, (struct sockaddr *) &address, &length))
    x2c_io_fail("Listener.bind", errno);
  if (address.ss_family == AF_INET)
    return ntohs(((struct sockaddr_in *) &address)->sin_port);
  return ntohs(((struct sockaddr_in6 *) &address)->sin6_port);
}

static int _stopped(Listener listener) {
  if (x2c_thread_stopping()) x2c_thread_cancel();
  return __atomic_load_n(&listener.stopped, __ATOMIC_ACQUIRE);
}

static void _drop_listener(void *ptr) {
  Listener listener = ptr;
  listener.stop();
  if (listener.fd >= 0) close(listener.fd);
  listener.fd = -1;
}

// connection setup

static int _connect(struct addrinfo *address, int timeout_ms) {
  int fd = socket(address->ai_family, SOCK_STREAM, 0);
  if (fd < 0) return -1;
  int flags = fcntl(fd, F_GETFL, 0);
  if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK)) return _failed(fd);
  if (connect(fd, address->ai_addr, address->ai_addrlen)) {
    if (errno != EINPROGRESS) return _failed(fd);
    struct pollfd wait = { .fd = fd, .events = POLLOUT };
    int ready;
    do {
#ifndef __EMSCRIPTEN__
      if (x2c_task_current())
        ready = x2c_task_poll_fd(fd, POLLOUT, timeout_ms ? timeout_ms : -1);
      else
#endif
        ready = poll(&wait, 1, timeout_ms ? timeout_ms : -1);
    }
    while (ready < 0 && errno == EINTR);
    if (!ready) { errno = ETIMEDOUT; return _failed(fd); }
    if (ready < 0) return _failed(fd);
    int error = 0;
    socklen_t size = sizeof(error);
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size))
      return _failed(fd);
    if (error) { errno = error; return _failed(fd); }
  }
  if (fcntl(fd, F_SETFL, flags)) return _failed(fd);
  return fd;
}

static String _peer(int fd) {
  struct sockaddr_storage address;
  socklen_t size = sizeof(address);
  if (getpeername(fd, (struct sockaddr *) &address, &size))
    x2c_io_fail("Socket.peer", errno);
  char host[NI_MAXHOST], port[NI_MAXSERV];
  int status = getnameinfo(
    (struct sockaddr *) &address, size, host, sizeof(host),
    port, sizeof(port), NI_NUMERICHOST | NI_NUMERICSERV);
  if (status)
    x2c_io_fail("Socket.peer", status == EAI_SYSTEM ? errno : EINVAL);
  return address.ss_family == AF_INET6
    ? %"[$host]:$port" : %"$host:$port";
}

static Socket Socket.new(void) =>
  Scope.malloc_finalized(sizeof(struct Socket), _drop_socket);

static void _drop_socket(void *ptr) {
  Socket socket = ptr;
  if (socket.input) socket.input.close();
  if (socket.output) socket.output.close();
  socket.input = socket.output = NULL;
  socket.fd = -1;
}

// native failures and process setup

static void _port(int port, String operation) {
  if (port < 0 || port > 65535)
    raise %(bad-arg (operation $operation) (port $port));
}

static struct addrinfo *_resolve(String host, int port, int flags) {
  struct addrinfo hints;
  memset(&hints, 0, sizeof(hints));
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_flags = AI_ADDRCONFIG | flags;
  struct addrinfo *addresses = NULL;
  char service[16];
  snprintf(service, sizeof(service), "%d", port);
  int status = getaddrinfo(host, service, &hints, &addresses);
  if (status == EAI_SYSTEM) x2c_io_fail("getaddrinfo", errno);
  if (status) raise %(not-found (operation "getaddrinfo") (host $host));
  return addresses;
}

static int _failed(int fd) {
  int error = errno;
  close(fd);
  errno = error;
  return -1;
}

static void _ignore_sigpipe(void) {
  int error = pthread_once(&sigpipe_once, _set_sigpipe);
  if (error) x2c_io_fail("SIGPIPE", error);
}

static void _set_sigpipe(void) { signal(SIGPIPE, SIG_IGN); }
