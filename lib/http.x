/*  http.x -- blocking HTTP/1.1 routing and worker-pool service

    Copyright (c) 2026 Gary William Flake.
*/
#pragma once
#include "net.x"
#include "json.x"
#include "path.x"
#include "url.x"
#include "channel.x"
#include <ctype.h>
#include <errno.h>
#include <strings.h>
#include <unistd.h>

/** One request, allocated in the current request Context. */
class HttpRequest {
  Symbol method;
  String path, body;
  Map query, headers, params;
  int keep_alive;
} *;

/** A buffered response sent only after the handler returns. */
class HttpResponse {
  int code;
  Map headers;
  Buffer body;
} *;

static typedef struct HttpRoute {
  Symbol method;
  List segments;
  Func handler;
} *HttpRoute;

/** Routes are tried in registration order within each method. A HEAD
    request without a matching HEAD route uses the first matching GET route.
*/
class Router { Array routes; } *;

/** An HTTP acceptor with a bounded queue and Thread or Task workers. */
class HttpServer {
  Router router;
  Listener listener;
  Channel channel;
  Array threads;
  Thread acceptor;
  Logger logger;
  int workers, idle_ms, body_limit, owns_logger, running;
} *;

/* A connection owns its read-ahead across request Contexts. */
static typedef struct HttpInput {
  File file;
  Socket socket;
  unsigned char *bytes;
  size_t offset, length;
  int eof;
} HttpInput;

/** The receiverless owner of Http.fail. */
typedef Symbol Http;

/** Raises an expected HTTP error before any response bytes are sent.
    Raises: `<http-fail>` with `status` and `reason` details.
*/
void Http.fail(int status, String reason) {
  raise %(http-fail (status $status) (reason $reason));
}

/** Reads one bounded request; clean EOF returns NULL.
    Raises: `<http-fail>` with a 4xx `status` for a malformed, oversized, or
    unsupported request, including an invalid percent escape in the URL, or
    `<io-fail>` when reading `input` fails.
*/
HttpRequest HttpRequest.read(File input, int body_limit) {
  HttpInput source = { .file = input };
  return _request(&source, body_limit);
}

static HttpRequest _request(HttpInput *input, int body_limit) {
  String first = _line(input, 8192, 400);
  if (!first) {
    if (input.eof) return NULL;
    Http.fail(400, "empty request line");
  }
  List parts = first.split(" ");
  if (parts.len() != 3) Http.fail(400, "malformed request line");
  String method = parts[0], target = parts[1], version = parts[2];
  if (version != "HTTP/1.1" && version != "HTTP/1.0")
    Http.fail(400, "unsupported HTTP version");
  if (!target || target[0] != '/') Http.fail(400, "invalid request target");
  HttpRequest req = Scope.calloc(1, sizeof(struct HttpRequest));
  if (!_method(method)) Http.fail(405, "unsupported method");
  req.method = Symbol.new(method);
  req.headers = {}; req.params = {};
  _decode_target(req, target);
  int used = 0;
  for (;;) {
    String line = _line(input, 65536 - used, 431);
    if (!line) {
      if (input.eof) Http.fail(400, "incomplete headers");
      break;
    }
    used += line.len() + 2;
    int colon = line.find(":");
    if (colon <= 0) Http.fail(400, "malformed header");
    String name = String.new_len(line, colon).lower();
    if (!_header_name(name)) Http.fail(400, "invalid header name");
    String value = String.new(line + colon + 1).strip();
    if (req.headers.contains(name)) {
      if (name == "content-length") Http.fail(400, "duplicate content length");
      value = String.format("%s, %s", req.headers[name].str(), value);
    }
    req.headers[name] = value;
  }
  if (version == "HTTP/1.1" &&
      (!req.headers.contains("host") || !req.headers["host"].str()))
    Http.fail(400, "Host is required");
  if (req.headers.contains("transfer-encoding"))
    Http.fail(411, "transfer encoding is unsupported");
  long length = 0;
  if (req.headers.contains("content-length")) {
    String text = req.headers["content-length"];
    if (!text) Http.fail(400, "invalid content length");
    for (int i = 0; i < text.len(); i++) {
      if (text[i] < '0' || text[i] > '9')
        Http.fail(400, "invalid content length");
      length = length * 10 + text[i] - '0';
      if (length > body_limit) Http.fail(413, "body too large");
    }
  }
  if (length) {
    try req.body = _body(input, length);
    catch %(bad-arg *): Http.fail(400, "body is not text");
  }
  if (req.body.len() != length) Http.fail(400, "incomplete body");
  String connection = req.headers.contains("connection") ?
    req.headers["connection"].str() : NULL;
  req.keep_alive = _keep_alive(connection, version == "HTTP/1.1");
  return req;
}

