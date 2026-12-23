/*  x2c-graph.x -- deterministic source-level call graph for x2c

    The tool consumes the real compiler parser but retains only compact graph
    records.  It never guesses a target for an indirect or ambiguous call.
*/

#include "frontend.x"
#include "meta-project.x"
#include "flows.x"
#include "lifetime.x"
#include "loop-allocations.x"
#include "targets.x"
#include "clones.x"
#include "args.x"
#include "datum-reader.x"

#include "graph-output.x"
#include "dataset-output.x"
#include "snapshot.x"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void _record_call(
  Compiler compiler, Map definitions, List callee, Map calls) {
  List binding;
  Symbol kind = project_callee(compiler, callee, binding);
  if (kind == <direct>)
    project_count(
      calls,
      %(direct $(project_binding_target(compiler, definitions, binding))),
      1);
  else if (kind == <automatic>)
    project_count(calls, %(indirect $(Ast.binding_spelling(binding))), 1);
  else project_count(calls, %(indirect "computed"), 1);
}

static void _collect_calls(
  Compiler compiler, Map definitions, Var value, Map calls) {
  List node;
  $ast.walk(value, node) match (node) {
    case %(function *): continue;
    case %(expr ? (call ?callee (args *))):
      _record_call(compiler, definitions, callee, calls);
  }
}

static List _call_records(Map calls) {
  Array records = [];
  foreach (Var (key, count), calls) {
    List call = key;
    match (call) {
      case %(direct ?target):
        records.push(%(call direct $target $(count.int())));
      case %(indirect ?name):
        records.push(%(call indirect $name $(count.int())));
    }
  }
  records.sort();
  return records.list_free();
}

static String _source_function_name(Compiler compiler, List binding) {
  Var stored;
  if (compiler.semantic_binding_facts().try_get(%(method $binding), stored)) {
    List method = stored;
    match (method)
      case %((!is ?owner type string) (!is ?member type string)):
        return %"$owner.$member";
  }
  String name = compiler.source_binding_name(binding);
  return name ? compiler.unprefixed(name) : "<generated>";
}

static List _analyze_unit(Compiler compiler, List ast, String path) {
  Map definitions = project_function_targets(compiler, ast, path);
  Map members = project_member_files(compiler);
  Array functions = [];
  Map top_level_calls = {};
  int source_order = 0;
  foreach (List node, ast) {
    match (node) {
      case %(function ?type
             (bind (!set ?binding (binding ?identity ?)) ?)
             ?body): {
        Map calls = {};
        _collect_calls(compiler, definitions, body, calls);
        String name = compiler.emitted_binding_name(binding);
        String source_name = _source_function_name(compiler, binding);
        Symbol visibility = project_visibility(compiler, type, binding);
        String file =
          project_definition_file(compiler, members, path, node);
        source_order++;
        functions.push(
          %(function $identity $name $visibility
            (source $source_name $source_order $file
                    $(project_origin(compiler, binding)))
            (calls @(_call_records(calls)))));
        continue;
      }
    }
    _collect_calls(compiler, definitions, node, top_level_calls);
  }
  if (top_level_calls.len())
    functions.push(
      %(function 0 "<top-level>" static
        (source "<top-level>" 0 $path source)
        (calls @(_call_records(top_level_calls)))));
  functions.sort();
  return functions.list_free();
}

static int _field_access_matches(
  List node, String receiver_name, String field_name) {
  match (node)
    case %(op (!or (!quote .) (!quote ->)) (expr ?type ?) (?member)):
      return type is <list> && member is <string> &&
             List.equal(type, $(receiver_name)) &&
             member.str() == field_name;
  return 0;
}

static List _walk_stable_root(Var value, Var type) {
  if (value is not <list>) return NULL;
  List node = value;
  match (node) {
    case %(ident (!set ?binding (binding ? ?))):
      return type.is_void() ? NULL : %(root $binding $type (path));
    case %(expr ?argument_type ?inner): {
      Var root_type = type.is_void() ? argument_type : type;
      return _walk_stable_root(inner, root_type);
    }
    case %(parens ?inner): return _walk_stable_root(inner, type);
    case %(at ? ?inner): return _walk_stable_root(inner, type);
    case %(op ?operator ?receiver (?member)): {
      if ((operator != <.> && operator != <"->">) ||
          member is not <string>)
        return NULL;
      List root = _walk_stable_root(receiver, type);
      match (root)
        case %(root ?binding ?root_type (path *path)):
          return %(
            root $binding $root_type
            (path @path (member $operator $member))
          );
    }
  }
  return NULL;
}

static String _walk_root_spelling(String root, List path) {
  Array parts = [];
  parts.push(root);
  foreach (List step, path)
    match (step)
      case %(member ? ?name): {
        parts.push(".");
        parts.push(name);
      }
  return "".join(parts.list_free());
}

static int _walk_candidate_type(Var type) {
  if (type is not <list>) return 0;
  List value = type;
  return List.equal(value, %("Array")) ||
         List.equal(value, %("Ast")) ||
         List.equal(value, %("List")) ||
         List.equal(value, %("Map")) ||
         List.equal(value, %("Type")) ||
         List.equal(value, %("Var"));
}

/* One function's tail-call walk: its own binding and the self-call
   counts, cleanup blockers, and sites the walk finds. */
typedef struct TailWalk TailWalk;
static struct TailWalk {
  Compiler compiler;
  List self;
  String path;
  Map counts, blockers;
  Array sites;
};

static void _collect_tail_calls(
  TailWalk &walk, Var value, int origin, int tail) {
  if (value is not <list>) return;
  List node = value;
  match (node) {
    case %(function *): return;
    case %(at ?next_origin ?inner): {
      _collect_tail_calls(walk, inner, next_origin.integer(), tail);
      return;
    }
    case %(return ? ?expression): {
      _collect_tail_calls(walk, expression, origin, 1);
      return;
    }
    case %(expr ? ?inner): {
      _collect_tail_calls(walk, inner, origin, tail);
      return;
    }
    case %(parens ?inner): {
      _collect_tail_calls(walk, inner, origin, tail);
      return;
    }
    case %(op (!quote ?) ?condition ?ontrue ?onfalse): {
      _collect_tail_calls(walk, condition, origin, 0);
      foreach (Var arm, $(ontrue, onfalse))
        _collect_tail_calls(walk, arm, origin, tail);
      return;
    }
    case %(defer *): walk.blockers[<cleanup>] = 1;
    case %(try *): walk.blockers[<cleanup>] = 1;
    case %(call
           (expr ?
             (ident (!set ?callee (binding ? ?))))
           (args *)): {
      if (List.equal(callee, walk.self)) {
        Symbol kind = tail ? <tail> : <non-tail>;
        project_count(walk.counts, %(kind $kind), 1);
        walk.sites.push(
          %(site $kind
            $(project_location(walk.compiler, walk.path, origin))));
      }
    }
  }
  foreach (Var child, node) _collect_tail_calls(walk, child, origin, 0);
}

static List _analyze_tail_unit(Compiler compiler, List ast, String path) {
  Array functions = [];
  foreach (List node, ast)
    match (node)
      case %(function ?type
             (bind (!set ?binding (binding ? ?)) ?)
             ?body): {
        TailWalk walk = {
          .compiler = compiler, .self = binding, .path = path,
          .counts = {}, .blockers = {}, .sites = []
        };
        _collect_tail_calls(walk, body, 0, 0);
        int tail = walk.counts.getdefault(%(kind tail), 0).int();
        int non_tail = walk.counts.getdefault(%(kind non-tail), 0).int();
        if (!tail) continue;
        Array blocker_rows = [];
        foreach (Var (blocker, present), walk.blockers)
          blocker_rows.push(blocker);
        blocker_rows.sort();
        walk.sites.sort();
        functions.push(
          %(function $(compiler.emitted_binding_name(binding))
            $(project_visibility(compiler, type, binding))
            (calls (tail $tail) (non-tail $non_tail))
            (blockers @(blocker_rows.list_free()))
            (sites @(walk.sites.list_free()))));
      }
  functions.sort();
  return functions.list_free();
}

static List _walk_argument_root(Var argument) {
  List root = _walk_stable_root(argument, void);
  match (root)
    case %(root (binding ?identity ?spelling) ?type (path *path)):
      return %(
        root $identity $spelling $type (path @path)
        $(_walk_root_spelling(spelling.str(), path))
      );
  return NULL;
}

static void _collect_walk_calls(
  Compiler compiler, Var value, String path, int origin, Map definitions,
  Array calls) {
  if (value is not <list>) return;
  List node = value;
  match (node) {
    case %(function *): return;
    case %(at ?next_origin ?inner): {
      _collect_walk_calls(
        compiler, inner, path, next_origin.integer(), definitions, calls);
      return;
    }
    case %(expr ?
           (call
             (expr ?
               (ident
                 (!set ?callee (binding ? ?))))
             (args *arguments))): {
      Array direct_arguments = [];
      int position = 0;
      foreach (Var argument, arguments) {
        List root = _walk_argument_root(argument);
        if (root) direct_arguments.push(%(argument $position $root));
        position++;
      }
      List target = project_binding_target(compiler, definitions, callee);
      calls.push(
        %(call $target $(compiler.emitted_binding_name(callee))
          $(project_location(compiler, path, origin))
          (arguments @(direct_arguments.list_free()))));
    }
    /* foreach over a List copies the collection into this local before its
       cursor loop, so the copy's initializer is the walked value. */
    case %(op = (bind (!set ?binding (binding ? ?)) ?) ?collection): {
      List root = _walk_argument_root(collection);
      if (root &&
          %(foreach-object $binding) in compiler.semantic_binding_facts())
        calls.push(
          %(foreach $(project_location(compiler, path, origin)) $root));
    }
  }
  foreach (Var child, node)
    _collect_walk_calls(
      compiler, child, path, origin, definitions, calls);
}

static int _walk_root_parameter(List root, Map parameters) {
  match (root)
    case %(root ?binding ? ? (path *) ?): {
      Var position;
      if (parameters.try_get(binding, position)) return position.integer();
    }
  return -1;
}

static void _walk_mark_root(
  List root, List location, Map parameters, Map direct) {
  int position = _walk_root_parameter(root, parameters);
  if (position < 0) return;
  match (root)
    case %(root ? ? ?type (path *path) ?display):
      if (type is <list> && List.equal(type, %("List")))
        direct[%(
          walk $position $type (path @path) $display linear $location
        )] = 1;
}

static int _walk_has_exit(Var value) {
  List node;
  $ast.walk(value, node) match (node) {
    case %(function *): continue;
    case %((!or return break goto) *): return 1;
  }
  return 0;
}

static int _walk_loop_has_exit(Var value) {
  List node;
  $ast.walk(value, node) match (node) {
    case %(function *): continue;
    case %((!or while for) *parts):
      if (_walk_has_exit(parts.last())) return 1;
  }
  return 0;
}

static List _walk_direct_parameters(
  Var body, List self, List parameter_records, List calls) {
  Map parameters = {}, direct = {};
  foreach (List parameter, parameter_records)
    match (parameter)
      case %(parameter ?position ?binding ? ?):
        parameters[binding] = position;

  int recursive = 0;
  List recursive_location = %(location "" 0 0);
  foreach (List call, calls)
    match (call)
      case %(call ?target ? (!set ?location (location ? ? ?)) *):
        if (List.equal(target, self)) {
          recursive = 1;
          recursive_location = location;
        }

  if (recursive)
    foreach (List parameter, parameter_records)
      match (parameter)
        case %(parameter ?position ? ?type ?spelling):
          if (_walk_candidate_type(type))
            direct[%(
              walk $position $type (path) $spelling recursive
              $recursive_location
            )] = 1;

  if (!_walk_loop_has_exit(body))
    foreach (List call, calls)
      match (call)
        case %(foreach ?location ?root):
          _walk_mark_root(root, location, parameters, direct);

  match (self)
    case %(target ? "List_len"):
      foreach (List parameter, parameter_records)
        match (parameter)
          case %(parameter 0 ? ?type ?spelling):
            direct[%(
              walk 0 $type (path) $spelling linear
              (location "" 0 0)
            )] = 1;
  Array summaries = [];
  foreach (Var (summary, present), direct) summaries.push(summary);
  summaries.sort();
  return summaries.list_free();
}

