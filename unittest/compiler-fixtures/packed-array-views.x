typedef struct Coordinate { int x, y; } Coordinate;
$array.of(Coordinates, Coordinate);

int main(void) {
  auto Coordinates points = Coordinates.new();
  points.push((Coordinate){ 3, 4 });
  points.at(0)->x = 8;
  printf("%d %d\n", points.data()[0].x, points[0].y);
  return 0;
}
