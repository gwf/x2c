#include "x2c.x"

typedef struct LongJsonValue { int64_t value; } *LongJsonValue;
typedef struct LongJsonBool { int64_t flag; } *LongJsonBool;
typedef struct demo__JsonValue { int64_t value; } *demo__JsonValue;
typedef struct demo__JsonBool { int64_t flag; } *demo__JsonBool;
typedef struct ShortBox { int64_t value; } *ShortBox;

Var LongJsonValue.var(LongJsonValue v) => Var.new($var.tag(LongJsonValue), v);
LongJsonValue Var.longjsonvalue(Var v) => (LongJsonValue) v.pointer();
String LongJsonValue.str(LongJsonValue v) => %"longval:$(v.value)";
protocol Var(LongJsonValue);

Var LongJsonBool.var(LongJsonBool v) => Var.new($var.tag(LongJsonBool), v);
LongJsonBool Var.longjsonbool(Var v) => (LongJsonBool) v.pointer();
String LongJsonBool.str(LongJsonBool v) => v.flag ? "longtrue" : "longfalse";
protocol Var(LongJsonBool);

Var demo__JsonValue.var(demo__JsonValue v) =>
  Var.new($var.tag(demo__JsonValue), v);
demo__JsonValue Var.demo__jsonvalue(Var v) => (demo__JsonValue) v.pointer();
String demo__JsonValue.str(demo__JsonValue v) => %"pkgval:$(v.value)";
protocol Var(demo__JsonValue);

Var demo__JsonBool.var(demo__JsonBool v) =>
  Var.new($var.tag(demo__JsonBool), v);
demo__JsonBool Var.demo__jsonbool(Var v) => (demo__JsonBool) v.pointer();
String demo__JsonBool.str(demo__JsonBool v) => v.flag ? "pkgtrue" : "pkgfalse";
protocol Var(demo__JsonBool);

Var ShortBox.var(ShortBox v) => Var.new($var.tag(ShortBox), v);
ShortBox Var.shortbox(Var v) => (ShortBox) v.pointer();
String ShortBox.str(ShortBox v) => %"short:$(v.value)";
protocol Var(ShortBox);

int main(void) {
  LongJsonValue lv = &(struct LongJsonValue){ 7 };
  LongJsonBool lb = &(struct LongJsonBool){ 1 };
  demo__JsonValue pv = &(struct demo__JsonValue){ 9 };
  demo__JsonBool pb = &(struct demo__JsonBool){ 0 };
  ShortBox sb = &(struct ShortBox){ 3 };
  Var v_lv = lv, v_lb = lb, v_pv = pv, v_pb = pb, v_sb = sb;
  printf("distinct_long=%d distinct_pkg=%d\n",
    $var.tag(LongJsonValue) != $var.tag(LongJsonBool),
    $var.tag(demo__JsonValue) != $var.tag(demo__JsonBool));
  printf("short_exact=%d builtin_str=%d builtin_int=%d\n",
    $var.tag(ShortBox) == <shortbox>,
    $var.tag(String) == <string>,
    $var.tag(int) == <i32>);
  printf("is=%d %d %d %d %d\n",
    v_lv is LongJsonValue && v_lv is not LongJsonBool,
    v_lb is LongJsonBool && v_lb is not LongJsonValue,
    v_pv is demo__JsonValue && v_pv is not demo__JsonBool,
    v_pb is demo__JsonBool && v_pb is not demo__JsonValue,
    v_sb is ShortBox);
  printf("str=%s %s %s %s %s\n", v_lv, v_lb, v_pv, v_pb, v_sb);
  return 0;
}