static List _analyze_walk_unit(Compiler compiler, List ast, String path) {
  Map definitions = project_function_targets(compiler, ast, path);
  Array functions = [];
  foreach (List node, ast)
    match (node)
      case %(function ?type
             (bind (!set ?binding (binding ? ?)) ?modifiers)
             ?body): {
        List target = definitions[binding];
        Array parameter_records = [];
        foreach (List parameter, project_parameters(modifiers))
          match (parameter)
            case %(parameter ?position (binding ?identity ?spelling)
                   ?parameter_type):
              parameter_records.push(
                %(parameter $position $identity $parameter_type $spelling));
        List parameter_list = parameter_records.list_free();
        Array calls = [];
        _collect_walk_calls(
          compiler, body, path, 0, definitions, calls);
        calls.sort();
        List call_list = calls.list_free();
        Symbol visibility = project_visibility(compiler, type, binding);
        functions.push(
          %(function $target $(compiler.emitted_binding_name(binding))
            $visibility (parameters @parameter_list) (calls @call_list)
            (direct
              @(_walk_direct_parameters(
                body, target, parameter_list, call_list)))));
      }
  functions.sort();
  return functions.list_free();
}

static List _walk_call_argument(List arguments, int position) {
  foreach (List argument, arguments)
    match (argument)
      case %(argument ?argument_position ?root):
        if (argument_position.integer() == position) return root;
  return NULL;
}

static List _walk_candidates(List functions) {
  Map publics = {}, walked = {};
  foreach (List function, functions)
    match (function)
      case %(
        function (!set ?target (target ? ?)) ? public
        (parameters *) (calls *) (direct *)
      ):
        project_add_public(publics, target);

  foreach (List function, functions)
    match (function)
      case %(
        function ?target ? ? (parameters *) (calls *)
        (direct *summaries)
      ):
        foreach (List summary, summaries)
          match (summary)
            case %(
              walk ?position ?type ?path ?display ?kind
              (location ? ? ?)
            ):
              project_add_unique(
                walked, target,
                %(walk $position $type $path $display $kind));

  int changed;
  do {
    changed = 0;
    foreach (List function, functions)
      match (function)
        case %(
          function ?caller ? ? (parameters *parameters)
          (calls *calls) (direct *)
        ): {
          Map parameter_map = {};
          foreach (List parameter, parameters)
            match (parameter)
              case %(parameter ?position ?binding ? ?):
                parameter_map[binding] = position;
          foreach (List call, calls)
            match (call)
              case %(
                call ?raw_target ? (location ? ? ?)
                (arguments *arguments)
              ): {
                List target = resolve_project_target(raw_target, publics);
                if (!target || !walked.contains(target)) continue;
                foreach (List summary, walked[target].list()) {
                  int position = -1;
                  Var type = void;
                  List path = NULL;
                  match (summary)
                    case %(
                      walk ?next_position ?next_type
                      (path *next_path) ? linear
                    ): {
                      position = next_position.integer();
                      type = next_type;
                      path = next_path;
                    }
                  if (position < 0 || path) continue;
                  List root = _walk_call_argument(
                    arguments, position);
                  if (!root) continue;
                  int caller_position = _walk_root_parameter(
                    root, parameter_map);
                  match (root)
                    case %(root ? ? ?root_type (path *root_path) ?display):
                      if (caller_position >= 0 && !root_path &&
                          Var.equal(type, root_type))
                        changed |= project_add_unique(
                          walked, caller,
                          %(
                            walk $caller_position $type
                            (path) $display linear
                          )
                        );
                }
              }
        }
  } while (changed);

  Map groups = {};
  foreach (List function, functions)
    match (function)
      case %(
        function (!set ?caller (target ?path ?))
        ?caller_name ?visibility (parameters *parameters)
        (calls *calls) (direct *direct)
      ): {
        foreach (List summary, direct)
          match (summary)
            case %(
              walk ?position ?type ?root_path ?display linear
              (!set ?location (location ? ? ?))
            ): {
              foreach (List parameter, parameters)
                match (parameter)
                  case %(
                    parameter ?parameter_position ?binding ? ?spelling
                  ):
                    if (position == parameter_position) {
                      List key = %(
                        group $caller $path $caller_name $visibility
                        $binding $spelling $type $root_path $display
                      );
                      groups[key] = cons(
                        %(site "<inline>" $location),
                        groups.getdefault(key, NULL));
                    }
            }
        foreach (List call, calls)
          match (call)
            case %(
              call ?raw_target ?callee_name
              (!set ?location (location ? ? ?))
              (arguments *arguments)
            ): {
              List target = resolve_project_target(raw_target, publics);
              Map matched_groups = {};
              if (target && !List.equal(target, caller) &&
                  target in walked)
                foreach (List summary, walked[target].list()) {
                  int position = -1;
                  Var terminal_type = void;
                  List suffix = NULL;
                  match (summary)
                    case %(
                      walk ?next_position ?type
                      (path *next_suffix) ? ?
                    ): {
                      position = next_position.integer();
                      terminal_type = type;
                      suffix = next_suffix;
                    }
                  if (position < 0) continue;
                  List root = _walk_call_argument(
                    arguments, position);
                  match (root)
                    case %(
                      root ?argument_identity ?spelling ?
                      (path *prefix) ?
                    ): {
                      Array path_parts = [];
                      foreach (Var step, prefix) path_parts.push(step);
                      foreach (Var step, suffix) path_parts.push(step);
                      List combined = path_parts.list_free();
                      String display = _walk_root_spelling(
                        spelling.str(), combined);
                      List key = %(
                        group $caller $path $caller_name $visibility
                        $argument_identity $spelling $terminal_type
                        (path @combined) $display
                      );
                      if (key in matched_groups) continue;
                      matched_groups[key] = 1;
                      groups[key] = cons(
                        %(site $callee_name $location),
                        groups.getdefault(key, NULL));
                    }
                }
            }
      }

  Map by_unit = {};
  foreach (Var (key_value, sites_value), groups) {
    List sites = sites_value;
    if (!sites.cdr()) continue;
    Map seen_walkers = {};
    Array sorted_walkers = [], sorted_sites = [];
    foreach (List site, sites) {
      sorted_sites.push(site);
      match (site)
        case %(site (!set ?walker) (location ? ? ?)):
          if (!seen_walkers.contains(walker)) {
            seen_walkers[walker] = 1;
            sorted_walkers.push(walker);
          }
    }
    sorted_walkers.sort();
    sorted_sites.sort();
    List key = key_value;
    match (key)
      case %(
        group ? ?path ?caller_name ?visibility
        ? ? ?type ? ?display
      ): {
        by_unit[path] = cons(
          %(candidate $caller_name $visibility
            (argument $type $display)
            (walkers @(sorted_walkers.list_free()))
            (sites @(sorted_sites.list_free()))),
          by_unit.getdefault(path, NULL));
      }
  }
  Array units = [];
  foreach (Var (path, values), by_unit) {
    Array candidates = [];
    foreach (List candidate, values.list()) candidates.push(candidate);
    candidates.sort();
    units.push(
      %(unit $path (candidates @(candidates.list_free()))));
  }
  units.sort();
  return %(walks (units @(units.list_free())));
}

static String _site_direct_callee(Compiler compiler, List callee) {
  List binding;
  return project_callee(compiler, callee, binding) == <direct>
       ? compiler.emitted_binding_name(binding) : NULL;
}

static List _site_value_summary(
  Compiler compiler, Var value, Map parameters, Map prior_writes) {
  Var peeled = project_peel(value);
  if (peeled is not <list>) return %(form);
  List node = peeled;
  if (!node) return %(form);
  match (node) {
    case %(ident (!set ?binding (binding ? ?spelling))): {
      if (binding in parameters) return %(parameter $spelling);
      if (binding in prior_writes) {
        Array writes = [];
        foreach (List write, prior_writes[binding].list())
          writes.push(write);
        writes.sort();
        return %(
          local $spelling (prior-writes @(writes.list_free()))
        );
      }
      if (project_automatic(compiler, binding)) return %(local $spelling);
      return %(global $(compiler.emitted_binding_name(binding)));
    }
    case %(op (!or (!quote .) (!quote ->)) (expr ?type ?) (?member)):
      return %(field $type $member);
    case %(call ?callee (args *)): {
      String name = _site_direct_callee(compiler, callee);
      return name ? %(call $name) : %(call computed);
    }
    case %((!or index getindex) ?target ?):
      return %(
        index $(_site_value_summary(
          compiler, target, parameters, prior_writes))
      );
    case %(literal ? ?spelling *): return %(literal $spelling);
    case %(cons *): return %(list);
    case %(map *): return %(map);
    case %(array *): return %(array);
    case %(cast ? ?inner):
      return %(
        cast $(_site_value_summary(
          compiler, inner, parameters, prior_writes))
      );
    case %(op ?operator *): return %(operator $operator);
    case %(cache ?): return %(constant);
  }
  Var tag = node.car();
  return tag is <symbol> ? %(form $(tag.symbol())) : %(form);
}

static List _site_argument_summary(
  Compiler compiler, Var argument, Map parameters, Map prior_writes) {
  match (argument)
    case %(expr ?type ?): {
      List summary = _site_value_summary(
        compiler, argument, parameters, prior_writes);
      if (type is <list> && List.equal(type, %("List")) &&
          List.equal(summary, %(constant)))
        summary = %(list);
      return %(
        argument $type $summary
      );
    }
  return %(
    argument ()
    $(_site_value_summary(compiler, argument, parameters, prior_writes))
  );
}

static Map _site_parameters(List modifiers) {
  Map parameters = {};
  foreach (List parameter, project_parameters(modifiers))
    match (parameter)
      case %(parameter ? ?binding ?): parameters[binding] = 1;
  return parameters;
}

/* One function's or the file scope's call-site walk: the caller, its
   parameters, the local writes seen so far, and the sites found. */
typedef struct SiteWalk SiteWalk;
static struct SiteWalk {
  Compiler compiler;
  String path, caller, wanted;
  Symbol visibility;
  Map parameters, prior_writes, sites;
};

static void _collect_sites(SiteWalk &walk, Var value) {
  if (value is not <list>) return;
  List node = value;
  match (node) {
    case %(function *): return;
    case %(op = (bind (!set ?binding (binding ? ?)) ?) ?right): {
      _collect_sites(walk, right);
      project_add_unique(
        walk.prior_writes, binding,
        _site_value_summary(walk.compiler, right, {}, {}));
      return;
    }
    case %(op ?operator ?left *right):
      if (operator is <symbol> &&
          Symbol.changes_left_operand(operator)) {
        _collect_sites(walk, left);
        foreach (Var child, right) _collect_sites(walk, child);
        List binding = project_direct_binding(left);
        if (binding) {
          List summary =
            operator == <=> && right
            ? _site_value_summary(walk.compiler, right.car(), {}, {})
            : %(operator $operator);
          project_add_unique(walk.prior_writes, binding, summary);
        }
        return;
      }
    case %(postfix ?operator ?target): {
      _collect_sites(walk, target);
      List binding = project_direct_binding(target);
      if (binding)
        project_add_unique(walk.prior_writes, binding, %(operator $operator));
      return;
    }
    case %(expr ? (call ?callee (args *arguments))): {
      String name = _site_direct_callee(walk.compiler, callee);
      if (name == walk.wanted) {
        Array summaries = [];
        foreach (Var argument, arguments)
          summaries.push(
            _site_argument_summary(
              walk.compiler, argument, walk.parameters, walk.prior_writes));
        project_count(
          walk.sites,
          %(
            call $(walk.path) $(walk.caller) $(walk.visibility)
            (args @(summaries.list_free()))
          ),
          1
        );
      }
    }
  }
  foreach (Var child, node) _collect_sites(walk, child);
}

static List _site_records(Map sites) {
  Array records = [];
  foreach (Var (key, count), sites) {
    List call = key;
    match (call)
      case %(call ?path ?caller ?visibility (args *arguments)):
        records.push(
          %(call $path $caller $visibility $(count.int())
            (args @arguments)));
  }
  records.sort();
  return records.list_free();
}

