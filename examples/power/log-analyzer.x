/* Count HTTP status codes in one or more logs, one worker per input file.
   Each line starts with a status code followed by the requested path. */
#pragma x2c strict-regions
#include "system-macros.x"
#include <ctype.h>

$array.of(StatusCodes, int);
$map.of(StatusCounts, int, int);
$set.of(StatusSet, int);

static int status_code(Buffer line) {
  if (line.len() < 4 || line[3] != ' ' || line[0] < '1' || line[0] > '5' ||
      !isdigit((unsigned char) line[1]) || !isdigit((unsigned char) line[2]))
    raise %(bad-arg (operation "read status") (line $(line.str())));
  return 100 * (line[0] - '0') + 10 * (line[1] - '0') + line[2] - '0';
}

static Var scan(Var filename) {
  Map result = {};
  {
    Scope.open_arena();
    defer Scope.close();
    StatusCounts counts = StatusCounts.new();
    StatusCodes codes = StatusCodes.new();
    StatusSet seen = StatusSet.new();
    File file = auto File.open(filename.string(), "r");
    foreach (Buffer line in file) {
      int code = status_code(line);
      if (seen.insert(code)) codes.push(code);
      counts[code] += 1;
    }
    foreach (int code in codes) result[code] = counts[code];
  }
  return result;
}

int main(int argc, char **argv) {
  if (argc < 2) {
    Stderr.puts("usage: log-analyzer FILE ...\n");
    return 2;
  }
  Array workers = [];
  defer Thread.finish_all(workers);
  for (int i = 1; i < argc; i++)
    workers.push(Thread.start_exported(scan, String.new(argv[i])));
  Map totals = {};
  while (workers.len()) {
    Map counts = Thread.finish_any(workers);
    foreach (Var (code, count) in counts) totals[code] += count;
  }
  foreach (Var code in totals.keys().list().sort())
    printf("%ld %ld\n", code.integer(), totals[code].integer());
  return 0;
}
