/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 */

int main(void) {
  String sequence = _read();
  Array jobs = [], outputs = [];
  foreach (String key in %("A" "AA" "GGT" "GGTA" "GGTATT"
    "GGTATTTTAATT" "GGTATTTTAATTTATAGT")) {
    int i = outputs.len();
    outputs.push("");
    jobs.push(%!() => { outputs[i] = _report(sequence, key); });
  }
  Thread.run(jobs);
  foreach (String report in outputs) printf("%s", report);
  return 0;
}

static String _report(String sequence, String target) {
  int width = target.len();
  Map counts = _count(sequence, width);
  Buffer output = auto Buffer.new();
  if (width <= 2) {
    Array keys = [];
    foreach ((String key, Var count) in counts) keys.push(key);
    keys.sort_with(%!(String a, String b) => {
      int difference = counts[b].int() - counts[a].int();
      return difference ? difference : a.compare(b);
    });
    foreach (String key in keys)
      output.printf("%s %.3f\n", key,
        100.0 * counts[key].int() / (sequence.len() - width + 1));
    output.write("\n");
  }
  else output.printf("%d\t%s\n", counts.getdefault(target, 0), target);
  return output;
}

static String _read(void) {
  Buffer sequence = auto Buffer.new();
  int found = 0;
  foreach (Buffer line in Stdin) {
    if (!found) {
      if (line.startswith(">THREE")) found = 1;
    }
    else {
      if (line.startswith(">")) break;
      while (line && (line[-1] == '\n' || line[-1] == '\r')) line.unwrite(1);
      sequence.write_buffer(line);
    }
  }
  return sequence.str().upper();
}

static Map _count(String sequence, int width) {
  Map counts = Map.new_capacity(width == 1 ? 8 : 32);
  int last = sequence.len() - width;
  for (int i = 0; i <= last; i++)
    counts[sequence[i:i + width]] += 1;
  return counts;
}
