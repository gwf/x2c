#include "typed-array.x"
#include "typed-map.x"

static int hashes, comparisons;

static unsigned key_hash(int key) {
  hashes++;
  return (unsigned) key;
}

static int same_key(int a, int b) {
  comparisons++;
  return a == b;
}

$map.of(Scores, int, short, hash: key_hash, equal: same_key);
$array.of(Counts, unsigned);

// Inheriting the array's slot operation must not bypass this updateindex.
typedef Counts Adjusted;
unsigned Adjusted.getindex(Adjusted a, int i) => Counts_getindex(a, i);
unsigned Adjusted.updateindex(Adjusted a, int i, Symbol op, unsigned rhs) =>
  Counts_updateindex(a, i, op, rhs + 1);
protocol Index(Adjusted);

int main(void) {
  double factor = 1.5;
  auto MapIntInt numbers = {1: 100};
  auto MapStringInt names = {"a": 100};
  printf("%d %d\n", numbers[1] *= factor, names["a"] *= factor);

  auto Scores scores = Scores.new();
  scores[7] = 12;
  int order = 0;
  hashes = comparisons = 0;
  short result = (order = order * 10 + 1, scores)[(order = order * 10 + 2, 7)]
    *= (order = order * 10 + 3, factor);
  printf("%d %d %d %d\n", result, order, hashes, comparisons);

  short first = scores[9] += 3.75;
  short second = scores[9] += -1.25;
  int caught = 0;
  try scores[7] %= 2.5;
  catch %(bad-types *): caught++;
  try scores[7] <<= 65537;
  catch %(bad-shift *): caught++;
  try scores[8] *= factor;
  catch %(bad-arg *): caught++;
  printf(
    "%d %d %d %d %d\n", first, second, caught, scores[7], scores.contains(8));

  auto Counts counts = Counts.new();
  counts.push(12);
  unsigned scaled = counts[0] *= factor;
  Adjusted adjusted = counts;
  unsigned custom = adjusted[0] *= factor;
  counts[0] = ~0u;
  printf("%u %u %u\n", scaled, custom, counts[0] >>= 31);
  Var multiplier = 1.5, limit = 32768.0;
  Array fractions = [0.5, -1.25];
  Map factors = {"scale": 1.5};
  auto ArrayInt packed = ArrayInt.new();
  packed.push(12);
  counts[0] = 12;
  printf("%d %d %d %u\n", numbers[1] *= multiplier,
         names["a"] *= factors["scale"], packed[0] /= fractions[0],
         counts[0] *= multiplier);
  printf("%d %u\n", numbers.updateindex(1, <*>, multiplier),
         adjusted[0] *= multiplier);

  order = hashes = comparisons = 0;
  result = (order = order * 10 + 1, scores)[(order = order * 10 + 2, 7)]
    += (order = order * 10 + 3, fractions[1]);
  printf("%d %d %d %d\n", result, order, hashes, comparisons);

  // The operand alone exceeds short's range. The sum can still fit.
  caught = 0;
  try scores[7] += limit;
  catch %(conv-range *): caught++;
  try scores[8] += limit;
  catch %(conv-range *): caught++;
  printf("%d %d %d\n", caught, scores[7], scores.contains(8));
  first = scores[8] += fractions[1];
  second = scores[8] += limit;
  printf("%d %d\n", first, second);
  return 0;
}
