#include "x2c.x"
#include "meta.x"

typedef int Pixels;
typedef struct { Pixels gap; int _id; } RowOptions;
typedef struct { String hint; Pixels width; double step; } SliderOptions;

void row_begin(int columns, const RowOptions *options);
void slider_ex(String label, double value, const SliderOptions *options);

meta static String view_kind(Type type) {
  if (Type.is_text(type)) return "text";
  return Type.numeric(Type.resolve(type)) ? "number" : NULL;
}

meta static List view_table(String section, List functions) {
  Array rows = [];
  foreach (String function in functions) {
    List parameters = Code.named_parameters(function);
    List types = Type.parameters(Code.type(x2c_ident(function)));
    Array arguments = [], options = [];
    for (int i = 0; i < types.len(); i++) {
      Type type = types[i];
      String name = ((List) parameters[i])[0];
      if (name == "options") {
        foreach (List field in Type.fields(Type.element(type))) {
          String spelled = field.car();
          if (spelled.startswith("_")) continue;
          String kind = view_kind(field[1]);
          if (kind) options.push(%($spelled $kind));
        }
      }
      else arguments.push(%($name $(view_kind(type))));
    }
    rows.push(%($function $(arguments.list_free()) $(options.list_free())));
  }
  return %($section $(rows.list_free()));
}

int main(void) {
  List layout = $_x2c_literal_list($view_table("ui", %("row_begin")));
  List panel = $_x2c_literal_list($view_table("settings", %(
    "row_begin" "slider_ex" "slider_ex" "row_begin")));
  printf("%s\n%s\n", layout.repr().str(), panel.repr().str());
  return 0;
}
