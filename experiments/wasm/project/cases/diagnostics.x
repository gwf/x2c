#include "x2c.x"
#include "meta.x"

meta static String option_name(String name) {
  if (name == "pad") {
    x2c_diagnostic_warn("obsolete option", "use padding");
    return "padding";
  }
  if (name == "") x2c_diagnostic_fail("empty option", "expected a name");
  if (name.startswith("_")) raise %(private (name $name));
  return name;
}

String warning(void) => $option_name("pad");
String rejected(void) => $option_name("");
String raised(void) => $option_name("_id");
String recovered(void) => $option_name("width");