static List _analyze_sites_unit(
  Compiler compiler, List ast, String path, String wanted) {
  SiteWalk top = {
    .compiler = compiler, .path = path, .caller = "<top-level>",
    .wanted = wanted, .visibility = <static>, .parameters = {},
    .prior_writes = {}, .sites = {}
  };
  foreach (List node, ast) {
    match (node)
      case %(function ?type
             (bind (!set ?binding (binding ? ?)) ?modifiers)
             ?body): {
        SiteWalk walk = top;
        walk.caller = compiler.emitted_binding_name(binding);
        walk.visibility = project_visibility(compiler, type, binding);
        walk.parameters = _site_parameters(modifiers);
        walk.prior_writes = {};
        _collect_sites(walk, body);
        continue;
      }
    _collect_sites(top, node);
  }
  return _site_records(top.sites);
}

static int _field_whole_target(
  Var value, String receiver_name, String field_name) {
  Var node = project_peel(value);
  return node is <list> &&
         _field_access_matches(node, receiver_name, field_name);
}

/* One function's or the file scope's walk for one receiver field. */
typedef struct FieldWalk FieldWalk;
static struct FieldWalk {
  Compiler compiler;
  String path, caller, receiver_name, field_name;
  Symbol visibility;
  Map parameters, sites;
};

static void _collect_field_sites(
  FieldWalk &walk, Var value, Symbol access, Var replacement, int origin) {
  if (value is not <list>) return;
  List node = value;
  if (_field_access_matches(node, walk.receiver_name, walk.field_name)) {
    List detail;
    if (access == <replace>) {
      Var type = project_expression_type(replacement);
      List summary = _site_value_summary(
        walk.compiler, replacement, walk.parameters, {});
      detail = %(access replace (value $type $summary));
    }
    else detail = %(access $access);
    project_count(
      walk.sites,
      %(
        site $(walk.path) $(walk.caller) $(walk.visibility)
        $(project_location(walk.compiler, walk.path, origin))
        $detail
      ),
      1
    );
    return;
  }
  match (node) {
    case %(at ?next_origin ?inner): {
      _collect_field_sites(
        walk, inner, access, replacement, next_origin.integer());
      return;
    }
    case %(expr ? ?inner): {
      _collect_field_sites(walk, inner, access, replacement, origin);
      return;
    }
    case %(parens ?inner): {
      _collect_field_sites(walk, inner, access, replacement, origin);
      return;
    }
    case %(op = ?left ?right): {
      Symbol left_access = _field_whole_target(
        left, walk.receiver_name, walk.field_name) ? <replace> : <mutate>;
      _collect_field_sites(walk, left, left_access, right, origin);
      _collect_field_sites(walk, right, <read>, void, origin);
      return;
    }
    case %(op ?operator ?left *right):
      if (operator is <symbol> &&
          Symbol.changes_left_operand(operator)) {
        _collect_field_sites(walk, left, <mutate>, void, origin);
        foreach (Var child, right)
          _collect_field_sites(walk, child, <read>, void, origin);
        return;
      }
    case %(postfix ? ?target): {
      _collect_field_sites(walk, target, <mutate>, void, origin);
      return;
    }
    case %((!or vcompound vpostfix) ?target *rest): {
      _collect_field_sites(walk, target, <mutate>, void, origin);
      foreach (Var child, rest)
        _collect_field_sites(walk, child, <read>, void, origin);
      return;
    }
    case %((!or index getindex) ?target ?selector): {
      _collect_field_sites(
        walk, target, access == <read> ? <read> : <mutate>, void, origin);
      _collect_field_sites(walk, selector, <read>, void, origin);
      return;
    }
    case %(function *): return;
  }
  foreach (Var child, node)
    _collect_field_sites(walk, child, access, replacement, origin);
}

static List _field_site_records(Map sites) {
  Array records = [];
  foreach (Var (key, count), sites) {
    List site = key;
    match (site)
      case %(site ?path ?caller ?visibility ?location ?access):
        records.push(
          %(site $path $caller $visibility $location $access
            (count $(count.int()))));
  }
  records.sort();
  return records.list_free();
}

static List _analyze_field_sites_unit(
  Compiler compiler, List ast, String path, String receiver_name,
  String field_name) {
  FieldWalk top = {
    .compiler = compiler, .path = path, .caller = "<top-level>",
    .receiver_name = receiver_name, .field_name = field_name,
    .visibility = <static>, .parameters = {}, .sites = {}
  };
  foreach (List node, ast) {
    match (node)
      case %(function ?type
             (bind (!set ?binding (binding ? ?)) ?modifiers)
             ?body): {
        FieldWalk walk = top;
        walk.caller = compiler.emitted_binding_name(binding);
        walk.visibility = project_visibility(compiler, type, binding);
        walk.parameters = _site_parameters(modifiers);
        _collect_field_sites(walk, body, <read>, void, 0);
        continue;
      }
    _collect_field_sites(top, node, <read>, void, 0);
  }
  return _field_site_records(top.sites);
}

static List _field_functions_from_sites(List sites) {
  Map reads = {}, lvalues = {};
  foreach (List site, sites)
    match (site)
      case %(site ? ?caller ?visibility ? ?access (count ?count)):
        if (caller != "<top-level>") {
          List key = %(function $caller $visibility);
          match (access) {
            case %(access read): project_count(reads, key, count.integer());
            case %(access *): project_count(lvalues, key, count.integer());
          }
        }
  Map functions = {};
  foreach (Var (key, count), reads) functions[key] = count;
  foreach (Var (key, count), lvalues)
    if (!functions.contains(key)) functions[key] = 0;
  Array records = [];
  foreach (Var (key_value, read_count), functions) {
    List key = key_value;
    match (key)
      case %(function ?caller ?visibility): {
        int reads_count = read_count.int();
        int lvalue_count = lvalues.getdefault(key, 0).int();
        records.push(
          %(function $caller $visibility
            (reads $reads_count) (lvalues $lvalue_count)));
      }
  }
  records.sort();
  return records.list_free();
}

static String _canonical_input(String input) {
  char path[PATH_MAX];
  return realpath(input, path) ? String.new(path) : input;
}

static String _display_input(String input) {
  String path = _canonical_input(input);
  /* Environment setup supplies the resolved absolute home spelling. */
  String root = x2c_get_root();
  int length = strlen(root);
  return path.startswith(root) && path[length] == '/'
       ? String.new(path + length + 1) : path;
}

static void _preprocessor_errors(String text) {
  Stderr.printf("%s", text);
}

/* Parses each input, keeps the records analyze returns for it past the
   unit's context, closes the unit, and sorts the records. analyze receives
   the parsed unit, its input, and its display path, and returns a List of
   records. Returns 0 after reporting an input that does not parse. */
static int _analyze_inputs(
  Frontend frontend, Array inputs, Func analyze, List &records) {
  Array found = [];
  foreach (String input, inputs) {
    ParsedUnit parsed;
    if (!frontend.open_reporting(input, parsed)) return 0;
    String path = parsed.compiler.display_path(input);
    List unit_records = parsed.context.export(
      analyze((void *) &parsed, input, path));
    parsed.close();
    foreach (List record, unit_records) found.push(record);
  }
  found.sort();
  records = found.list_free();
  return 1;
}

static List _parse_units(Frontend frontend, Array inputs, Map subtrees) {
  List units;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) using &subtrees => {
      Symbol subtree = subtrees ? subtrees[input].symbol() : <none>;
      return %((
        unit $path $subtree $(parsed.source_lines)
        (functions @(_analyze_unit(parsed.compiler, parsed.ast, path)))
      ));
    },
    units)) return NULL;
  return units;
}

static List _parse_field_units(
  Frontend frontend, Array inputs, String receiver_name, String field_name) {
  List units;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) => {
      List functions = _field_functions_from_sites(
        _analyze_field_sites_unit(
          parsed.compiler, parsed.ast, path, receiver_name, field_name));
      return functions ? %((unit $path (functions @functions))) : NULL;
    },
    units)) return NULL;
  return %(field $receiver_name $field_name (units @units));
}

static List _parse_field_sites(
  Frontend frontend, Array inputs, String receiver_name, String field_name) {
  List sites;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) =>
      _analyze_field_sites_unit(
        parsed.compiler, parsed.ast, path, receiver_name, field_name),
    sites)) return NULL;
  return %(field-sites $receiver_name $field_name (sites @sites));
}

static List _parse_sites(Frontend frontend, Array inputs, String wanted) {
  List calls;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) =>
      _analyze_sites_unit(parsed.compiler, parsed.ast, path, wanted),
    calls)) return NULL;
  return %(sites $wanted (calls @calls));
}

static List _parse_walk_units(Frontend frontend, Array inputs) {
  List functions;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) =>
      _analyze_walk_unit(parsed.compiler, parsed.ast, path),
    functions)) return NULL;
  return _walk_candidates(functions);
}

static List _parse_flow_units(
  Frontend frontend, Array inputs, String producer, String consumer) {
  List functions;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) =>
      _x2c_flow_analyze_unit(parsed.compiler, parsed.ast, path),
    functions)) return NULL;
  return _x2c_flow_finish(functions, producer, consumer);
}

static List _parse_tail_units(Frontend frontend, Array inputs) {
  List units;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) => {
      List functions = _analyze_tail_unit(parsed.compiler, parsed.ast, path);
      return functions ? %((unit $path (functions @functions))) : NULL;
    },
    units)) return NULL;
  return %(tail-calls (units @units));
}

static List _parse_loop_allocation_units(
  Frontend frontend, Array inputs, int limit) {
  List units;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) =>
      $(LoopAllocations.analyze_unit(parsed.compiler, parsed.ast, path)),
    units)) return NULL;
  return LoopAllocations.finish(units, limit);
}

static List _parse_lifetime_units(
  Frontend frontend, Array inputs, String allocation_returns) {
  List units;
  if (!_analyze_inputs(
    frontend, inputs,
    %!(ParsedUnit *parsed, String input, String path) => $(
      Lifetime.analyze_unit(
        parsed.compiler, parsed.ast, path,
        project_function_targets(parsed.compiler, parsed.ast, path))
    ),
    units)) return NULL;
  return allocation_returns
       ? Lifetime.allocation_returns(units, allocation_returns)
       : Lifetime.finish(units);
}

static void _index_public_functions(List units, Map public_functions) {
  foreach (List unit, units)
    match (unit)
      case %(unit ?path ? ? (functions *functions)):
        foreach (List function, functions)
          match (function)
            case %(function ? ?name public ? (calls *)):
              project_add_public(public_functions, %(target $path $name));
}

static void _resolve_call(List raw, Map publics, Map resolved) {
  match (raw) {
    case %(call indirect ?name ?count):
      project_count(resolved, %(indirect $name), count);
    case %(call direct ?callee ?count): {
      List target = resolve_project_target(callee, publics);
      if (target) project_count(resolved, %(direct @(target.cdr())), count);
      else project_count(resolved, %(external $(callee.list().cadr())), count);
    }
  }
}

static List _resolved_calls(Map calls) {
  Array rows = [];
  foreach (Var (key, count), calls) {
    List call = key;
    match (call) {
      case %(direct ?path ?name):
        rows.push(%(call direct $path $name $(count.int())));
      case %(external ?name):
        rows.push(%(call external $name $(count.int())));
      case %(indirect ?name):
        rows.push(%(call indirect $name $(count.int())));
    }
  }
  rows.sort();
  return rows.list_free();
}

static void _resolved_unresolved_counts(
  Map resolved, int &external_calls, int &indirect_calls) {
  external_calls = indirect_calls = 0;
  foreach (Var (key, count), resolved) {
    List call = key;
    match (call) {
      case %(external ?): external_calls += count.int();
      case %(indirect ?): indirect_calls += count.int();
    }
  }
}

