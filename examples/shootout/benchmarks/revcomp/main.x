/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 */

int main(void) {
  unsigned char complements[256];
  for (int i = 0; i < 256; i++)
    complements[i] = i >= 'a' && i <= 'z' ? i - 'a' + 'A' : i;
  String codes = "ACGTUMRWSYKVHDBN", pairs = "TGCAAKYWSRMBDHVN";
  for (int i = 0; i < codes.len(); i++) {
    complements[codes[i]] = pairs[i];
    complements[codes[i] + 'a' - 'A'] = pairs[i];
  }
  Buffer sequence = auto Buffer.new();
  foreach (Buffer line in Stdin) {
    if (line.startswith(">")) {
      _write(sequence, complements);
      sequence.clear();
      Stdout.write_buffer(line);
    }
    else {
      while (line && (line[-1] == '\n' || line[-1] == '\r')) line.unwrite(1);
      sequence.write_buffer(line);
    }
  }
  _write(sequence, complements);
  return 0;
}

static void _write(Buffer sequence, const unsigned char *complements) {
  Buffer line = auto Buffer.new();
  for (ptrdiff_t end = sequence.len(); end > 0;) {
    int count = end > 60 ? 60 : end;
    for (int i = 0; i < count; i++)
      line.write_char(complements[(unsigned char) sequence.get(--end)]);
    line.newline();
    if (line.len() >= 61 * 256) {
      Stdout.write_buffer(line);
      line.clear();
    }
  }
  if (line) Stdout.write_buffer(line);
}
