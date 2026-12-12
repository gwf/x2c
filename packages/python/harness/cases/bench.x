/*  bench.x -- x2c sides of the Python speed table

    Each function is the tuned x2c form of one workload: native loops,
    typed arrays, borrowed word views, and typed maps.
*/

#include "substring-map.x"
#include "typed-array.x"
#include "typed-map.x"
#include "json.x"
#include "digest.x"
#include "encoding.x"

long add(long a, long b) => a + b;
void nothing(void) {}

/* The start below `limit` with the longest Collatz chain. */
long collatz_best(long limit) {
  long best = 1, best_steps = 0;
  for (long start = 1; start < limit; start++) {
    long n = start, steps = 0;
    while (n != 1) {
      n = n % 2 ? 3 * n + 1 : n / 2;
      steps++;
    }
    if (steps > best_steps) {
      best = start;
      best_steps = steps;
    }
  }
  return best;
}

/* The count of primes below `limit`, by a byte sieve. */
long prime_count(long limit) {
  char *composite = auto Scope.calloc(limit + 1, 1);
  long count = 0;
  for (long n = 2; n < limit; n++) {
    if (composite[n]) continue;
    count++;
    for (long multiple = n * n; multiple < limit; multiple += n)
      composite[multiple] = 1;
  }
  return count;
}

double sum_squares(ArrayDbl values) {
  double total = 0;
  foreach (double value in values) total += value * value;
  return total;
}

double dot(ArrayDbl left, ArrayDbl right) {
  double total = 0;
  for (int i = 0, n = (int) left.len(); i < n; i++)
    total += left[i] * right[i];
  return total;
}

/* `count` doubles: the running sum of 1/n. Python reads the result's
   storage in place. */
ArrayDbl harmonics(long count) {
  ArrayDbl out = ArrayDbl.new();
  double total = 0;
  for (long n = 1; n <= count; n++) out.push(total += 1.0 / n);
  return out;
}

MapSubInt word_counts(String text) {
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in text) counts.increment(word);
  return counts;
}

long unique_words(String text) {
  MapSubInt counts = auto MapSubInt.new();
  foreach (Substr word in text) counts.increment(word);
  return counts.len();
}

Var json_parse(String text) => Json.parse(text);
String json_write(Var value) => value.json();

/* The sum of the `"n"` field of each record in a JSON array. */
long json_total(String text) {
  long total = 0;
  foreach (Map record in Json.parse(text).array())
    total += record["n"].integer();
  return total;
}

String sha256(String text) => text.sha256();
String base64_encode(Block bytes) => bytes.base64_encode();

long byte_length(String text) => text.len();
String echo_string(String text) => text;
Array echo_array(Array values) => values;
Map echo_map(Map values) => values;
ArrayDbl echo_doubles(ArrayDbl values) => values;

long call_many(Func f, long times) {
  long total = 0;
  for (long i = 0; i < times; i++) total += (long) f(i);
  return total;
}