static List _resolve_graph(List units, Map attributes) {
  Map publics = {};
  _index_public_functions(units, publics);
  Array output_units = [];
  foreach (List unit, units) {
    match (unit)
      case %(unit ?path ?subtree ?source_lines (functions *functions)): {
        Array output_functions = [];
        foreach (List function, functions)
          match (function)
            case %(
              function ? ?name ?visibility
              (source ?source_name ?source_order ?file ?origin)
              (calls *calls)
            ): {
              Map resolved = {};
              foreach (List call, calls)
                _resolve_call(call, publics, resolved);
              if ((void *) attributes != NULL) {
                int external_calls, indirect_calls;
                _resolved_unresolved_counts(
                  resolved, external_calls, indirect_calls);
                attributes[%(target $path $name)] = %(
                  node $subtree $source_lines $source_order $source_name
                  $file $origin $external_calls $indirect_calls
                );
              }
              output_functions.push(
                %(function $name $visibility
                  (calls @(_resolved_calls(resolved)))));
            }
        output_functions.sort();
        output_units.push(
          %(unit $path (functions @(output_functions.list_free()))));
      }
  }
  output_units.sort();
  return %(graph @(output_units.list_free()));
}

$set.of(StringSet, String);

static int _reachable(
  String from, String target, Map adjacency, StringSet seen) {
  if (from == target) return 1;
  if (!seen.insert(from)) return 0;
  List next = adjacency.getdefault(from, NULL);
  foreach (String path, next)
    if (_reachable(path, target, adjacency, seen)) return 1;
  return 0;
}

static List _dependency_cycles(Array paths, Map adjacency) {
  Scope.open_arena();
  defer Scope.close();
  StringSet assigned = StringSet.new(), seen = StringSet.new();
  Array cycles = [];
  foreach (String path, paths) {
    if (path in assigned) continue;
    Array component = [];
    foreach (String candidate, paths) {
      if (candidate in assigned) continue;
      seen.clear();
      if (!_reachable(path, candidate, adjacency, seen)) continue;
      seen.clear();
      if (_reachable(candidate, path, adjacency, seen))
        component.push(candidate);
    }
    if (component.len() > 1) {
      component.sort();
      List members = component.list_free();
      foreach (String member, members) assigned.insert(member);
      cycles.push(%(cycle @members));
    }
  }
  cycles.sort();
  return cycles.list_free();
}

/* Each resolved direct call in `graph`, in graph order, as
   `(call PATH CALLER VISIBILITY TARGET CALLEE COUNT)`: the caller's unit,
   name, and visibility, then the callee's unit and name. */
static List _direct_calls(List graph) {
  Array rows = [];
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)):
            foreach (List function, functions)
              match (function)
                case %(function ?caller ?visibility (calls *calls)):
                  foreach (List call, calls)
                    match (call)
                      case %(call direct ?target ?callee ?count):
                        rows.push(
                          %(call $path $caller $visibility
                            $target $callee $count));
  return rows.list_free();
}

static List _digest(List graph) {
  Array units = [], paths = [];
  Map adjacency = {};
  int function_count = 0, direct_count = 0;
  int external_count = 0, indirect_count = 0;
  match (graph)
    case %(graph *graph_units):
      foreach (List unit, graph_units)
        match (unit)
          case %(unit ?path (functions *functions)): {
            paths.push(path);
            int public_count = 0, module_count = 0, static_count = 0;
            int internal_count = 0;
            int unit_external = 0, unit_indirect = 0;
            Map dependencies = {};
            foreach (List function, functions) {
              function_count++;
              match (function) {
                case %(function ? public (calls *calls)): public_count++;
                case %(function ? module (calls *calls)): module_count++;
                case %(function ? static (calls *calls)): static_count++;
              }
              match (function)
                case %(function ? ? (calls *calls)):
                  foreach (List call, calls)
                    match (call) {
                      case %(call direct ?target ? ?count): {
                        direct_count += count;
                        if (target == path) internal_count += count;
                        else project_count(
                          dependencies, %(unit $target), count);
                      }
                      case %(call external ? ?count):
                        external_count += count, unit_external += count;
                      case %(call indirect ? ?count):
                        indirect_count += count, unit_indirect += count;
                    }
            }
            Array dependency_rows = [];
            List adjacent = NULL;
            foreach (Var (key, count), dependencies) {
              match ((List) key)
                case %(unit ?target): {
                  dependency_rows.push(%(unit $target $(count.int())));
                  adjacent = cons(target, adjacent);
                }
            }
            dependency_rows.sort();
            adjacency[path] = adjacent;
            units.push(
              %(unit $path
                (functions (public $public_count) (module $module_count)
                           (static $static_count))
                (internal $internal_count)
                (dependencies @(dependency_rows.list_free()))
                (external $unit_external)
                (indirect $unit_indirect)));
          }
  units.sort();
  paths.sort();
  int unit_count = units.len();
  return %(
    digest
    (totals (units $unit_count) (functions $function_count)
            (direct $direct_count) (external $external_count)
            (indirect $indirect_count))
    (units @(units.list_free()))
    (cycles @(_dependency_cycles(paths, adjacency)))
  );
}

enum {
  ARCHITECTURE_LIMIT = 25,
  ARCHITECTURE_UNIT_FUNCTIONS = 20,
  ARCHITECTURE_COMPONENT_FUNCTIONS = 2,
  ARCHITECTURE_RECIPROCAL_CALLS = 2,
  ARCHITECTURE_BOUNDARY_FUNCTIONS = 2,
  ARCHITECTURE_BRIDGE_SECOND_GROUP = 2
};

static void _architecture_call_counts(
  List graph, Map definitions, Map cross_units, Map units, Map functions,
  Map calls) {
  match (graph)
    case %(graph *graph_units):
      foreach (List unit, graph_units)
        match (unit)
          case %(unit ?path (functions *members)):
            foreach (List function, members)
              match (function)
                case %(function ?name ?visibility (calls *)):
                  definitions[$(path, name)] = visibility;
  Map seen_cross_units = {}, seen_units = {}, seen_functions = {};
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?path ?name ? ?target ?callee ?count): {
        List key = $(target, callee);
        if (!definitions.contains(key)) continue;
        project_count(calls, key, count);
        List unit_key = $(target, callee, path);
        if (!seen_units.contains(unit_key)) {
          seen_units[unit_key] = 1;
          project_count(units, key, 1);
        }
        if (target != path && !seen_cross_units.contains(unit_key)) {
          seen_cross_units[unit_key] = 1;
          project_count(cross_units, key, 1);
        }
        List function_key = $(target, callee, path, name);
        if (!seen_functions.contains(function_key)) {
          seen_functions[function_key] = 1;
          project_count(functions, key, 1);
        }
      }
}

static List _architecture_choke_points(List graph) {
  Map definitions = {}, cross_units = {}, units = {};
  Map functions = {}, calls = {};
  _architecture_call_counts(
    graph, definitions, cross_units, units, functions, calls);
  Array ranked = [];
  foreach (Var (raw_key, raw_visibility), definitions) {
    List key = raw_key;
    int cross = cross_units.getdefault(key, 0).int();
    if (!cross) continue;
    int unit_count = units.getdefault(key, 0).int();
    int function_count = functions.getdefault(key, 0).int();
    int call_count = calls.getdefault(key, 0).int();
    (String path, String name) = key;
    Symbol visibility = raw_visibility;
    List record = %(
      function $path $name $visibility
      (callers (cross-units $cross) (units $unit_count)
               (functions $function_count))
      (calls $call_count)
    );
    ranked.push(record);
  }
  return project_ranked_records(
    ranked, %!(List record) => {
      match (record)
        case %(function ?path ?name ?
               (callers (cross-units ?cross) (units ?) (functions ?count))
               (calls ?calls)):
          return $(-cross.int(), -count.int(), -calls.int(), path, name);
      return nil;
    }, ARCHITECTURE_LIMIT);
}

static Map _unit_edges(List graph) {
  Map edges = {};
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?path ? ? ?target ? ?count):
        if (target != path) project_count(edges, $(path, target), count);
  return edges;
}

static List _architecture_reciprocal(List graph) {
  Map edges = _unit_edges(graph);
  Array ranked = [];
  foreach (Var (raw_key, raw_count), edges) {
    List key = raw_key;
    (String left, String right) = key;
    if (strcmp(left, right) >= 0) continue;
    Var reverse_value;
    if (!edges.try_get($(right, left), reverse_value)) continue;
    int forward = raw_count.int(), reverse = reverse_value.int();
    if (forward < ARCHITECTURE_RECIPROCAL_CALLS ||
        reverse < ARCHITECTURE_RECIPROCAL_CALLS)
      continue;
    List record = %(
      units $left $right
      (calls ($left $right $forward) ($right $left $reverse))
    );
    ranked.push(record);
  }
  return project_ranked_records(
    ranked, %!(List record) => {
      match (record)
        case %(units ?left ?right (calls (? ? ?forward) (? ? ?reverse))): {
          int a = forward.int(), b = reverse.int();
          return $(a < b ? -a : -b, -(a + b), left, right);
        }
      return nil;
    }, ARCHITECTURE_LIMIT);
}

static void _record_boundary_function(
  Map seen, Map counts, List direction, String name) {
  List key = $(@direction, name);
  if (key in seen) return;
  seen[key] = 1;
  project_count(counts, direction, 1);
}

static void _record_boundary_participant(
  Map seen, Map counts, String left, String right, String path, String name) {
  List key = $(left, right, path, name);
  if (key in seen) return;
  seen[key] = 1;
  project_count(counts, $(left, right, path), 1);
}

static List _boundary_direction(
  String from, String to, Map callers, Map callees, Map edges, Map calls) {
  List direction = $(from, to);
  return %(
    direction $from $to
    (functions
      (callers $(callers.getdefault(direction, 0).int()))
      (callees $(callees.getdefault(direction, 0).int())))
    (edges $(edges.getdefault(direction, 0).int()))
    (calls $(calls.getdefault(direction, 0).int()))
  );
}

static List _architecture_dependency_width(List graph) {
  Map pairs = {}, participants = {}, edges = {}, calls = {};
  Map callers = {}, callees = {}, seen_participants = {};
  Map seen_callers = {}, seen_callees = {};
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?(String source_path) ?(String caller_name) ?
             ?(String target_path) ?(String callee_name) ?count)
        if (target_path != source_path): {
        String left = strcmp(source_path, target_path) < 0
                    ? source_path : target_path;
        String right = left == source_path ? target_path : source_path;
        List pair = $(left, right);
        List direction = $(source_path, target_path);
        pairs[pair] = 1;
        project_count(edges, direction, 1);
        project_count(calls, direction, count);
        _record_boundary_function(
          seen_callers, callers, direction, caller_name);
        _record_boundary_function(
          seen_callees, callees, direction, callee_name);
        _record_boundary_participant(
          seen_participants, participants,
          left, right, source_path, caller_name);
        _record_boundary_participant(
          seen_participants, participants,
          left, right, target_path, callee_name);
      }
  Array ranked = [];
  foreach (Var (raw_pair, raw_value), pairs) {
    (void) raw_value;
    List pair = raw_pair;
    (String left, String right) = pair;
    int left_width =
      participants.getdefault($(left, right, left), 0).int();
    int right_width =
      participants.getdefault($(left, right, right), 0).int();
    int lesser = left_width < right_width ? left_width : right_width;
    if (lesser < ARCHITECTURE_BOUNDARY_FUNCTIONS) continue;
    List forward = _boundary_direction(
      left, right, callers, callees, edges, calls);
    List reverse = _boundary_direction(
      right, left, callers, callees, edges, calls);
    List record = %(
      units $left $right
      (functions ($left $left_width) ($right $right_width))
      (directions $forward $reverse)
    );
    ranked.push(record);
  }
  return project_ranked_records(
    ranked, %!(List record) => {
      match (record)
        case %(units ?left ?right
               (functions (? ?left_width) (? ?right_width))
               (directions (direction ? ? ? (edges ?forward_edges)
                                            (calls ?forward_calls))
                           (direction ? ? ? (edges ?reverse_edges)
                                            (calls ?reverse_calls)))): {
          int a = left_width.int(), b = right_width.int();
          return $(
            a < b ? -a : -b, -(a + b),
            -(forward_edges.int() + reverse_edges.int()),
            -(forward_calls.int() + reverse_calls.int()), left, right);
        }
      return nil;
    }, ARCHITECTURE_LIMIT);
}

