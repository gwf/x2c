/* Serve the next queued job over HTTP, with a bounded wait and shutdown.
   The loopback client exercises delivery, timeout, and shutdown in order. */
#pragma x2c strict-regions
#include "derive.x"
#include "http.x"

typedef struct Options { int timeout; } Options;
$derive(Options, <args>, defaults: {timeout: 50});

typedef struct JobInfo { String name; int sequence; } JobInfo;
$derive(JobInfo, <json>);

static void dispatch(HttpResponse res, Channel jobs, Channel stop, int timeout) {
  ChannelCase cases[] = {Channel.recv_case(jobs), Channel.recv_case(stop)};
  switch (Channel.select(cases, 2, timeout)) {
    case 0: res.json(cases[0].value); break;
    case 1: res.status(503).text("shutting down"); break;
    default: res.status(408).text("queue timeout"); break;
  }
}

static int request(int port, int expected, String body) {
  Socket socket = auto Socket.connect("127.0.0.1", port, 2000);
  socket.set_timeout(2000);
  socket.output.puts("GET /next HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n");
  socket.output.flush();
  String status = socket.input.readline();
  if (!status || !status.startswith(%"HTTP/1.1 $expected ")) return 0;
  String line;
  while ((line = socket.input.readline()) && line != "\r\n") {}
  String payload = socket.input.string();
  if (expected == 200) {
    JobInfo job = JobInfo.from_json(payload);
    if (job.name != "index" || job.sequence != 1) return 0;
  }
  else if (payload != body) return 0;
  printf("GET /next -> %d\n", expected);
  return 1;
}

int main(int argc, char **argv) {
  Options options = Options.from_args(Args.from_argv(argc, argv));
  if (options.timeout < 1 || options.timeout > 1000) {
    Stderr.puts("timeout must be between 1 and 1000 ms\n");
    return 2;
  }
  Channel jobs = auto Channel.new(<map>, 1);
  Channel stop = auto Channel.new(<symbol>, 1);
  Router routes = Router.new();
  routes.get("/next", %!(HttpRequest req, HttpResponse res) =>
    dispatch(res, jobs, stop, options.timeout));
  Logger logger = Logger.new(<error>);
  defer logger.free();
  HttpServer server = HttpServer.new(routes, mode: <tasks>, host: "127.0.0.1",
                                    workers: 2, port: 0, logger: logger);
  defer server.close();
  server.start();
  JobInfo first = {"index", 1};
  jobs.send_owned(first.to_map());
  if (!request(server.port(), 200, first.json())) return 1;
  if (!request(server.port(), 408, "queue timeout")) return 1;
  stop.close();
  return request(server.port(), 503, "shutting down") ? 0 : 1;
}
