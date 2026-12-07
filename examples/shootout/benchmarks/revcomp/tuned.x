/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 */

#include "typed-array.x"
#include <string.h>
#include <errno.h>

class Record { ArrayChar header, sequence; Thread worker; } *;
static unsigned char complements[256];

int main(void) {
  for (int i = 0; i < 256; i++) complements[i] = i;
  String codes = "ACGTUMRWSYKVHDBN", pairs = "TGCAAKYWSRMBDHVN";
  for (int i = 0; i < codes.len(); i++) {
    complements[codes[i]] = pairs[i];
    complements[codes[i] + 'a' - 'A'] = pairs[i];
  }
  Array pending = auto [];
  Record record = Record.new();
  char input[16384];
  int line_start = 1, header = 0;
  size_t length;
  while ((length = fread(input, 1, sizeof(input), stdin)) > 0) {
    const char *cursor = input, *end = input + length;
    while (cursor < end) {
      if (line_start) {
        header = *cursor == '>';
        if (header && (record.header.len() || record.sequence.len())) {
          _submit(record, pending);
          record = Record.new();
        }
      }
      const char *newline = memchr(cursor, '\n', end - cursor);
      const char *next = newline ? newline + 1 : end;
      if (header) ((Block) record.header).append(cursor, next - cursor);
      else _append(record.sequence, cursor, (newline ? newline : end) - cursor);
      line_start = newline != NULL;
      cursor = next;
    }
  }
  if (ferror(stdin)) File.path_error(<read>, NULL, errno);
  _submit(record, pending);
  while (pending.len()) _write_first(pending);
  return 0;
}

static void Record.init(Record record) {
  record.header = ArrayChar.new();
  record.sequence = ArrayChar.new();
}

static void _submit(Record record, Array pending) {
  record.worker = Thread.start_exported(_format, record);
  pending.push(record);
  if (pending.len() == 3) _write_first(pending);
}

static void _write_first(Array pending) {
  Record record = pending.remove(0);
  ArrayChar output = auto record.worker.join();
  record.worker.free();
  Stdout.write_all(output.bytes, output.len());
  record.header.free();
  record.sequence.free();
  xfree(record);
}

static void _append(ArrayChar sequence, const char *cursor, size_t length) {
  const char *end = cursor + length;
  while (cursor < end) {
    const char *cr = memchr(cursor, '\r', end - cursor);
    const char *next = cr ? cr : end;
    ((Block) sequence).append(cursor, next - cursor);
    cursor = cr ? cr + 1 : end;
  }
}

static Var _format(Var input) {
  Record record = input;
  ArrayChar sequence = record.sequence, output = ArrayChar.new();
  size_t length = sequence.len();
  Block bytes = (Block) output;
  bytes.reserve(record.header.len() + length + (length + 59) / 60);
  bytes.append(record.header.bytes, record.header.len());
  char line[61];
  for (size_t end = length; end;) {
    int count = end > 60 ? 60 : end;
    for (int i = 0; i < count; i++)
      line[i] = complements[(unsigned char) sequence[--end]];
    line[count] = '\n';
    bytes.append(line, count + 1);
  }
  return output;
}