/** Parses the request body as JSON. */
Var HttpRequest.json(HttpRequest req) => Json.parse(req.body);

/** Creates an empty 200 response. */
HttpResponse HttpResponse.new(void) {
  HttpResponse res = Scope.calloc(1, sizeof(struct HttpResponse));
  res.code = 200; res.headers = {}; res.body = Buffer.new();
  return res;
}

/** Sets the response status and returns the response. */
HttpResponse HttpResponse.status(HttpResponse res, int code) {
  res.code = code; return res;
}

/** Sets a response header.
    Raises: `<bad-arg>` for a name that is not an HTTP token or a value that
    contains CR or LF.
*/
HttpResponse HttpResponse.header(HttpResponse res, String name, String value) {
  if (!_header_name(name) || value.find("\r") >= 0 || value.find("\n") >= 0)
    raise %(bad-arg (operation "HttpResponse.header"));
  res.headers[name.lower()] = value;
  return res;
}

/** Replaces the body with UTF-8 text. */
HttpResponse HttpResponse.text(HttpResponse res, String text) {
  res.body.clear().write(text);
  res.headers["content-type"] = "text/plain; charset=utf-8";
  return res;
}

/** Replaces the body with JSON. */
HttpResponse HttpResponse.json(HttpResponse res, Var value) {
  res.body.clear();
  int written = 0;
  defer if (!written) res.body.clear();
  _x2c_json_write(res.body, value, 0);
  written = 1;
  res.headers["content-type"] = "application/json";
  return res;
}

/** Replaces the body with arbitrary bytes, including embedded NUL. */
HttpResponse HttpResponse.bytes(HttpResponse res, Block bytes) {
  res.body.clear();
  res.body.content.append(bytes.bytes, bytes.length * bytes.width);
  return res;
}

/** Writes a complete response and flushes once. */
void HttpResponse.write(HttpResponse res, File output, int keep_alive) =>
  _write(res, output, NULL, keep_alive, 0);

static void _write(
  HttpResponse res, File output, Socket socket, int keep_alive,
  int omit_body) {
  Buffer head = auto Buffer.new();
  head.printf("HTTP/1.1 %d %s\r\n", res.code, _reason(res.code));
  res.headers["content-length"] = String.printf("%ld", (long) res.body.len());
  res.headers["connection"] = keep_alive ? "keep-alive" : "close";
  foreach (Var (name, value) in res.headers)
    head.printf("%s: %s\r\n", name, value);
  head.write("\r\n");
  if (socket) {
    _send_buffer(socket, head);
    if (!omit_body && res.code != 204 && res.code != 304)
      _send_buffer(socket, res.body);
    return;
  }
  output.write_buffer(head);
  if (!omit_body && res.code != 204 && res.code != 304)
    output.write_buffer(res.body);
  if (output.flush()) File.path_error("HttpResponse.write", NULL, errno);
}

static void _send_buffer(Socket socket, Buffer buffer) {
  const char *bytes = buffer.content.bytes;
  size_t left = buffer.len();
  while (left) {
    size_t count = socket.write_some(bytes, left);
    bytes += count;
    left -= count;
  }
}

/** Creates a router with no routes. */
Router Router.new(void) {
  Router router = Scope.calloc(1, sizeof(struct Router));
  router.routes = [];
  return router;
}

/** Registers a handler for `method` requests whose path matches `pattern`.
    The pattern is split at `/`. A `:name` segment matches any one path
    segment, and a final `*rest` segment matches the rest of the path; the
    handler reads each capture from `req.params` under its name. The handler
    takes `(HttpRequest req, HttpResponse res)` and fills in `res`. Routes
    match in registration order. Returns `r`.
*/
Router Router.route(Router r, Symbol method, String pattern, Func handler) {
  HttpRoute route = Scope.calloc(1, sizeof(struct HttpRoute));
  route.method = method;
  route.segments = pattern.split("/");
  route.handler = handler;
  r.routes.push(Var.new(<p48>, route));
  return r;
}