static List _unit_function_names(List functions) {
  Array names = [];
  foreach (List function, functions)
    match (function)
      case %(function ?name ? (calls *)): names.push(name);
  names.sort();
  return names.list_free();
}

static Map _unit_adjacency(String path, List functions) {
  Map adjacency = {};
  foreach (List function, functions)
    match (function)
      case %(function ?name ? (calls *calls)):
        foreach (List call, calls)
          match (call)
            case %(call direct ?target ?callee ?):
              if (target == path && callee != name) {
                project_add_unique(adjacency, name, callee);
                project_add_unique(adjacency, callee, name);
              }
  return adjacency;
}

static void _collect_component(
  String name, String excluded, Map allowed, Map adjacency, Map seen,
  Array members) {
  if (name == excluded || name in seen ||
      !allowed.contains(name))
    return;
  seen[name] = 1;
  members.push(name);
  List neighbors = adjacency.getdefault(name, NULL);
  foreach (String neighbor, neighbors)
    _collect_component(
      neighbor, excluded, allowed, adjacency, seen, members);
}

static List _components(List names, Map adjacency, String excluded) {
  Map allowed = {}, seen = {};
  foreach (String name, names) allowed[name] = 1;
  Array groups = [];
  foreach (String name, names) {
    if (name == excluded || name in seen) continue;
    Array members = [];
    _collect_component(
      name, excluded, allowed, adjacency, seen, members);
    members.sort();
    groups.push(%(group @(members.list_free())));
  }
  groups.sort_by(
    %!(List group) => $(1 - group.len(), group.cadr()));
  return groups.list_free();
}

static List _component_sizes(List groups) {
  Array sizes = [];
  foreach (List group, groups)
    match (group)
      case %(group *members): sizes.push(members.len());
  return sizes.list_free();
}

static List _nontrivial_components(List groups, Array isolated) {
  Array components = [];
  foreach (List group, groups)
    match (group)
      case %(group *members): {
        if (members.len() >= ARCHITECTURE_COMPONENT_FUNCTIONS)
          components.push(group);
        else isolated.push(members.car());
      }
  return components.list_free();
}

static List _bridge_groups(String name, List components, Map adjacency) {
  foreach (List component, components)
    match (component)
      case %(group *members):
        if (name in members)
          return _components(members, adjacency, name);
  return NULL;
}

static void _collect_unit_bridges(
  String path, List names, Map adjacency, List components, int detailed,
  Array ranked) {
  foreach (String name, names) {
    List groups = _bridge_groups(name, components, adjacency);
    if (!groups || !groups.cdr()) continue;
    List sizes = _component_sizes(groups);
    if (sizes.cadr().int() < ARCHITECTURE_BRIDGE_SECOND_GROUP) continue;
    ranked.push(
      detailed ? %(function $name (groups @groups))
               : %(function $path $name (groups @sizes)));
  }
}

static List _architecture_local_components(List graph) {
  Array rows = [];
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)): {
            int function_count = functions.len();
            if (function_count < ARCHITECTURE_UNIT_FUNCTIONS) continue;
            List names = _unit_function_names(functions);
            Map adjacency = _unit_adjacency(path, functions);
            List groups = _components(names, adjacency, NULL);
            Array isolated = [];
            List components = _nontrivial_components(groups, isolated);
            if (components.len() < 2) continue;
            int isolated_count = isolated.len();
            rows.push(
              %(unit $path (functions $function_count)
                (isolated $isolated_count)
                (components @(_component_sizes(components)))));
          }
  rows.sort();
  return rows.list_free();
}

static List _architecture_bridges(List graph) {
  Array ranked = [];
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)): {
            List names = _unit_function_names(functions);
            Map adjacency = _unit_adjacency(path, functions);
            List components = _components(names, adjacency, NULL);
            _collect_unit_bridges(
              path, names, adjacency, components, 0, ranked);
          }
  return project_ranked_records(
    ranked, %!(List record) => {
      match (record)
        case %(function ?path ?name (groups ? *rest)): {
          int outside = 0;
          foreach (Var size, rest) outside += size.int();
          return $(-rest.car().int(), -outside, path, name);
        }
      return nil;
    }, ARCHITECTURE_LIMIT);
}

static List _architecture(List graph) {
  return %(
    architecture
    (limit $ARCHITECTURE_LIMIT)
    (thresholds
      (unit-functions $ARCHITECTURE_UNIT_FUNCTIONS)
      (component-functions $ARCHITECTURE_COMPONENT_FUNCTIONS)
      (reciprocal-calls $ARCHITECTURE_RECIPROCAL_CALLS)
      (boundary-functions $ARCHITECTURE_BOUNDARY_FUNCTIONS)
      (bridge-second-group $ARCHITECTURE_BRIDGE_SECOND_GROUP))
    (choke-points @(_architecture_choke_points(graph)))
    (reciprocal @(_architecture_reciprocal(graph)))
    (dependency-width @(_architecture_dependency_width(graph)))
    (local-components @(_architecture_local_components(graph)))
    (bridges @(_architecture_bridges(graph)))
  );
}

static int _unit_internal_calls(String path, List functions) {
  int count = 0;
  foreach (List function, functions)
    match (function)
      case %(function ? ? (calls *calls)):
        foreach (List call, calls)
          match (call)
            case %(call direct ?target ? ?amount):
              if (target == path) count += amount;
  return count;
}

static int _storage_rank(Symbol storage) =>
  storage == <public> ? 2 : storage == <module> ? 1 : 0;

static Symbol _storage_tier(int rank) =>
  rank == 2 ? <public> : rank == 1 ? <module> : <static>;

static String _definition_file(Map attributes, List target) {
  match (attributes[target])
    case %(node ? ? ? ? ?(String file) *): return file;
  return NULL;
}

static int _generated(Map attributes, List target) {
  match (attributes[target])
    case %(node ? ? ? ? ? generated *): return 1;
  return 0;
}

/* The narrowest storage each called definition needs, as a
   `_storage_rank`: static when every resolved caller shares its file,
   module when they share its unit, and otherwise public. Definitions that
   no resolved call reaches are absent. */
static Map _needed_storage(List graph, Map attributes) {
  Map needed = {};
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?(String path) ?(String caller) ?
             ?(String target) ?(String callee) ?): {
        List key = %(target $target $callee);
        int rank = path != target ? 2
                 : _definition_file(attributes, %(target $path $caller)) ==
                   _definition_file(attributes, key) ? 0 : 1;
        if (rank > needed.getdefault(key, -1).int()) needed[key] = rank;
      }
  return needed;
}

/* The files of unit `path`: each file's definitions by storage, its calls
   within the file, and its interface, the definitions other files of the
   unit call; the calls between files; and the definitions whose storage
   reaches further than every resolved caller needs. */
static List _structure_files(
  Map attributes, Map needed, String path, List functions) {
  Map tallies = {}, internal = {}, between = {}, interface = {};
  Array wider = [];
  foreach (List function, functions)
    match (function)
      case %(function ?(String name) ?storage (calls *calls)): {
        List target = %(target $path $name);
        String file = _definition_file(attributes, target);
        project_count(tallies, $(file, storage), 1);
        project_count(internal, $(file), 0);
        foreach (List call, calls)
          match (call)
            case %(call direct ?(String destination) ?(String callee) ?count):
              if (destination == path) {
                String callee_file =
                  _definition_file(attributes, %(target $path $callee));
                if (callee_file == file)
                  project_count(internal, $(file), count.int());
                else {
                  project_count(between, $(file, callee_file), count.int());
                  project_add_unique(interface, callee_file, callee);
                }
              }
        int need = needed.getdefault(target, -1).int();
        if (need >= 0 && _storage_rank(storage) > need &&
            !_generated(attributes, target))
          wider.push(
            %(function $name $file $storage (needs $(_storage_tier(need)))));
      }
  Array calls = [];
  foreach (List key, between.keys())
    calls.push(%(calls @key $(between[key].int())));
  calls.sort();
  wider.sort();
  return %(
    (members @(_member_rows(tallies, internal, interface)))
    (member-calls @(calls.list_free()))
    (wider @(wider.list_free()))
  );
}

static List _member_rows(Map tallies, Map internal, Map interface) {
  Array members = [];
  foreach (List key, internal.keys()) {
    String file = key.car();
    members.push(
      %(member $file
        (functions (public $(tallies.getdefault(%($file public), 0).int()))
                   (module $(tallies.getdefault(%($file module), 0).int()))
                   (static $(tallies.getdefault(%($file static), 0).int())))
        (internal $(internal[key].int()))
        (interface
          @(List.sort(interface.getdefault(file, NULL))))));
  }
  members.sort();
  return members.list_free();
}

static List _structure(List graph, Map attributes, String wanted) {
  Map needed = _needed_storage(graph, attributes);
  Array matches = [];
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)):
            if (path == wanted) {
              List names = _unit_function_names(functions);
              Map adjacency = _unit_adjacency(path, functions);
              List groups = _components(names, adjacency, NULL);
              Array isolated = [];
              List components = _nontrivial_components(groups, isolated);
              Array bridge_rows = [];
              _collect_unit_bridges(
                path, names, adjacency, groups, 1, bridge_rows);
              List bridges = project_ranked_records(
                bridge_rows,
                %!(List record) => {
                  match (record)
                    case %(function ?name (groups ? *rest)): {
                      int outside = 0;
                      foreach (List group, rest)
                        outside += group.len() - 1;
                      return $(1 - rest.car().list().len(), -outside, name);
                    }
                  return nil;
                },
                INT_MAX
              );
              isolated.sort();
              int function_count = functions.len();
              matches.push(
                %(unit $path (functions $function_count)
                  (internal $(_unit_internal_calls(path, functions)))
                  (isolated @(isolated.list_free()))
                  (components @components)
                  (bridges @bridges)
                  @(_structure_files(attributes, needed, path, functions))));
            }
  return %(structure $wanted (matches @(matches.list_free())));
}

static List _between_direction(List graph, String from, String to) {
  Array edges = [];
  int total = 0;
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?path ?caller ?visibility ?target ?callee ?count):
        if (path == from && target == to) {
          edges.push(%(call $caller $visibility $callee $count));
          total += count;
        }
  edges.sort();
  return %(
    direction $from $to (count $total)
    (calls @(edges.list_free()))
  );
}

static List _between(List graph, String left, String right) {
  return %(
    between $left $right
    (directions
      $(_between_direction(graph, left, right))
      $(_between_direction(graph, right, left)))
  );
}

static List _callers(List graph, String target_path, String target_name) {
  Array rows = [];
  foreach (List call, _direct_calls(graph))
    match (call)
      case %(call ?path ?name ?visibility ?destination ?callee ?count):
        if (destination == target_path && callee == target_name)
          rows.push(%(function $path $name $visibility $count));
  rows.sort();
  return rows.list_free();
}

static List _focus(List graph, String wanted) {
  Array matches = [];
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)):
            foreach (List function, functions)
              match (function)
                case %(function ?name ?visibility (calls *calls)):
                  if (name == wanted)
                    matches.push(
                      %(function $path $name $visibility
                        (callers @(_callers(graph, path, name)))
                        (calls @calls)));
  matches.sort();
  return %(focus $wanted (matches @(matches.list_free())));
}

static void _compare_indexes(List graph, Map by_target, Map by_name) {
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *functions)):
            foreach (List function, functions)
              match (function)
                case %(function ?name ?visibility (calls *calls)): {
                  List target = %(target $path $name);
                  by_target[target] = %(
                    function $path $name $visibility (calls @calls)
                  );
                  project_add_public(by_name, target);
                }
}

static List _compare_definition(Map by_target, Map by_name, String name) {
  List target = resolve_project_target(%(public $name), by_name);
  if (target) {
    List function = by_target[target];
    match (function)
      case %(function ?path ?function_name ?visibility (calls *)):
        return %(function $path $function_name $visibility);
  }
  return %(
    unproved $(by_name.contains(name) ? "ambiguous" : "missing")
  );
}

