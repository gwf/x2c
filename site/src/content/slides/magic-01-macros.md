---
slug: macros
section: magic
home: true
order: 2
tab: typed containers
title: A type for every reading.
---

```x2c
typedef struct Reading { int sensor, value; } Reading;
$array.of(Readings, Reading);
$map.of(Totals, int, int);
$set.of(Sensors, int);

~int main(void) {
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
~  return 0;
~}
```

Each declaration generates a container type and its methods at compile time.
`Readings` stores records in a packed array. `Sensors` counts each sensor
once, and `Totals` stores an integer sum for each sensor ID.