/** Registers `fn` for GET requests that match `p`, as `Router.route` does. */
Router Router.get(Router r, String p, Func fn) => r.route(<get>, p, fn);

/** Registers `fn` for POST requests that match `p`, as `Router.route` does. */
Router Router.post(Router r, String p, Func fn) => r.route(<post>, p, fn);

/** Registers `fn` for PUT requests that match `p`, as `Router.route` does. */
Router Router.put(Router r, String p, Func fn) => r.route(<put>, p, fn);

/** Registers `fn` for DELETE requests that match `p`, as `Router.route`
    does.
*/
Router Router.delete(Router r, String p, Func fn) => r.route(<delete>, p, fn);

/** Serves files under `directory` and uses `index.html` for directories. */
Router Router.files(Router router, String prefix, Path directory) {
  String pattern = String.format(
    "%s%s*rest", prefix, prefix.endswith("/") ? "" : "/");
  return router.get(
    pattern, %!(HttpRequest req, HttpResponse res) => {
    String rest = req.params["rest"];
    if (rest.startswith("/")) Http.fail(404, "not found");
    foreach (String segment in rest.split("/"))
      if (segment == "..") Http.fail(404, "not found");
    Path path = directory.join(rest);
    if (path.is_dir()) path = path.join("index.html");
    if (!path.is_file()) Http.fail(404, "not found");
    File file = auto File.open(path, "rb");
    file.read_into(res.body.content);
    res.header("Content-Type", _mime(path.extension()));
  });
}

/** Calls the first matching handler; unmatched paths raise 404 or 405.
    A HEAD request without a matching HEAD route calls the first matching
    GET handler, and the server then omits the response body.
*/
void Router.dispatch(Router router, HttpRequest req, HttpResponse res) {
  int found = 0;
  List segments = req.path.split("/");
  Symbol method = req.method;
  if (method == <head> && !_routed(router, method, segments)) method = <get>;
  foreach (Var entry in router.routes) {
    HttpRoute route = entry.pointer();
    if (!_match(route.segments, segments)) continue;
    found = 1;
    if (route.method != method) continue;
    Map captures = {};
    _capture(route.segments, segments, captures);
    req.params = captures;
    route.handler(req, res);
    return;
  }
  Http.fail(found ? 405 : 404, found ? "method not allowed" : "not found");
}

/** Creates a server for `router` and binds its port immediately.
    Port 0 selects an available port.
    Keyword options use Symbol keys. Splice an existing Map with
    `@options`; omitted options use the server defaults:

    - `host`, the address to bind, defaults to `"::"`;
    - `port` defaults to 8080;
    - `workers`, the number of workers, defaults to 8;
    - `mode` defaults to `<threads>`. Select `<tasks>` to serve all workers
      cooperatively on the acceptor thread;
    - `idle-ms`, each connection's socket timeout in milliseconds, defaults
      to 5000;
    - `body-limit`, the largest accepted request body in bytes, defaults
      to 1048576;
    - `logger`, the `Logger` that records requests and errors, defaults to
      a new `<info>` logger that writes to standard error.

    Raises: `<bad-arg>` for fewer than one worker, an idle timeout below one
    millisecond, a negative body limit, a NULL `logger`, or an invalid port,
    `<not-found>` when the host does not resolve, or `<io-fail>` on a host
    failure while binding, as `Listener.bind` does.
*/
HttpServer HttpServer.new(Router router, Map @options) {
  HttpServer s = Scope.calloc(1, sizeof(struct HttpServer));
  int ready = 0;
  defer if (!ready && s.owns_logger) s.logger.free();
  s.router = router;
  s.workers = options.contains(<workers>) ? options[<workers>].integer() : 8;
  s.idle_ms = options.contains(<idle-ms>)
    ? options[<idle-ms>].integer() : 5000;
  s.body_limit = options.contains(<body-limit>)
    ? options[<body-limit>].integer() : 1048576;
  if (s.workers < 1 || s.idle_ms < 1 || s.body_limit < 0)
    raise %(bad-arg (operation "HttpServer.new"));
  s.logger = options.contains(<logger>) ? options[<logger>].pointer() : NULL;
  if (!options.contains(<logger>)) {
    s.logger = Logger.new(<info>);
    s.owns_logger = 1;
    s.logger.add_stderr_sink();
  }
  if (!s.logger) raise %(bad-arg (operation "HttpServer.new"));
  String host = options.contains(<host>) ? options[<host>].str() : "::";
  int port = options.contains(<port>) ? options[<port>].integer() : 8080;
  s.listener = Listener.bind(host, port);
  defer if (!ready) s.listener.close();
  s.channel = Channel.new(<i32>, s.workers);
  defer if (!ready) s.channel.free();
  Symbol mode = options.contains(<mode>) ? options[<mode>].symbol()
                                         : <threads>;
  if (mode == <threads>) s.threads = [];
  else if (mode != <tasks>) raise %(bad-arg (operation "HttpServer.new"));
  ready = 1;
  return s;
}

