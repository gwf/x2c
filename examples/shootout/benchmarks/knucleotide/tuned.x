/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 */

#include "typed-array.x"

static unsigned _kmer_hash(ulong key) => x2c_hash_word(key);

$map.of(KmerCounts, ulong, int, hash: _kmer_hash);

int main(void) {
  ArrayChar sequence = _read();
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

static String _report(ArrayChar sequence, String target) {
  int width = target.len();
  KmerCounts counts = _count(sequence, width);
  Buffer output = auto Buffer.new();
  if (width <= 2) {
    Map frequencies = {};
    foreach ((ulong code, int count) in counts) {
      char key[3] = {};
      for (int pos = width; pos--;) {
        key[pos] = "ACGT"[code & 3];
        code >>= 2;
      }
      frequencies[String.new_len(key, width)] = count;
    }
    Array keys = [];
    foreach ((String key, Var count) in frequencies) keys.push(key);
    keys.sort_with(%!(String a, String b) => {
      int difference = frequencies[b].int() - frequencies[a].int();
      return difference ? difference : a.compare(b);
    });
    foreach (String key in keys)
      output.printf("%s %.3f\n", key,
        100.0 * frequencies[key].int() / (sequence.len() - width + 1));
    output.write("\n");
  }
  else {
    ulong query = 0;
    for (int i = 0; i < width; i++) query = (query << 2) | _code(target[i]);
    output.printf("%d\t%s\n", counts.getdefault(query, 0), target);
  }
  return output;
}

static ArrayChar _read(void) {
  ArrayChar sequence = ArrayChar.new();
  int found = 0;
  foreach (Buffer line in Stdin) {
    if (!found) {
      if (line.startswith(">THREE")) found = 1;
    }
    else {
      if (line.startswith(">")) break;
      while (line && (line[-1] == '\n' || line[-1] == '\r')) line.unwrite(1);
      for (int i = 0; i < line.len(); i++) sequence.push(_code(line[i]));
    }
  }
  return sequence;
}

static int _code(char base) {
  switch (base) {
    case 'A': case 'a': return 0;
    case 'C': case 'c': return 1;
    case 'G': case 'g': return 2;
    case 'T': case 't': return 3;
    default: raise %(bad-arg (base $((int) base)));
  }
}

static KmerCounts _count(ArrayChar sequence, int width) {
  KmerCounts counts = KmerCounts.new_capacity(width == 1 ? 8 : 32);
  ulong mask = (1UL << (2 * width)) - 1, kmer = 0;
  for (size_t i = 0; i < sequence.len(); i++) {
    kmer = ((kmer << 2) | sequence[i]) & mask;
    if (i + 1 >= width) counts[kmer] += 1;
  }
  return counts;
}
