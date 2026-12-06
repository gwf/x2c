typedef struct Coordinate { int x, y; } Coordinate;
$array.of(Coordinates, Coordinate);
$array.of(BoxedCounts, unsigned, box: 1);

void print_views(void) {
  auto Coordinates points = Coordinates.new();
  points.push((Coordinate){ 3, 4 });
  points.at(0)->x = 8;
  printf("%d %d\n", points.data()[0].x, points[0].y);
  auto BoxedCounts counts = BoxedCounts.new();
  counts.push(42);
  printf("%u\n", counts.data()[0]);
}