/** Reports the bound port.
    Raises: `<bad-arg>` for NULL.
*/
int HttpServer.port(HttpServer s) {
  if (!s) raise %(bad-arg (operation "HttpServer.port"));
  return s.listener.port();
}

/** Runs the acceptor on the calling thread until stopped. Before returning, it
    closes the queue and joins every worker.
    If the host runs out of descriptors or memory, the acceptor logs a warning
    and retries until it can accept again.
    Raises: `<bad-arg>` for NULL.
*/
void HttpServer.serve(HttpServer s) {
  if (!s) raise %(bad-arg (operation "HttpServer.serve"));
  s.running = 1;
  defer { s.listener.close(); s.running = 0; }
  if ((void *) s.threads == NULL) {
    Array jobs = auto Array.new();
    jobs.push(%!(void) => { _accept_loop(s); return void; });
    for (int i = 0; i < s.workers; i++)
      jobs.push(%!(void) => { return _worker(Var.new(<p48>, s)); });
    Task.run(jobs);
    return;
  }
  defer { s.channel.close(); Thread.finish_all(s.threads); }
  for (int i = 0; i < s.workers; i++)
    s.threads.push(Thread.start(_worker, Var.new(<p48>, s)));
  _accept_loop(s);
}

/* Running out of descriptors or memory is temporary, so the acceptor waits and
   retries. It logs one warning until it accepts again. */
static void _accept_loop(HttpServer s) {
  defer s.channel.close();
  int warned = 0;
  for (;;) {
    int fd = -1, exhausted = 0;
    try fd = _x2c_net_accept_fd(s.listener);
    catch %(io-fail (operation ?)
            (errno (!or ?error $((int) EMFILE) $((int) ENFILE)
                        $((int) ENOBUFS) $((int) ENOMEM)))):
      exhausted = error.integer();
    if (exhausted) {
      if (!warned)
        s.logger.warn(<http>, %(accept-retry (errno $exhausted)));
      warned = 1;
      Time.sleep(Duration.milliseconds(100));
      continue;
    }
    if (fd < 0) break;
    warned = 0;
    int sent = 0;
    defer if (!sent) close(fd);
    s.channel.send(fd); sent = 1;
  }
}

/** Starts the acceptor on a background Thread that `stop` joins.
    Raises: `<bad-arg>` for NULL, `<bad-state>` when the server is already
    serving, or the causes of `Thread.start`.
*/
void HttpServer.start(HttpServer s) {
  if (!s) raise %(bad-arg (operation "HttpServer.start"));
  if (s.acceptor || s.running)
    raise %(bad-state (operation "HttpServer.start"));
  s.acceptor = Thread.start(_accept, Var.new(<p48>, s));
}

/** Stops accepting connections and joins the background acceptor if you
    started one.
    Raises: `<bad-arg>` for NULL.
*/
void HttpServer.stop(HttpServer s) {
  if (!s) raise %(bad-arg (operation "HttpServer.stop"));
  s.listener.stop();
  if (s.acceptor) {
    Thread thread = s.acceptor; s.acceptor = NULL;
    defer thread.free();
    thread.join();
  }
}

/** Stops the server and releases its native resources. If you called `serve`
    synchronously, wait for it to return before calling `close`. Repeated calls
    to `close` are harmless.
*/
void HttpServer.close(HttpServer s) {
  if (!s || !s.channel) return;
  s.stop(); s.listener.close(); s.channel.free(); s.channel = NULL;
  if (s.owns_logger) s.logger.free();
}

