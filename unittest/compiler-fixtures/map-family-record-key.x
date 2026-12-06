typedef struct GridKey { int x, y; } GridKey;
unsigned GridKey.hash(GridKey k) => (unsigned) (k.x + 101 * k.y);
int GridKey.equal(GridKey a, GridKey b) => a.x == b.x && a.y == b.y;

$map.of(Visits, GridKey, unsigned);
$map.of(Counts, double, int);

int main(void) {
  Visits visits = Visits.new();
  for (int i = 0; i < 100; i++) {
    GridKey key = { i, 4 };
    visits[key] = i;
  }
  GridKey pick = { 81, 4 };
  visits[pick] += 2;
  printf("%u %u\n", visits.len(), visits[pick]);
  Counts counts = Counts.new();
  counts[-0.0] = 7;
  return counts.get(0.0) != 7;
}
