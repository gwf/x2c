#include "x2c.x"

static class Cell struct { int value; } *;

class Owner struct { int value; } *;
void Owner.free(Owner owner) { xfree(owner); }
$region.effect(Owner.free, %(free));

class Borrowed struct { int value; } *;
void Borrowed.free(Borrowed borrowed) { (void)borrowed; }
$region.effect(Borrowed.free, %(summary 0 ()));

Borrowed borrowed_override(void) {
  auto Borrowed borrowed = Borrowed.new(2);
  return borrowed;
}

File escaped_file(void) {
  auto File file = File.open("/dev/null", "r");
  return file;
}
Channel escaped_channel(void) {
  auto Channel channel = Channel.new();
  return channel;
}
Lisp escaped_lisp(void) {
  auto Lisp lisp = Lisp.new();
  return lisp;
}
MatchPlan escaped_plan(Var pattern) {
  auto MatchPlan plan = MatchPlan.prepare(pattern);
  return plan;
}
Cell escaped_class(void) {
  auto Cell cell = Cell.new(1);
  return cell;
}
Owner escaped_override(void) {
  auto Owner owner = Owner.new(2);
  return owner;
}
int released_class(void) {
  Cell cell = Cell.new(1);
  cell.free();
  return cell.value;
}
int released_channel(void) {
  Channel channel = Channel.new();
  channel.cleanup();
  return channel != NULL;
}
int closed_file(void) {
  File file = File.open("/dev/null", "r");
  file.close();
  return file.readline() != NULL;
}