$region.effect(HttpRequest.read, %(alloc));
$region.effect(HttpResponse.new, %(alloc));
$region.effect(Router.new, %(alloc));
$region.effect(HttpRequest.json, %(summary 3 ()));
$region.effect(HttpResponse.status, %(summary 0 ((0 return))));
$region.effect(HttpResponse.text, %(summary 0 ((0 return))));
$region.effect(HttpResponse.json, %(summary 0 ((0 return))));
$region.effect(HttpResponse.bytes, %(summary 0 ((0 return))));
$region.effect(HttpResponse.header,
  %(summary 0 ((0 return) (1 (param 0)) (2 (param 0)) (2 retained))));
$region.effect(Router.files, %(summary 0 ((0 return) (2 (param 0)))));
$region.effect(HttpServer.new, %(summary 1 ((0 result) ((element 1) result))));
$region.effect(HttpServer.start, %(summary 0 ((0 retained))));
$region.effect(HttpServer.close, %(summary 0 ()));

static String _line(HttpInput *input, int limit, int status) {
  if (limit < 2) Http.fail(status, "headers too large");
  char stack[4096], *bytes = stack;
  auto Block spill = NULL;
  int size = 0;
  if (input.file) flockfile(input.file);
  defer if (input.file) funlockfile(input.file);
  for (;;) {
    int byte = _byte(input);
    if (byte == EOF) {
      if (size) Http.fail(400, "incomplete line");
      return NULL;
    }
    if (!byte) Http.fail(400, "NUL in header");
    if (size >= limit) Http.fail(status, "line too large");
    if (size == sizeof(stack)) {
      spill = Block.new(1);
      spill.reserve(limit);
      bytes = spill.bytes;
      memcpy(bytes, stack, size);
    }
    bytes[size++] = byte;
    if (byte == '\n') break;
  }
  if (size < 2 || bytes[size - 2] != '\r') Http.fail(400, "CRLF required");
  return String.new_len(bytes, size - 2);
}

static int _byte(HttpInput *input) {
  if (input.file) {
    int byte = getc_unlocked(input.file);
    if (byte == EOF) {
      input.file.readblock(0);
      input.eof = 1;
    }
    return byte;
  }
  if (input.offset == input.length) {
    input.length = input.socket.read_some(input.bytes, 4096);
    input.offset = 0;
    if (!input.length) { input.eof = 1; return EOF; }
  }
  return input.bytes[input.offset++];
}

static String _body(HttpInput *input, size_t length) {
  if (input.file) return input.file.readblock(length);
  Block body = auto Block.new(1);
  body.reserve(length);
  size_t count = input.length - input.offset;
  if (count > length) count = length;
  memcpy(body.bytes, input.bytes + input.offset, count);
  input.offset += count;
  while (count < length) {
    size_t read = input.socket.read_some(
      (char *) body.bytes + count, length - count);
    if (!read) break;
    count += read;
  }
  if (memchr(body.bytes, 0, count)) Http.fail(400, "body is not text");
  return String.new_len(body.bytes, count);
}

/* Decodes the path and query of `target`. Decoded URL text holds no CR or
   LF, which could split a header or a log line. */
static void _decode_target(HttpRequest req, String target) {
  String decoded = NULL;
  try decoded = target.percent_decode();
  catch %(malformed *): Http.fail(400, "invalid percent escape in URL");
  if (strpbrk(decoded, "\r\n")) Http.fail(400, "invalid URL byte");
  int question = target.find("?");
  req.path = (question < 0 ? target : target[:question]).percent_decode();
  req.query = question < 0 ? {} : Url.parse_query(target[question + 1:]);
}

static int _method(String method) =>
  method == "GET" || method == "POST" || method == "PUT" ||
  method == "DELETE" || method == "HEAD" || method == "OPTIONS" ||
  method == "PATCH";

static int _keep_alive(String values, int keep) {
  const char *start = values;
  while (start && *start) {
    const char *comma = strchr(start, ',');
    const char *end = comma ? comma : start + strlen(start);
    while (start < end && strchr(" \t\n\v\f\r", (unsigned char) *start))
      start++;
    while (end > start && strchr(" \t\n\v\f\r", (unsigned char) end[-1]))
      end--;
    size_t size = end - start;
    if (size == 5 && !strncasecmp(start, "close", size)) return 0;
    if (size == 10 && !strncasecmp(start, "keep-alive", size)) keep = 1;
    start = comma ? comma + 1 : NULL;
  }
  return keep;
}

