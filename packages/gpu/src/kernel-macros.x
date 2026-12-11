#include "x2c.x"
#include "meta.x"

/* Package-only lowering for a scalar, one-buffer compute kernel. */

/* Keys include the caller file, so separate units cannot reuse a helper. */
meta static Map gpu_kernel_bodies = {};
meta static Map gpu_kernel_parameters = {};

meta native String gpu_kernel_key(String name) =>
  x2c_invocation_file() + ":" + name;

meta native void gpu_kernel_fail(Var node, String message) {
  x2c_diagnostic_fail_at(node, <macro>, "gpu kernel: " + message);
}

meta native String gpu_kernel_expression(List expression, Var anchor) {
  match (expression) {
    case %(expr ? (ident (binding ? ?name))): return name;
    case %(expr ? (literal ? ?spelling)): return spelling;
    case %(expr ? (index ?base ?index)):
      return gpu_kernel_expression(base, anchor) + "[" +
             gpu_kernel_expression(index, anchor) + "]";
    case %(expr ? (op . ?base (?field))):
      return gpu_kernel_expression(base, anchor) + "." + field;
    case %(expr ? (postfix ?operator ?target)):
      if (operator == <++> || operator == <--> )
        return gpu_kernel_expression(target, anchor) +
               (operator == <++> ? "++" : "--");
    case %(expr ? (op ?operator ?left ?right)): {
      String op = operator == <+> ? "+" : operator == <-> ? "-" :
                  operator == <*> ? "*" : operator == </> ? "/" :
                  operator == <=> ? "=" : operator == <+=> ? "+=" :
                  operator == <-=> ? "-=" : operator == Symbol.new("<") ? "<" :
                  operator == Symbol.new("<=") ? "<=" :
                  operator == Symbol.new(">") ? ">" :
                  operator == Symbol.new(">=") ? ">=" :
                  operator == <==> ? "==" : operator == <!=> ? "!=" : "";
      if (!op) gpu_kernel_fail(anchor, "unsupported operator");
      String a = gpu_kernel_expression(left, anchor);
      String b = gpu_kernel_expression(right, anchor);
      int assignment = operator == <=> || operator == <+=> || operator == <-=>;
      return assignment ? a + " " + op + " " + b : "(" + a + " " + op + " " + b + ")";
    }
  }
  gpu_kernel_fail(anchor, "unsupported expression");
  return "";
}

meta native String gpu_kernel_type(Type type, Var anchor) {
  String spelling = type.repr();
  if (spelling == "(float)") return "f32";
  if (spelling == "(unsigned)" || spelling == "(\"uint32_t\")") return "u32";
  if (spelling == "(int)") return "i32";
  if (spelling == "(bool)") return "bool";
  gpu_kernel_fail(anchor, "unsupported local scalar type");
  return "";
}

meta native String gpu_kernel_for_init(List init, Var anchor) {
  match (init) {
    case %(decl ?type (bindings (op = (bind (binding ? ?name) ()) ?value))):
      return "var " + name + ": " + gpu_kernel_type(type, anchor) + " = " +
             gpu_kernel_expression(value, anchor);
  }
  gpu_kernel_fail(anchor, "unsupported loop initializer");
  return "";
}

meta native String gpu_kernel_statement(List statement, Var anchor) {
  match (statement) {
    case %(at ?line ?body): return gpu_kernel_statement(body, statement);
    case %(block *items): {
      String result = "";
      foreach (List item in items) result += gpu_kernel_statement(item, item);
      return result;
    }
    case %(declare ?type (bindings (op = (bind (binding ? ?name) ()) ?value))):
      return "  var " + name + ": " + gpu_kernel_type(type, anchor) + " = " +
             gpu_kernel_expression(value, anchor) + ";\n";
    case %(stmnt (expr (void) (call ?callee (args ?a ?b ?c)))): {
      String name = gpu_kernel_expression(callee, anchor);
      String key = gpu_kernel_key(name);
      if (!(key in gpu_kernel_bodies))
        gpu_kernel_fail(anchor, "call requires an earlier decorated kernel");
      String arguments = gpu_kernel_expression(a, anchor) + "|" +
                         gpu_kernel_expression(b, anchor) + "|" +
                         gpu_kernel_expression(c, anchor);
      if (arguments != gpu_kernel_parameters[key])
        gpu_kernel_fail(anchor, "called kernel must use matching parameter names");
      return "  {\n" + gpu_kernel_bodies[key] + "  }\n";
    }
    case %(stmnt ?expression):
      return "  " + gpu_kernel_expression(expression, anchor) + ";\n";
    case %(if ?condition ?yes ?no):
      return "  if (" + gpu_kernel_expression(condition, anchor) + ") {\n" +
             gpu_kernel_statement(yes, yes) + "  } else {\n" +
             gpu_kernel_statement(no, no) + "  }\n";
    case %(if ?condition ?yes):
      return "  if (" + gpu_kernel_expression(condition, anchor) + ") {\n" +
             gpu_kernel_statement(yes, yes) + "  }\n";
    case %(for ?init ?condition ?step ?body):
      return "  for (" + gpu_kernel_for_init(init, anchor) + "; " +
             gpu_kernel_expression(condition, anchor) + "; " +
             gpu_kernel_expression(step, anchor) + ") {\n" +
             gpu_kernel_statement(body, body) + "  }\n";
  }
  gpu_kernel_fail(anchor, "unsupported statement");
  return "";
}

