#include <stdio.h>
#include <string.h>
#include "lisp-bindings.x"

// One session per reactor. Dropping the instance releases its entire heap.
// The host lends source for this call and frees the returned string.
char *lisp_eval(const char *source) {
  static Lisp session;
  if (!session) {
    x2c_initialize();
    session = Lisp.new();
    session.bind("print", _print_value);
  }
  auto {
    String result = NULL;
    try result = session.eval_string(String.new(source)).repr();
    catch %(?code *detail): result = %"error: $(cons(code, detail).repr())";
    return strdup(result);
  }
}

static Var _print_value(Var value) {
  String text = value.str();
  puts(text ? text : "");
  fflush(stdout);
  return %();
}