static int _header_name(String name) {
  if (!name) return 0;
  for (int i = 0; i < name.len(); i++) {
    int byte = (unsigned char) name[i];
    if (!isalnum(byte) && !strchr("!#$%&'*+-.^_`|~", byte)) return 0;
  }
  return 1;
}

static int _match(List pattern, List path) {
  while (pattern) {
    String segment = pattern.car(); pattern = pattern.cdr();
    if (segment && segment[0] == '*') return !pattern;
    if (!path) return 0;
    String value = path.car(); path = path.cdr();
    if (segment && segment[0] == ':') {
      if (!value) return 0;
    }
    else if (segment != value) return 0;
  }
  return !path;
}

/* Reports whether a route for `method` matches `segments`. */
static int _routed(Router router, Symbol method, List segments) {
  foreach (Var entry in router.routes) {
    HttpRoute route = entry.pointer();
    if (route.method == method && _match(route.segments, segments)) return 1;
  }
  return 0;
}

static void _capture(List pattern, List path, Map captures) {
  while (pattern) {
    String segment = pattern.car(); pattern = pattern.cdr();
    if (segment && segment[0] == '*') {
      captures[String.new(segment + 1)] = String.join("/", path);
      return;
    }
    String value = path.car(); path = path.cdr();
    if (segment && segment[0] == ':')
      captures[String.new(segment + 1)] = value;
  }
}

static const char *_reason(int code) {
  switch (code) {
    case 200: return "OK"; case 201: return "Created";
    case 204: return "No Content"; case 400: return "Bad Request";
    case 404: return "Not Found"; case 405: return "Method Not Allowed";
    case 411: return "Length Required"; case 413: return "Content Too Large";
    case 422: return "Unprocessable Content";
    case 431: return "Request Header Fields Too Large";
    case 500: return "Internal Server Error";
    default: return "Response";
  }
}

static String _mime(String ext) {
  Map types = {
    ".html": "text/html; charset=utf-8", ".css": "text/css",
    ".js": "text/javascript", ".json": "application/json",
    ".txt": "text/plain", ".svg": "image/svg+xml", ".png": "image/png",
    ".jpg": "image/jpeg", ".gif": "image/gif", ".ico": "image/x-icon"};
  return types.contains(ext) ? types[ext].str() : "application/octet-stream";
}

static Var _accept(Var value) {
  HttpServer s = value.pointer();
  s.serve();
  return void;
}

static Var _worker(Var value) {
  HttpServer s = value.pointer();
  foreach (int fd in s.channel) {
    Context connection = auto Context.open_isolated_named("connection");
    try {
      Socket peer = auto Socket.adopt(fd);
      peer.set_timeout(s.idle_ms);
      _connection(s, peer);
    }
    catch %(io-fail *): { }
  }
  return void;
}

static void _connection(HttpServer s, Socket peer) {
  unsigned char bytes[4096];
  HttpInput input = { .file = (void *) s.threads ? peer.input : NULL,
                      .socket = peer, .bytes = bytes };
  for (;;) {
    Context context = auto Context.open_isolated_named("request");
    HttpResponse res = HttpResponse.new();
    HttpRequest req = NULL;
    int keep = 0;
    try {
      try req = _request(&input, s.body_limit);
      catch %(io-fail *): return;
      if (!req) return;
      keep = req.keep_alive;
      s.router.dispatch(req, res);
    }
    catch %(http-fail (status ?status) (reason ?reason)): {
      res = HttpResponse.new();
      res.status(status.integer()).json({"error": reason});
    }
    catch %(malformed (operation "Json.parse") *): {
      res = HttpResponse.new();
      res.status(400).json({"error": "malformed JSON"});
    }
    catch %(malformed *): {
      res = HttpResponse.new();
      res.status(400).json({"error": "malformed request"});
    }
    catch %(?code *detail): {
      s.logger.error(<http>, %(code $code), %(detail $detail));
      res = HttpResponse.new();
      res.status(500).json({"error": "internal server error"});
    }
    _write(
      res, peer.output, input.file ? NULL : peer, keep,
      req && req.method == <head>);
    s.logger.info(
      <http>, %(status $(res.code)), %(path $(req ? req.path : NULL)));
    if (!keep || __atomic_load_n(&s.listener.stopped, __ATOMIC_ACQUIRE))
      return;
  }
}

/** Initializes zeroed HttpRequest storage without acquiring resources. */
void HttpRequest.init(HttpRequest value) { memset(value, 0, sizeof(*value)); }