meta native Type gpu_kernel_uniform_type(List function) {
  List parameters = Code.named_parameters(function);
  if (Type.return_type(Code.native_signature(function)).repr() != "(void)")
    gpu_kernel_fail(function, "kernel must return void");
  if (parameters.len() != 3 || ((List) parameters[0])[1].repr() != "(unsigned)")
    gpu_kernel_fail(function, "expected (unsigned index, Uniforms uniform, Storage values)");
  return ((List) parameters[1])[1];
}

meta native String gpu_kernel_storage(Type storage, String values, Var anchor) {
  String spelling = storage.repr();
  Type element = Type.element(storage);
  String resolved = Type.resolve(element).repr();
  String shape = "";
  if (spelling == "(* float)") shape = "array<f32>";
  if (resolved == "((\"__attribute__((vector_size(8)))\") float)")
    shape = "array<vec2f>";
  if (resolved == "((\"__attribute__((vector_size(16)))\") float)")
    shape = "array<vec4f>";
  if (element.repr() == "((dim (\"4\")) float)")
    shape = "array<array<f32, 4>>";
  if (shape) return %"@group(0) @binding(1) var<storage, read_write> $values: $shape;\n";
  if (spelling.startswith("(* \"")) {
    List fields = Type.fields(element);
    if (!fields || fields.len() > 4)
      gpu_kernel_fail(anchor, "storage struct needs one to four scalar fields");
    String result = "struct Item {\n";
    foreach (List field in fields) {
      String type = gpu_kernel_type(field[1], anchor);
      if (type == "bool") gpu_kernel_fail(anchor, "bool storage fields are unsupported");
      result += %"  $(field[0]): $type,\n";
    }
    return result + %"}\n@group(0) @binding(1) var<storage, read_write> $values: array<Item>;\n";
  }
  gpu_kernel_fail(anchor, "storage must be float, float vector, float[4], or scalar struct");
  return "";
}

meta native List gpu_kernel_local_bindings(Var form, List names) {
  if (!form.is(<list>)) return names;
  List node = form;
  match (node) {
    case %(bind (binding ?identity ?name) ?modifiers):
      return $(identity, @names);
  }
  foreach (Var child in node) names = gpu_kernel_local_bindings(child, names);
  return names;
}

meta native void gpu_kernel_check_source(
  Var form, List allowed, String storage, String uniform,
  String index, Var anchor) {
  if (!form.is(<list>)) return;
  List node = form;
  match (node) {
    case %(at ?line ?body): {
      gpu_kernel_check_source(body, allowed, storage, uniform, index, node);
      return;
    }
    case %(expr ? (ident (binding ?identity ?name))):
      if (!(identity in allowed) && !(gpu_kernel_key(name) in gpu_kernel_bodies))
        gpu_kernel_fail(anchor, "global variables are unsupported");
    case %(expr ? (index ?base ?subscript)): {
      String owner = gpu_kernel_expression(base, anchor);
      String slot = gpu_kernel_expression(subscript, anchor);
      int element = owner == storage && slot == index;
      int component = owner == storage + "[" + index + "]" &&
                      (slot == "0" || slot == "1" || slot == "2" || slot == "3");
      if (!element && !component)
        gpu_kernel_fail(anchor, "storage access must use the invocation index");
    }
    case %(expr ? (op ?operator ?target ?value)):
      if (operator == <=> || operator == <+=> || operator == <-=>) {
        String destination = gpu_kernel_expression(target, anchor);
        if (destination == index || destination == uniform ||
            destination.startswith(uniform + "."))
          gpu_kernel_fail(anchor, "invocation index and uniform are read-only");
      }
    case %(expr ? (postfix ?operator ?target)):
      if (operator == <++> || operator == <--> ) {
        String destination = gpu_kernel_expression(target, anchor);
        if (destination == index || destination == uniform ||
            destination.startswith(uniform + "."))
          gpu_kernel_fail(anchor, "invocation index and uniform are read-only");
      }
  }
  foreach (Var child in node)
    gpu_kernel_check_source(child, allowed, storage, uniform, index, anchor);
}