static List _compare_present_path(List targets, Map by_target) {
  Array rows = [];
  foreach (List target, targets) {
    List function = by_target[target];
    match (function)
      case %(function ?path ?name ?visibility (calls *)):
        rows.push(%(function $path $name $visibility));
  }
  return %(path @(rows.list_free()));
}

static List _compare_shortest(List start, List destination, Map by_target) {
  if (!start) return %(unproved "entry-unresolved");
  if (!destination) return %(unproved "target-unresolved");
  Array queue = [];
  Map seen = {}, predecessor = {};
  queue.push(start);
  seen[start] = 1;
  for (int index = 0; index < queue.len(); index++) {
    List current = queue[index];
    if (List.equal(current, destination)) {
      List path = NULL;
      while (current) {
        path = cons(current, path);
        if (List.equal(current, start)) break;
        current = predecessor[current];
      }
      return _compare_present_path(path, by_target);
    }
    if (!by_target.contains(current)) continue;
    List function = by_target[current];
    match (function)
      case %(function ? ? ? (calls *calls)):
        foreach (List call, calls)
          match (call)
            case %(call direct ?path ?name ?): {
              List next = %(target $path $name);
              if (!by_target.contains(next) || next in seen)
                continue;
              seen[next] = 1;
              predecessor[next] = current;
              queue.push(next);
            }
  }
  return %(unproved "unreachable");
}

static int _compare_proved(List result) {
  return result && result.car() == <path>;
}

static List _compare_result(
  List graph, String left_name, String right_name, List operations) {
  Map by_target = {}, by_name = {};
  _compare_indexes(graph, by_target, by_name);
  List left = resolve_project_target(%(public $left_name), by_name);
  List right = resolve_project_target(%(public $right_name), by_name);
  Array rows = [];
  foreach (String operation, operations) {
    List destination = resolve_project_target(%(public $operation), by_name);
    List left_path = _compare_shortest(left, destination, by_target);
    List right_path = _compare_shortest(right, destination, by_target);
    int left_proved = _compare_proved(left_path);
    int right_proved = _compare_proved(right_path);
    Symbol status = left_proved && right_proved ? <both>
                  : left_proved ? <left-only>
                  : right_proved ? <right-only> : <neither>;
    rows.push(
      %(operation $operation $status
        (target $(_compare_definition(by_target, by_name, operation)))
        (left $left_path) (right $right_path)));
  }
  rows.sort();
  return %(
    compare $left_name $right_name
    (entries
      (left $(_compare_definition(by_target, by_name, left_name)))
      (right $(_compare_definition(by_target, by_name, right_name))))
    (operations @(rows.list_free()))
  );
}

static String _dataset_function_id(String path, String name) {
  return %"$path::$name";
}

static void _dataset_write_rows(
  String path, String header, Array rows) {
  File output = auto path.open("w");
  output.printf("%s\n", header);
  foreach (String row, rows) output.printf("%s\n", row);
}

static void _dataset_rows(
  List graph, Map attributes, Map needed, Array functions, Array src_calls,
  Array lib_calls) {
  match (graph)
    case %(graph *units):
      foreach (List unit, units)
        match (unit)
          case %(unit ?path (functions *unit_functions)):
            foreach (List function, unit_functions)
              match (function)
                case %(
                  function ?name ?visibility (calls *calls)
                ): {
                  List target = %(target $path $name);
                  List node = attributes[target];
                  match (node)
                    case %(
                      node ?subtree ?unit_lines ?source_order ?source_name
                      ?file ?origin ?external_calls ?indirect_calls
                    ): {
                      String function_id = _dataset_function_id(path, name);
                      String kind = name == "<top-level>"
                                  ? "top-level" : "function";
                      String need = target in needed
                        ? _storage_tier(needed[target].int()).str() : "none";
                      $output.graph.function_row(
                        functions, function_id, kind, subtree.symbol().str(),
                        path, file, unit_lines.int(), source_order.int(),
                        source_name, name, visibility, need, origin,
                        external_calls.int(), indirect_calls.int());
                      foreach (List call, calls)
                        match (call)
                          case %(
                            call direct ?callee_path ?callee_name ?count
                          ): {
                            List callee_target = %(
                              target $callee_path $callee_name
                            );
                            List callee_node =
                              attributes[callee_target];
                            String callee_id = _dataset_function_id(
                              callee_path, callee_name);
                            String row = $output.graph.call_row(
                              function_id, callee_id, count.int());
                            Symbol callee_subtree;
                            match (callee_node)
                              case %(node ?callee_group *):
                                callee_subtree = callee_group;
                            if (subtree.symbol() == <src> &&
                                callee_subtree == <src>)
                              src_calls.push(row);
                            else lib_calls.push(row);
                          }
                    }
                }
}

static void _write_datasets(
  String output, List graph, Map attributes) {
  Array functions = [], src_calls = [], lib_calls = [];
  _dataset_rows(
    graph, attributes, _needed_storage(graph, attributes), functions,
    src_calls, lib_calls);
  functions.sort();
  src_calls.sort();
  lib_calls.sort();
  Path.make_dirs(output);
  String function_header = $output.graph.function_header();
  _dataset_write_rows(
    %"$output/functions.tsv",
    function_header, functions);
  _dataset_write_rows(
    %"$output/src-calls.tsv",
    $output.graph.call_header(), src_calls);
  _dataset_write_rows(
    %"$output/lib-calls.tsv",
    $output.graph.call_header(), lib_calls);
}

/* Optional project lifetime proof from selected roots. */

static int _certify_file_effect(Var value) {
  List node;
  $ast.walk(value, node) match (node) {
    case %(function *): continue;
    case %((!or call cons array map lambda) *): return 1;
  }
  return 0;
}

/* Certify reopens each input on every pass, so it prints diagnostics only
   for a unit that fails. */
static int _certify_open(
  Frontend frontend, String input, ParsedUnit &parsed) {
  if (frontend.open(input, parsed)) return 1;
  foreach (Var diagnostic, parsed.compiler.diagnostics())
    parsed.compiler.print_diagnostic(diagnostic);
  parsed.close();
  return 0;
}

static List _certify_parse_units(
  Frontend frontend, Array inputs, Map contracts) {
  Array units = [];
  foreach (String input, inputs) {
    ParsedUnit parsed;
    if (!_certify_open(frontend, input, parsed)) return NULL;
    Compiler compiler = parsed.compiler;
    if (contracts)
      foreach (String name, contracts.keys())
        if (compiler.has_region_row(name)) {
          Stderr.printf(
            "invalid or duplicate native contract: %s\n", name);
          parsed.close();
          return NULL;
        }
    String path = compiler.display_path(input);
    List functions = _analyze_unit(compiler, parsed.ast, path);
    int effect = 0, has_top = 0;
    foreach (List node, parsed.ast)
      effect |= _certify_file_effect(node);
    foreach (List function, functions)
      match (function) case %(function ? "<top-level>" ? ? ?):
        has_top = 1;
    if (effect && !has_top) {
      Array extended = [];
      foreach (List function, functions) extended.push(function);
      extended.push(
        %(function 0 "<top-level>" static
          (source "<top-level>" 0 $path source) (calls)));
      functions = extended.sort().list_free();
    }
    List record = %(
      unit $path <none> $(parsed.source_lines)
      (functions @functions)
    );
    record = parsed.context.export(record);
    parsed.close();
    units.push(record);
  }
  units.sort();
  return units.list_free();
}

Map certify_contracts(String path, int &valid) {
  Map contracts = {};
  valid = 1;
  if (!path) return contracts;
  String source = Path.read_text(path);
  unsigned cursor = 0;
  Var form = void;
  Symbol status;
  Scope tokens_scope = auto Scope.new_named("contract tokens");
  Tokenizer tokenizer = Tokenizer.from_lisp(source, &tokens_scope);
  while ((status = tokenizer.read_lisp_form(
    source, 0, cursor, form)) == <value>) {
    match (form) case %(native ?(String name) ?effect)
      if (Compiler.valid_region_effect(effect) && !contracts.contains(name) &&
          !Compiler.has_region_row(NULL, name)): {
        contracts[name] = effect;
        continue;
      }
    Stderr.printf(
      "invalid or duplicate native contract in %s: %s\n", path, form.repr());
    valid = 0;
    return contracts;
  }
  if (status != <eof>) {
    Stderr.printf("invalid native contract syntax in %s\n", path);
    valid = 0;
  }
  return contracts;
}

static List _certify_path(List target, Map parent) {
  List path = NULL;
  for (List current = target; current;) {
    path = cons(current, path);
    Var prior = parent[current];
    current = prior is <list> ? prior.list() : NULL;
  }
  return path;
}

static void _certify_reach(
  List graph, Array roots, Map nodes, Map reached, Map parent, Array missing) {
  foreach (List unit, graph)
    match (unit) case %(unit ?path (functions *functions)):
      foreach (List function, functions)
        match (function) case %(function ?name ? (calls *)):
          nodes[%(target $path $name)] = function;
  Array queue = [];
  foreach (String root, roots) {
    List found = NULL;
    foreach (List target, nodes.keys())
      match (target) case %(target ? ?name) if (name == root): {
        if (found) { found = %(ambiguous); break; }
        found = target;
      }
    if (!found || found == %(ambiguous)) {
      missing.push(%(root $root $(found ? <ambiguous> : <missing>)));
      continue;
    }
    if (!reached.contains(found)) {
      reached[found] = 1;
      queue.push(found);
    }
  }
  foreach (List target, nodes.keys())
    match (target) case %(target ? "<top-level>"):
      if (!reached.contains(target)) {
        reached[target] = 1;
        queue.push(target);
      }
  /* Seeds come from hash order. Sorted seeds and sorted calls make each
     parent the first shortest-path caller by target order. */
  queue.sort();
  for (int i = 0; i < queue.len(); i++) {
    List caller = queue[i];
    List function = nodes[caller];
    match (function) case %(function ? ? (calls *calls)):
      foreach (List call, calls)
        match (call) case %(call direct ?path ?name ?): {
          List target = %(target $path $name);
          if (target in reached) continue;
          reached[target] = 1;
          parent[target] = caller;
          queue.push(target);
        }
  }
}

static Map _certify_publics(List graph) {
  Map publics = {};
  foreach (List unit, graph)
    match (unit) case %(unit ?path (functions *functions)):
      foreach (List function, functions)
        match (function) case %(function ?name public ?):
          project_add_public(publics, %(target $path $name));
  return publics;
}

static Map _certify_seed(String path, List graph, Map summaries) {
  Map seed = {};
  foreach (List unit, graph)
    match (unit) case %(unit ?unit_path (functions *functions))
      if (path == unit_path):
        foreach (List function, functions)
          match (function) case %(function ?name ? (calls *calls)): {
            List own = %(target $path $name);
            if (own in summaries) seed[name] = summaries[own];
            foreach (List call, calls)
              match (call) case %(call direct ?target_path ?target_name ?): {
                List target = %(target $target_path $target_name);
                if (target in summaries)
                  seed[target_name] = summaries[target];
              }
          }
  return seed;
}

static List _certify_unit_graph(String path, List graph) {
  foreach (List unit, graph)
    match (unit) case %(unit ?unit_path ?)
      if (unit_path == path): return unit;
  return NULL;
}

static int _certify_round(
  Frontend frontend, Array inputs, List graph, Map summaries, Map contracts,
  Array findings) {
  int changed = 0;
  foreach (String input, inputs) {
    ParsedUnit parsed;
    if (!_certify_open(frontend, input, parsed)) return -1;
    Compiler compiler = parsed.compiler;
    Context context = parsed.context;
    String path = compiler.display_path(input);
    Map seed = _certify_seed(path, graph, summaries);
    Array current = [];
    Map calculated = compiler.audit_regions(
      parsed.ast, seed, contracts, current);
    List unit = _certify_unit_graph(path, graph);
    match (unit) case %(unit ? (functions *functions)):
      foreach (List function, functions)
        match (function) case %(function ?name ? ?): {
          if (name == "<top-level>") continue;
          List target = %(target $path $name);
          Var fresh = calculated[name], prior = summaries[target];
          if (fresh is <list> && (prior is not <list> ||
              !List.equal(fresh, prior))) {
            summaries[context.export(target)] = context.export(fresh);
            changed = 1;
          }
        }
    foreach (List finding, current) {
      (String name, Symbol code, int origin, String message, List notes) =
        finding;
      List location = project_location(compiler, path, origin);
      findings.push(
        context.export(
          %(finding (target $path $name) $code $location
            $message $notes)).list());
    }
    parsed.close();
  }
  return changed;
}

