#include "x2c.x"

typedef struct PackageValue1 { int64_t value; } *PackageValue1;
typedef struct Votnvsca { int64_t flag; } *Votnvsca;
typedef struct demo__JsonValue { int64_t value; } *demo__JsonValue;
typedef struct demo__JsonBool { int64_t flag; } *demo__JsonBool;
typedef struct ShortBox { int64_t value; } *ShortBox;

Var PackageValue1.var(PackageValue1 v) => Var.new($var.tag(PackageValue1), v);
PackageValue1 Var.packagevalue1(Var v) => (PackageValue1) v.pointer();
String PackageValue1.str(PackageValue1 v) => %"longval:$(v.value)";
protocol Var(PackageValue1);

Var Votnvsca.var(Votnvsca v) => Var.new($var.tag(Votnvsca), v);
Votnvsca Var.votnvsca(Var v) => (Votnvsca) v.pointer();
String Votnvsca.str(Votnvsca v) => v.flag ? "longtrue" : "longfalse";
protocol Var(Votnvsca);

Var demo__JsonValue.var(demo__JsonValue v) =>
  Var.new($var.tag(demo__JsonValue), v);
demo__JsonValue Var.demo__jsonvalue(Var v) => (demo__JsonValue) v.pointer();
String demo__JsonValue.str(demo__JsonValue v) => %"pkgval:$(v.value)";
protocol Var(demo__JsonValue);

Var demo__JsonBool.var(demo__JsonBool v) =>
  Var.new($var.tag(demo__JsonBool), v);
demo__JsonBool Var.demo__jsonbool(Var v) => (demo__JsonBool) v.pointer();
String demo__JsonBool.str(demo__JsonBool v) => v.flag ? "pkgtrue" : "pkgfalse";
protocol Var(demo__JsonBool) tag <demobool>;

Var ShortBox.var(ShortBox v) => Var.new($var.tag(ShortBox), v);
ShortBox Var.shortbox(Var v) => (ShortBox) v.pointer();
String ShortBox.str(ShortBox v) => %"short:$(v.value)";
protocol Var(ShortBox);

int main(void) {
  PackageValue1 lv = &(struct PackageValue1){ 7 };
  Votnvsca lb = &(struct Votnvsca){ 1 };
  demo__JsonValue pv = &(struct demo__JsonValue){ 9 };
  demo__JsonBool pb = &(struct demo__JsonBool){ 0 };
  ShortBox sb = &(struct ShortBox){ 3 };
  Var v_lv = lv, v_lb = lb, v_pv = pv, v_pb = pb, v_sb = sb;
  printf("named_types=%d explicit_tag=%d\n",
    $var.tag(PackageValue1) == Symbol.new("packagevalue1") &&
    $var.tag(Votnvsca) == <votnvsca>,
    $var.tag(demo__JsonBool) == <demobool> && v_pb.tag() == <demobool>);
  printf("short_exact=%d builtin_str=%d builtin_int=%d\n",
    $var.tag(ShortBox) == <shortbox>,
    $var.tag(String) == <string>,
    $var.tag(int) == <i32>);
  printf("is=%d %d %d %d %d\n",
    v_lv is PackageValue1 && v_lv is not Votnvsca,
    v_lb is Votnvsca && v_lb is not PackageValue1,
    v_pv is demo__JsonValue && v_pv is not demo__JsonBool,
    v_pb is demo__JsonBool && v_pb is not demo__JsonValue,
    v_sb is ShortBox);
  printf("str=%s %s %s %s %s\n", v_lv, v_lb, v_pv, v_pb, v_sb);
  return 0;
}
