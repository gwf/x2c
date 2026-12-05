#include "x2c.x"
#include "meta.x"
#include "meta-header-declarations-api.h"

int hdr_total = 0;
int hdr_sum(HdrPoint p, HdrId bias) => p.x + p.y + bias;

meta String query_header(String suffix) {
  List rows = x2c_header_declarations(suffix);
  if (!rows) return "null";
  Array lines = [];
  foreach (List row in rows) {
    (Symbol kind, String name, Type type) = row;
    if (kind == <function>) {
      String params = Code.named_parameters(name).repr();
      lines.push(%"$kind $name $(type.repr()) $params");
    } else lines.push(%"$kind $name $(type.repr())");
  }
  return "\n".join(lines.list_free());
}

int main(void) {
  printf("%s\n", $query_header("meta-header-declarations-api.h"));
  printf("missing=%s\n", $query_header("does-not-exist.h"));
  printf("partial=%s\n", $query_header("declarations-api.h"));
  return 0;
}
