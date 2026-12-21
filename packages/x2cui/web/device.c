#include <emscripten.h>
EM_JS(int, device_select, (int index), {return parent.lab.select(index);});
EM_JS(void, device_skip, (), {parent.lab.skip();});
EM_JS(void, device_review, (), {parent.lab.review();});
EM_JS(void, read_field, (int field, char *out), {
  stringToUTF8(parent.lab.fields[field],Number(out),256);
});
char *device_field(int field) {
  static char out[256];
  read_field(field,out);
  return out;
}
EM_JS(int, device_jump, (), {
  const i=parent.lab.jump;
  parent.lab.jump=-1;
  return i;
});
