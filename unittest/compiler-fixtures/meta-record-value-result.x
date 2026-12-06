#include "x2c.x"
typedef struct Extent { int width, height; } Extent;
typedef struct Theme {
  Extent size;
  String name;
  Symbol mode;
  List flags;
  Array stops;
  Map limits;
  Var scale;
} Theme;
meta static Theme theme(Theme input) {
  input.size.width *= input.scale.integer();
  return input;
}
static Theme screen(void) {
  return $theme((Theme){
    .size = {.height = 6, .width = 4}, .name = "screen", .mode = <wide>,
    .flags = %(copy large), .stops = [2, 4], .limits = {"max": 8}, .scale = 3
  });
}
int main(void) {
  Theme changed = screen(), value = screen();
  changed.stops[1] = 11;
  changed.limits["max"] = 13;
  printf("%d %d %s %s %d %ld %ld %ld\n", value.size.width, value.size.height,
         value.name, value.mode.str(), value.flags.len(),
         value.stops[1].integer(), value.limits["max"].integer(), value.scale.integer());
  return 0;
}
