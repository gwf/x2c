typedef struct Reading { int sensor, value; } Reading;
$array.of(Readings, Reading);
$map.of(Totals, int, int);
$set.of(Sensors, int);

int main(void) {
  Readings readings = Readings.new();
  readings.push((Reading){7, 12});
  readings.push((Reading){7, 15});

  Totals totals = Totals.new();
  Sensors sensors = Sensors.new();
  for (int i = 0; i < readings.len(); i++) {
    Reading r = readings[i];
    sensors.insert(r.sensor);
    totals[r.sensor] += r.value;
  }
  printf("%d sensor, total %d\n", (int) sensors.len(), totals[7]);
  return 0;
}
