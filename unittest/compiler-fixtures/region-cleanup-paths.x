#include "x2c.x"

class Marker struct { int id; } *;
void Marker.free(Marker value) { (void)value; }
$region.effect(Marker.free, %(free));

Marker cleared_twice(Marker input) {
  auto Marker slot = input;
  defer slot.free();
  Marker saved = slot;
  slot = NULL;
  return saved;
}

Marker jump_over_clear(int keep) {
  auto Marker slot = Marker.new(1);
  Marker saved = slot;
  if (keep) goto done;
  slot = NULL;
  return saved;
done:
  return saved;
}

Marker after_join(Marker input, int jump) {
  auto Marker slot = input;
  Marker saved = slot;
  if (jump) goto done;
  (void)slot;
done:
  slot = NULL;
  return saved;
}

Marker choose_first(Marker first, Marker second, int change) {
  Marker selected = first;
  if (change) selected = second;
  auto Marker owner = selected;
  return first;
}

Marker choose_second(Marker first, Marker second, int change) {
  Marker selected = first;
  if (change) selected = second;
  auto Marker owner = selected;
  return second;
}

Marker replaced(Marker first, Marker second) {
  Marker selected = first;
  selected = second;
  auto Marker owner = selected;
  return first;
}

Marker both_replace(Marker old, Marker first, Marker second, int change) {
  Marker selected = old;
  if (change) selected = first;
  else selected = second;
  auto Marker owner = selected;
  return old;
}

Marker jump_inside_arm(Marker first, Marker second, int change) {
  Marker selected = first;
  if (change) {
    goto set_second;
  set_second:
    selected = second;
  }
  auto Marker owner = selected;
  return second;
}

int jump_out(Marker input, int jump) {
  {
    auto Marker owner = input;
    if (jump) goto done;
    owner = NULL;
  }
done:
  return input != NULL;
}

Marker jump_after_transfer(Marker input, int jump) {
  {
    auto Marker owner = input;
    owner = NULL;
    if (jump) goto done;
  }
done:
  return input;
}
