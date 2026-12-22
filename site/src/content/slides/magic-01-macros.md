---
slug: templates
section: magic
home: true
order: 2
tab: templates
title: Types from templates.
completeExample: magic/templates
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

A template can generate declarations for a type you supply. Here
`$array.of` packs readings, `$set.of` counts each sensor once, and
`$map.of` totals its readings. Compare these types with the List, Array
and Map in the [collections example](/tour/love/#love-collections).