static int _certify_aggregate(Compiler compiler, Var value) {
  match (value) case %(expr ?type ?): {
    /* Var is one encoded word whose owner the region walk follows. */
    if (type == %("Var")) return 0;
    Type resolved = compiler.sym.resolve_key(type);
    return resolved && resolved.is_aggregate();
  }
  return 0;
}

static int _certify_indirect_result(Compiler compiler, Type type) {
  if (!type) return 0;
  Type resolved = compiler.sym.resolve_key(type);
  return resolved && (resolved.is_pointer() || resolved.is_aggregate());
}

static int _certify_printf_format(String callee, List arguments) {
  if (!(callee in %("printf" "File_printf"))) return 0;
  List values = arguments ? arguments.cdr() : NULL;
  if (callee == "File_printf") values = values ? values.cdr() : NULL;
  String spelling = NULL;
  match (values ? values.car() : void)
    case %(expr ? (literal (* char) ?(String text))): spelling = text;
  if (!spelling) return 0;
  String format = spelling.parse();
  for (int i = 0; i < format.len(); i++) {
    if (format[i] != '%') continue;
    i++;
    if (i >= format.len()) return 0;
    if (format[i] == '%') continue;
    while (i < format.len() && strchr("-+ #0'", format[i])) i++;
    while (i < format.len() &&
           (strchr("0123456789", format[i]) || format[i] == '$' ||
            format[i] == '*')) i++;
    if (i < format.len() && format[i] == '.') {
      i++;
      while (i < format.len() &&
             (strchr("0123456789", format[i]) || format[i] == '$' ||
              format[i] == '*')) i++;
    }
    while (i < format.len() && strchr("hljztL", format[i])) i++;
    if (i >= format.len() || !strchr("diouxXfFeEgGaAcsp", format[i]))
      return 0;
  }
  return 1;
}

/* One reached function's coverage scan within one parsed unit: the
   project facts it resolves calls against, the native assumptions it
   uses, its region opening and closing counts, and what it reports. */
typedef struct CertifyScan CertifyScan;
static struct CertifyScan {
  Compiler compiler;
  Map definitions, publics, contracts, assumptions, scope_counts;
  String path;
  List caller;
  Array obligations, obstacles;
};

static void _certify_scan(
  CertifyScan &scan, Var value, int origin, int conditional, int deferred) {
  if (value is not <list>) return;
  List node = value;
  match (node) case %(at ?(int at) ?inner): {
    _certify_scan(scan, inner, at, conditional, deferred);
    return;
  }
  List caller = scan.caller;
  List location = project_location(scan.compiler, scan.path, origin);
  match (node) {
    case %(defer ?body *): {
      _certify_scan(scan, body, origin, conditional, 1);
      return;
    }
    case %((!or if while do for switch try with match foreach finally)
           *children): {
      foreach (Var child, children)
        _certify_scan(scan, child, origin, 1, deferred);
      return;
    }
    case %((!or goto label) *):
      scan.obstacles.push(
        %(obstacle $caller $location
          "nonlocal control flow is outside the proof subset"));
  }
  match (node) {
    case %(expr ?type ?inner): {
      if (_certify_indirect_result(scan.compiler, type))
        match (inner) {
          case %(op (!or (!quote .) (!quote ->)) *):
            scan.obstacles.push(
              %(obstacle $caller $location
                "pointer-bearing field access is outside the proof subset"));
          case %((!or getindex index) *):
            scan.obstacles.push(
              %(obstacle $caller $location
                "pointer-bearing indexed access is outside the proof subset"));
        }
    }
    case %(call ? ?): {
      String callee = NULL;
      List arguments = NULL;
      List target = project_call_target(
        scan.compiler, scan.definitions, node, callee, arguments);
      List resolved = target
                    ? resolve_project_target(target, scan.publics) : NULL;
      if (!resolved && callee && callee in scan.contracts) {
        foreach (String declared, scan.contracts.keys())
          if (declared == callee) {
            scan.assumptions[declared] = scan.contracts[declared];
            break;
          }
      }
      else if (!resolved && _certify_printf_format(callee, arguments))
        scan.assumptions[callee] = %(summary 0 ());
      else if (!resolved && (!callee || !scan.compiler.has_region_row(callee)))
        scan.obstacles.push(
          %(obstacle $caller $location
            "call has no project body or lifetime effect contract" $callee));
      if (callee && callee.startswith("Context_"))
        scan.obstacles.push(
          %(obstacle $caller $location
            "Context lifetime is outside the region walk" $callee));
      if (callee in %("Scope_new" "Scope_new_named"))
        scan.obstacles.push(
          %(obstacle $caller $location
            "Scope object destruction is outside the proof subset" $callee));
      match (callee ? scan.compiler.region_effect(callee) : void) {
        case %(!or (free scope) (alloc moved)):
          scan.obstacles.push(
            %(obstacle $caller $location
              "explicit free or realloc has untracked aliases" $callee));
        case %(open ?kind): {
          project_count(scan.scope_counts, %(open $kind), 1);
          if (conditional)
            scan.obstacles.push(
              %(obstacle $caller $location
                "conditional region opening is outside the proof subset"
                $callee));
        }
        case %(close ?kind): {
          project_count(scan.scope_counts, %(close $kind), 1);
          if (!deferred || conditional)
            scan.obstacles.push(
              %(obstacle $caller $location
                "region closing is not an unconditional lexical defer"
                $callee));
        }
        case %(!or (move) (exit)):
          scan.obligations.push(
            %(caller $caller $location
              "transferred storage must be released by its destination"
              $callee));
      }
    }
    case %(cast ?type ?inner): {
      Type target_type = type;
      Type source_type = NULL;
      match (inner) case %(expr ?source ?): source_type = source;
      if ((target_type && target_type.is_pointer()) ||
          (source_type && source_type.is_pointer()))
        scan.obstacles.push(
          %(obstacle $caller $location
            "pointer cast is outside the lifetime model"));
    }
    case %(op ?operator ?left ?right): {
      if (operator == <+> || operator == <->) {
        Type left_type = NULL, right_type = NULL;
        match (left) case %(expr ?t ?): left_type = t;
        match (right) case %(expr ?t ?): right_type = t;
        if ((left_type && left_type.is_pointer()) ||
            (right_type && right_type.is_pointer()))
          scan.obstacles.push(
            %(obstacle $caller $location
              "pointer arithmetic is outside the lifetime model"));
      }
      if (operator == <=> && _certify_aggregate(scan.compiler, right))
        scan.obstacles.push(
          %(obstacle $caller $location
            "aggregate copy may hide a borrowed pointer"));
      /* The region walk checks an indexed store against its base owner. */
      Var indexed = NULL;
      if (operator == <=>)
        match (left) case %(expr ? ?inner): indexed = inner;
      match (indexed) case %((!or getindex index) ?base ?key): {
        _certify_scan(scan, base, origin, conditional, deferred);
        _certify_scan(scan, key, origin, conditional, deferred);
        _certify_scan(scan, right, origin, conditional, deferred);
        return;
      }
    }
    case %(op (!quote *) ?):
      scan.obstacles.push(
        %(obstacle $caller $location
          "pointer dereference is outside the proof subset"));
    case %(return ? ?result): {
      if (_certify_aggregate(scan.compiler, result))
        scan.obstacles.push(
          %(obstacle $caller $location
            "aggregate return may hide a borrowed pointer"));
    }
  }
  foreach (Var child, node)
    _certify_scan(scan, child, origin, conditional, deferred);
}

/* Whether the host preprocessor accepts the unit's directives. The compiler
   leaves an include it cannot find to the C compiler, so the parse above
   says nothing about what that header declares. */
static int _certify_directives(Frontend frontend, Compiler compiler) {
  Path scratch = Path.temp_dir();
  defer scratch.remove_tree();
  String source = _certify_spool(compiler, compiler.filename, scratch, {});
  // A `__has_include` in the unit still searches beside the unit.
  struct Toolchain toolchain = *frontend.toolchain;
  toolchain.cpp_args =
    %("-iquote" $(Path.dirname(compiler.filename)) @(toolchain.cpp_args));
  String output = NULL, errors = NULL, dependencies = NULL;
  int status = Toolchain.preprocess(
    &toolchain, source, compiler.include_dirs,
    %"$(x2c_get_root())/lib/x2c.x", output, errors, dependencies);
  if (status && errors) Stderr.printf("%s", errors);
  return !status;
}

/* Writes the directives of the x2c source `path`, and of each x2c source it
   includes, to files under `scratch`, and returns the file for `path`. The
   host cannot read x2c text itself: a string that spans lines can hold a
   line that looks like a directive. */
static String _certify_spool(
  Compiler compiler, String path, Path scratch, Map spooled) {
  String key = compiler.canonical_path(path);
  if (key in spooled) return spooled[key];
  String result = %"$scratch/$(spooled.len()).c";
  spooled[key] = result;
  String text = compiler.sources.read_text(path);
  ModuleSource module = compiler.module_source(path, text);
  Tokenizer tokenizer = Tokenizer.new(module ? module.text : text, <x2c>);
  tokenizer.layout = Path.is_layout_source(path);
  tokenizer.scan();
  Array lines = %["#pragma once\n"];
  with (compiler.filename = path,
        compiler.line_markers = module ? module.markers : NULL) {
    for (Token token = tokenizer.tokens; token.type != <eof>; token++) {
      if (token.type != <preproc> || token.text.startswith("#!")) continue;
      int line = token.line, angle = 0;
      String file = compiler.token_source(token, line);
      String directive = token.text;
      String target = Compiler.preproc_include_target(directive, angle);
      String found = target ? compiler.sources.resolve_include(
        compiler.include_dirs, Path.dirname(path), target, angle) : NULL;
      if (found) {
        found = Path.is_x2c_source(found)
              ? _certify_spool(compiler, found, scratch, spooled)
              : Path.absolute(found);
        directive = %"#include \"$found\"";
      }
      lines.push(%"#line $line $(file.repr())\n$directive\n");
    }
  }
  Path.write_text(result, "".join(lines.list_free()));
  return result;
}

static int _certify_coverage(
  Frontend frontend, Array inputs, List graph, Map reached, Map contracts,
  Map assumptions, Array obligations, Array obstacles) {
  Map publics = _certify_publics(graph);
  foreach (String input, inputs) {
    ParsedUnit parsed;
    if (!_certify_open(frontend, input, parsed)) return 0;
    Compiler compiler = parsed.compiler;
    Context context = parsed.context;
    List ast = parsed.ast;
    String path = compiler.display_path(input);
    int first_obstacle = obstacles.len(), first_obligation = obligations.len();
    if (!_certify_directives(frontend, compiler))
      obstacles.push(
        %(obstacle (target $path "<top-level>") (location $path 0 0)
          "preprocessing failed, so included code is unknown"));
    CertifyScan scan = {
      .compiler = compiler,
      .definitions = project_function_targets(compiler, ast, path),
      .publics = publics, .contracts = contracts, .assumptions = assumptions,
      .path = path, .obligations = obligations, .obstacles = obstacles
    };
    foreach (List node, ast) {
      match (node) case %(function ?
          (bind (!set ?binding (binding ? ?)) ?) ?body): {
        List target = %(
          target $path $(compiler.emitted_binding_name(binding)));
        if (!reached.contains(target)) continue;
        scan.caller = target;
        scan.scope_counts = {};
        _certify_scan(scan, body, 0, 0, 0);
        foreach (String open, %("Scope_open" "Scope_push" "Pool_open"))
          match (compiler.region_effect(open))
            case %(open ?kind)
              if (scan.scope_counts.getdefault(%(open $kind), 0).int() !=
                  scan.scope_counts.getdefault(%(close $kind), 0).int()):
              obstacles.push(
                %(obstacle $target (location $path 0 0)
                  "region opening and lexical closing do not match" $open));
        continue;
      }
      /* Executable file-scope forms are roots, but the region walk does
         not model their process lifetime. */
      if (_certify_file_effect(node) &&
          %(target $path "<top-level>") in reached)
        obstacles.push(
          context.export(
            %(obstacle (target $path "<top-level>") (location $path 0 0)
              "file-scope execution is outside the region walk")).list());
    }
    for (int i = first_obstacle; i < obstacles.len(); i++)
      obstacles[i] = context.export(obstacles[i]);
    for (int i = first_obligation; i < obligations.len(); i++)
      obligations[i] = context.export(obligations[i]);
    parsed.close();
  }
  return 1;
}

