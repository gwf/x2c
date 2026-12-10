#include "x2c.x"
#include "ffi.x"

static class Cell struct { int value; } *;
static void _release(void *ptr) { free(ptr); }
$ffi.handle(Handle, void *, _release);
typedef struct Resource { int value; } *Resource;
void Resource.release(Resource r) { xfree(r); }
$cleanup.by(Resource, release);
Resource resource_new(void);

File escaped_file(void) {
  File file = auto File.open("/dev/null", "r");
  return file;
}
Channel escaped_channel(void) {
  Channel chan = auto Channel.new();
  return chan;
}
Lisp escaped_lisp(void) {
  Lisp lisp = auto Lisp.new();
  return lisp;
}
Handle escaped_handle(void) {
  Handle handle = auto Handle.wrap(NULL);
  return handle;
}
Cell escaped_class(void) {
  Cell cell = auto Cell.new(1);
  return cell;
}
Resource escaped_resource(void) {
  Resource resource = auto resource_new();
  return resource;
}
void *closed_handle(void) {
  Handle h = Handle.wrap(NULL);
  h.close();
  return h.native();
}
int released_resource(void) {
  Resource r = resource_new();
  r.cleanup();
  return r.value;
}

class Borrowed struct { int value; } *;
void Borrowed.cleanup(Borrowed value) { (void)value; }
$region.effect(Borrowed.cleanup, %(summary 0 ()));

Borrowed borrowed_override(void) {
  Borrowed borrowed = auto Borrowed.new(2);
  return borrowed;
}