meta native String gpu_kernel_shader(List function) {
  Type uniform = gpu_kernel_uniform_type(function);
  List fields = Type.fields(uniform);
  if (fields.len() != 4 || ((List) fields[3])[0] != "count" ||
      ((List) fields[3])[1].repr() != "(\"uint32_t\")")
    gpu_kernel_fail(function, "uniform must have four 32-bit scalar fields ending in count");
  String shader = "struct Uniforms {\n";
  foreach (List field in fields) {
    String type = field[1].repr();
    String wgsl = type == "(float)" ? "f32" : type == "(\"uint32_t\")" ? "u32" : "";
    if (!wgsl) gpu_kernel_fail(function, "uniform field must be float or uint32_t");
    shader += %"  $(field[0]): $wgsl,\n";
  }
  String index = ((List) Code.named_parameters(function)[0])[0];
  String params = ((List) Code.named_parameters(function)[1])[0];
  String values = ((List) Code.named_parameters(function)[2])[0];
  String name = Code.name(function);
  String storage = gpu_kernel_storage(
    ((List) Code.named_parameters(function)[2])[1], values, function);
  List allowed = gpu_kernel_local_bindings(Code.body(function), %());
  foreach (List parameter in Code.named_parameters(function)) {
    List bound = Code.parameter(function, parameter[0]);
    match (bound) case %(expr ? (ident (binding ?identity ?spelling))):
      allowed = $(identity, @allowed);
  }
  gpu_kernel_check_source(Code.body(function), allowed, values, params, index, function);
  shader += %"}\n@group(0) @binding(0) var<uniform> $params: Uniforms;\n";
  shader += storage;
  shader += %"@compute @workgroup_size(64)\nfn $name(@builtin(global_invocation_id) id: vec3u) {\n";
  shader += %"  let $index = id.x;\n  if ($index >= $params.count) { return; }\n";
  foreach (List statement in Code.body(function))
    shader += gpu_kernel_statement(statement, statement);
  return shader + "}\n";
}

meta native String gpu_kernel_body(List function) {
  String body = "";
  foreach (List statement in Code.body(function))
    body += gpu_kernel_statement(statement, statement);
  return body;
}

meta native List gpu_kernel_shader_name(List function) =>
  x2c_ident(Code.name(function) + "_shader");

meta native List gpu_kernel_compute_name(List function) =>
  x2c_ident(Code.name(function) + "_compute");

meta native List gpu_kernel_dispatch_name(List function) =>
  x2c_ident(Code.name(function) + "_dispatch");

meta native List gpu_kernel_support(List function) {
  Type uniform = gpu_kernel_uniform_type(function);
  List shader_name = gpu_kernel_shader_name(function);
  List compute_name = gpu_kernel_compute_name(function);
  List dispatch_name = gpu_kernel_dispatch_name(function);
  String source = gpu_kernel_shader(function);
  String entry = Code.name(function);
  String key = gpu_kernel_key(entry);
  List named = Code.named_parameters(function);
  gpu_kernel_bodies[key] = gpu_kernel_body(function);
  gpu_kernel_parameters[key] = ((List) named[0])[0] + "|" +
    ((List) named[1])[0] + "|" + ((List) named[2])[0];
  List fields = Type.fields(uniform);
  List f0 = x2c_ident(((List) fields[0])[0]);
  List f1 = x2c_ident(((List) fields[1])[0]);
  List f2 = x2c_ident(((List) fields[2])[0]);
  List f3 = x2c_ident(((List) fields[3])[0]);
  List text = $!Unit{ const char *$shader_name(void) => $source; };
  List pipeline = $!Unit{ gpu__Compute $compute_name(gpu__Gpu gpu) =>
    gpu.compute(gpu.shader($shader_name()), $entry); };
  List dispatch = $!Unit{
    void $dispatch_name(gpu__Gpu gpu, gpu__Compute compute, gpu__GpuBuffer storage,
                        $uniform params) {
      uint32_t words[4] = { 0 };
      memcpy(&words[0], &params.$f0, 4);
      memcpy(&words[1], &params.$f1, 4);
      memcpy(&words[2], &params.$f2, 4);
      memcpy(&words[3], &params.$f3, 4);
      gpu.uniforms(words, sizeof words);
      gpu.dispatch(compute, storage, (params.count + 63) / 64);
    }
  };
  return %($text $pipeline $dispatch);
}