List certify_result(
  Frontend frontend, Array inputs, Array roots, Map contracts, int &status) {
  List units = _certify_parse_units(frontend, inputs, contracts);
  if (!units) { status = 2; return NULL; }
  List graph = _resolve_graph(units, NULL);
  Map nodes = {}, reached = {}, parent = {};
  Array missing = [];
  _certify_reach(graph, roots, nodes, reached, parent, missing);
  foreach (String name, contracts.keys())
    foreach (List target, nodes.keys())
      match (target) case %(target ? ?defined) if (name == defined): {
        Stderr.printf("contract shadows source function: %s\n", name);
        status = 2;
        return NULL;
      }
  Map summaries = {};
  int changed = 1, rounds = 0;
  while (changed && rounds++ < 256) {
    Array ignored = [];
    changed = _certify_round(
      frontend, inputs, graph, summaries, contracts, ignored);
    if (changed < 0) { status = 2; return NULL; }
  }
  Array findings = [], obstacles = [], violations = [], obligations = [];
  Map assumptions = {};
  foreach (List row, missing)
    match (row) case %(root ?name ?reason):
      obstacles.push(
        %(obstacle (target "<root>" $name)
          (location "<project>" 0 0) "selected root is unresolved" $reason));
  if (changed) {
    List target = NULL;
    foreach (List current, reached.keys())
      if (!target || List.compare(current, target) < 0) target = current;
    obstacles.push(
      %(obstacle $target (location "<project>" 0 0)
        "project summary did not settle"));
  }
  if (_certify_round(
    frontend, inputs, graph, summaries, contracts, findings) < 0 ||
      !_certify_coverage(
        frontend, inputs, graph, reached, contracts, assumptions,
        obligations, obstacles)) {
    status = 2;
    return NULL;
  }
  Map blocked = {};
  foreach (List obstacle, obstacles)
    match (obstacle) case %(obstacle ?target ? ? *):
      blocked[target] = 1;
  foreach (List finding, findings)
    match (finding) case %(finding ?target ?code ?location ?message ?notes)
      if (target in reached): {
        if (target in blocked)
          obstacles.push(
            %(obstacle $target $location
              "region finding requires review with incomplete coverage"
              $message));
        else
          violations.push(
            %(violation $(_certify_path(target, parent))
              $code $location $message $notes));
      }
  Array reported_obstacles = [];
  foreach (List obstacle, obstacles)
    match (obstacle) case %(obstacle ?target ?location ?reason *rest):
      reported_obstacles.push(
        %(obstacle $(_certify_path(target, parent)) $location $reason @rest));
  foreach (List target, reached.keys())
    match (target) case %(target ? ?name) if (name in roots &&
        target in summaries): {
      List summary = summaries[target];
      int owner = summary.car().int();
      if (owner & 1)
        obligations.push(
          %(caller $target
            "returned storage may belong to the caller's active Scope"));
      if (owner & 2)
        obligations.push(
          %(caller $target
            "returned storage may belong to the caller's active Pool"));
    }
  Array used = [];
  foreach (String name, assumptions.keys())
    used.push(%(native $name $(assumptions[name])));
  Symbol result = violations.len() ? <violation>
                : reported_obstacles.len() ? <incomplete> : <proved>;
  status = result == <proved> ? 0 : result == <violation> ? 1 : 3;
  return %(
    certify (status $result)
    (roots @(roots.sort().list_free()))
    (inputs @(inputs.list()))
    (obligations @(obligations.sort().list_free()))
    (assumptions @(used.sort().list_free()))
    (violations @(violations.sort().list_free()))
    (obstacles @(reported_obstacles.sort().list_free()))
  );
}

/* Each command's operand and option rows, ahead of the shared `-I DIR`
   and input rows; NULL for an unknown command. `datasets` and `compare`
   split their words at `--` first. */
static List _command_rows(String command) {
  foreach (List entry, %(
      ("graph") ("digest") ("architecture") ("walks") ("tail-calls")
      ("lifetime-escapes") ("clones" (--min-size (value N)))
      ("loop-allocations" (--all))
      ("certify" (--root (value NAME) repeated required)
        (--contracts (value FILE)))
      ("structure" (NAME)) ("focus" (NAME)) ("sites" (NAME))
      ("allocation-returns" (NAME)) ("datasets" (NAME))
      ("between" (LEFT) (RIGHT)) ("field" (LEFT) (RIGHT))
      ("field-sites" (LEFT) (RIGHT)) ("flows" (LEFT) (RIGHT))
      ("compare" (LEFT) (RIGHT) (TARGET repeated required))))
    if (entry.car().str() == command) return entry;
  return NULL;
}

/* Adds each input once under its subtree. Returns 0 when one input is
   given under both subtrees. */
static int _add_inputs(
  Array inputs, Map subtrees, List words, Symbol subtree) {
  foreach (String word, words) {
    String input = _canonical_input(word);
    Var known;
    if (!subtrees.try_get(input, known)) {
      subtrees[input] = subtree;
      inputs.push(input);
    }
    else if (known.symbol() != subtree) return 0;
  }
  return 1;
}

/* The words before the first `--`; `rest` receives the words after it, or
   NULL when there is no separator. */
static List _split_group(List words, List &rest) {
  Array before = [];
  for (; words && words.car().str() != "--"; words = words.cdr())
    before.push(words.car());
  rest = words ? words.cdr() : NULL;
  return before.list_free();
}

/* A clone size in [1, INT_MAX], or 0 for anything else. */
static int _clone_minimum(String text) {
  char *end;
  errno = 0;
  long value = strtol(text, &end, 10);
  return errno || *end || value < 1 || value > INT_MAX ? 0 : value;
}

/* Names the problem that `Args.parse` found, or the unknown subcommand. */
static void _usage_error(String verb, List rows, List detail) {
  String why = detail.assoc(<reason>), option = detail.assoc(<option>);
  String problem = !verb ? "expected a subcommand"
    : !rows ? %"unknown subcommand '$verb'"
    : why && option ? %"$verb: $why '$option'"
    : %"$verb: invalid arguments";
  Diagnostics.driver_fail(
    %"graph: $problem", "run 'x2c graph --help' for usage");
}

String x2c_embedded_identity(void);

int main(int argc, char **argv) {
  x2c_initialize_command_environment(argv[0], x2c_embedded_identity());
  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
      $output.graph.usage(Stdout);
      return 0;
    }
  }
  String verb = argc > 1 ? String.new(argv[1]) : "";
  if (verb in
      %("snapshot" "status" "query" "serve" "diff" "export-network"
        "_snapshot-members"))
    return graph_snapshot_command(argc, argv);
  int datasets = verb == "datasets", compare = verb == "compare";
  List rows = _command_rows(verb), words = Args.from_argv(argc, argv).cdr();
  List after = NULL, commands = NULL;
  if (datasets || compare) {
    words = _split_group(words, after);
    if (datasets) after = _split_group(after, commands);
  }
  List common = %((-I (value DIR) repeated));
  List files = %(@common (inputs repeated required));
  Map options = NULL, libraries = NULL, command_files = NULL;
  int clone_minimum = 24;
  Array inputs = [];
  Map subtrees = {};
  try {
    if (!rows || ((datasets || compare) && !after)) raise %(bad-arg);
    options = Args.parse(words, %(@(rows.cdr()) @(compare ? common : files)));
    if (after) libraries = Args.parse(after, files);
    if (commands) command_files = Args.parse(commands, files);
    if (verb == "clones" && options["min-size"])
      clone_minimum = _clone_minimum(options["min-size"]);
    if (!clone_minimum ||
        !_add_inputs(
          inputs, subtrees, options.getdefault("inputs", NULL), <src>) ||
        (libraries &&
         !_add_inputs(
           inputs, subtrees, libraries["inputs"], datasets ? <lib> : <src>)) ||
        (command_files &&
         !_add_inputs(inputs, subtrees, command_files["inputs"], <commands>)))
      raise %(bad-arg);
  }
  catch %(bad-arg *detail): _usage_error(verb, rows, detail);
  String name = options.getdefault("NAME", NULL);
  String left = options.getdefault("LEFT", NULL);
  String right = options.getdefault("RIGHT", NULL);
  inputs.sort();
  CliRequest request = xcalloc(1, sizeof(struct CliRequest));
  request.command = <translate>;
  request.source_facts = verb == "walks";
  request.include_dirs = options["I"];
  if (libraries)
    request.include_dirs =
      %(@(request.include_dirs) @(libraries["I"].list()));
  if (command_files)
    request.include_dirs =
      %(@(request.include_dirs) @(command_files["I"].list()));
  Frontend frontend = Frontend.new(request);
  frontend.preprocessor_errors = _preprocessor_errors;
  frontend.prepare_meta(inputs);
  Context command = Context.open_isolated_named("x2c graph command");
  // Status 1 from `certify` means a violation.
  int status = 0, failed = verb == "certify" ? 2 : 1;
  try {
    List result = NULL;
    switch (verb) {
      case "certify": {
        int valid = 0;
        Map contracts = certify_contracts(options["contracts"], valid);
        if (!valid) status = 2;
        else result = certify_result(
          frontend, inputs, options["root"].list(), contracts, status);
        break;
      }
      case "clones":
        result = graph_clones(frontend, inputs, clone_minimum); break;
      case "field":
        result = _parse_field_units(frontend, inputs, left, right); break;
      case "field-sites":
        result = _parse_field_sites(frontend, inputs, left, right); break;
      case "sites":
        result = _parse_sites(frontend, inputs, name); break;
      case "walks": result = _parse_walk_units(frontend, inputs); break;
      case "tail-calls": result = _parse_tail_units(frontend, inputs); break;
      case "loop-allocations":
        result = _parse_loop_allocation_units(
          frontend, inputs,
          options["all"] ? INT_MAX : LOOP_ALLOCATION_LIMIT);
        break;
      case "lifetime-escapes": case "allocation-returns":
        result = _parse_lifetime_units(frontend, inputs, name); break;
      case "flows":
        result = _parse_flow_units(frontend, inputs, left, right); break;
      default: {
        List units = _parse_units(
          frontend, inputs, datasets ? subtrees : NULL);
        if (units) {
          Map attributes = datasets || verb == "structure" ? {} : NULL;
          List graph = _resolve_graph(units, attributes);
          if (datasets) _write_datasets(name, graph, attributes);
          result = datasets || verb == "graph" ? graph
                 : verb == "digest" ? _digest(graph)
                 : verb == "architecture" ? _architecture(graph)
                 : verb == "structure"
                 ? _structure(graph, attributes, _display_input(name))
                 : verb == "between"
                 ? _between(graph, _display_input(left), _display_input(right))
                 : compare ? _compare_result(
                   graph, left, right, options["TARGET"].list().sort())
                 : _focus(graph, name);
        }
        break;
      }
    }
    if (!result) status = failed;
    else if (!datasets)
      Stdout.printf("%s\n", result.repr());
  }
  catch %(not-found *): {
    Stderr.printf("x2c: error: graph: cannot find a compiler input\n");
    status = failed;
  }
  catch %(io-fail *): {
    Stderr.printf(
      datasets ? "x2c: error: graph: cannot read input or write datasets\n"
               : "x2c: error: graph: cannot read compiler support files\n"
    );
    status = failed;
  }
  catch %(incomplete *): {
    Stderr.printf("x2c: error: graph: incomplete compiler input\n");
    status = failed;
  }
  catch %(malformed *): {
    Stderr.printf("x2c: error: graph: malformed compiler input\n");
    status = failed;
  }
  command.close();
  return status;
}
