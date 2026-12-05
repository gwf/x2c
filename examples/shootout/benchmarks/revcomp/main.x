/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 */

int main(void) {
  Buffer sequence = auto Buffer.new();
  foreach (Buffer line in Stdin) {
    if (line.startswith(">")) {
      _write(sequence);
      sequence.clear();
      Stdout.write_buffer(line);
    }
    else {
      while (line && (line[-1] == '\n' || line[-1] == '\r')) line.unwrite(1);
      sequence.write_buffer(line);
    }
  }
  _write(sequence);
  return 0;
}

static void _write(Buffer sequence) {
  Buffer line = auto Buffer.new();
  for (ptrdiff_t end = sequence.len(); end > 0;) {
    line.clear();
    int count = end > 60 ? 60 : end;
    for (int i = 0; i < count; i++)
      line.write_char(_complement(sequence.get(--end)));
    line.newline();
    Stdout.write_buffer(line);
  }
}

static int _complement(int ch) {
  if (ch >= 'a' && ch <= 'z') ch -= 'a' - 'A';
  switch (ch) {
    case 'A': return 'T';
    case 'C': return 'G';
    case 'G': return 'C';
    case 'T': case 'U': return 'A';
    case 'M': return 'K';
    case 'R': return 'Y';
    case 'W': return 'W';
    case 'S': return 'S';
    case 'Y': return 'R';
    case 'K': return 'M';
    case 'V': return 'B';
    case 'H': return 'D';
    case 'D': return 'H';
    case 'B': return 'V';
    case 'N': return 'N';
    default: return ch;
  }
}
