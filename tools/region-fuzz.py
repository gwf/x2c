#!/usr/bin/env python3
"""Optional fuzzer for the region check.

Generates x2c programs from the constructs docs/src/guide/regions.md covers,
asks `x2c translate --strict-regions` to accept or reject each one, and runs
the accepted ones against an AddressSanitizer build of the runtime. A program
that strict mode accepts and the sanitizer catches reading or writing ended
storage is an unsound acceptance.

The generator knows x2c only as source text. It reads no compiler source and
calls no compiler code, so the compiler cannot agree with it by construction.

    tools/region-fuzz.py runtime WORK          # sanitized runtime, once
    tools/region-fuzz.py run WORK --batches 50 # generate, check, run
    tools/region-fuzz.py check DIR             # oracle verdict for one program
    tools/region-fuzz.py reduce DIR            # shrink an unsound acceptance
    tools/region-fuzz.py emit B K DIR          # write case K of batch B alone

`run --certify` also asks `x2c graph certify` about each program. `run
--optimizer` also builds the accepted programs at -O2 and reports a program
whose run differs from its -O0 build.

No gate or Make target runs this tool.
"""

import argparse
import hashlib
import json
import os
import random
import re
import shutil
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# REGION_FUZZ_BUILD names another stage directory, such as a saved copy of
# the compiler a repair is compared against.
BUILD = Path(os.environ.get("REGION_FUZZ_BUILD", ROOT / "builds/0"))
X2C = BUILD / "x2c"
GRAPH = BUILD / "libexec/x2c-graph"
SANITIZE = ["-fsigned-char", "-g", "-fno-omit-frame-pointer",
            "-fsanitize=address,undefined", "-fno-sanitize-recover=all",
            "-Wno-invalid-pp-token", "-w"]
INCLUDES = ["-iquote", str(ROOT / "include/x2c"),
            "-iquote", str(BUILD / "lib")]
LIFETIME = {"heap-use-after-free", "use-after-poison",
            "stack-use-after-return", "stack-use-after-scope"}
REGION_CODES = {"region", "after-free", "bad-free"}

SUPPORT = r'''#pragma once
#include "x2c.x"

typedef struct Node {
  struct Node *next;
  int *ptr;
  Array items;
  Func fn;
  int n;
} *Node;

extern unsigned long wit_sum;
extern int fz_uniq;
void wit_int(int *p);
void wit_node(Node n);
void wit_var(Var v);
void wit_arr(Array a);
void wit_map(Map m);
void wit_buf(Buffer b);
void wit_list(List l);
void wit_str(String s);
void wit_fn(Func f);
$region.effect(wit_int, %(summary 0 ()));
$region.effect(wit_node, %(summary 0 ()));
$region.effect(wit_var, %(summary 0 ()));
$region.effect(wit_arr, %(summary 0 ()));
$region.effect(wit_map, %(summary 0 ()));
$region.effect(wit_buf, %(summary 0 ()));
$region.effect(wit_list, %(summary 0 ()));
$region.effect(wit_str, %(summary 0 ()));
$region.effect(wit_fn, %(summary 0 ()));

unsigned long wit_sum;
int fz_uniq;
static int wit_depth;

void wit_int(int *p) { if (p) wit_sum += (unsigned) *p; }

void wit_var(Var v) {
  if (wit_depth > 6) return;
  wit_depth++;
  if (v is <array>) wit_arr(v);
  else if (v is <map>) wit_map(v);
  else if (v is <buffer>) wit_buf(v);
  else if (v is <list>) wit_list(v);
  else if (v is <string>) wit_str(v);
  else if (v is <func>) wit_fn(v);
  else if (v is <long>) wit_sum += (unsigned long) v.integer();
  wit_depth--;
}

void wit_arr(Array a) {
  if (!a) return;
  wit_sum += a.len();
  foreach (Var item in a) wit_var(item);
}

void wit_map(Map m) {
  if (!m) return;
  wit_sum += m.len();
  foreach (Var (key, value) in m) { wit_var(key); wit_var(value); }
}

void wit_buf(Buffer b) {
  if (b) wit_sum += b.len() + (b.len() ? (unsigned char) b.str()[0] : 0);
}

void wit_list(List l) {
  for (int i = 0; l && i < 8; i++, l = l.cdr()) wit_var(l.car());
}

void wit_str(String s) {
  if (s) wit_sum += s.len() + (s.len() ? (unsigned char) s[0] : 0);
}

void wit_fn(Func f) { if (f) wit_sum += (unsigned long) f().int(); }

void wit_node(Node n) {
  for (int i = 0; n && i < 4; i++, n = n.next) {
    wit_sum += (unsigned) n.n;
    wit_int(n.ptr);
    wit_arr(n.items);
    wit_fn(n.fn);
  }
}
'''

CTYPE = {"arr": "Array", "map": "Map", "lst": "List", "var": "Var",
         "buf": "Buffer", "str": "String", "fn": "Func", "node": "Node",
         "ip": "int *", "scope": "Scope"}
WIT = {"arr": "wit_arr", "map": "wit_map", "lst": "wit_list",
       "var": "wit_var", "buf": "wit_buf", "str": "wit_str", "fn": "wit_fn",
       "node": "wit_node", "ip": "wit_int"}
ELEM = {"arr": ("arr", "long"), "lst": ("lst", "long"), "str": ("str", None),
        "fn": ("fn", None), "buf": ("buf", None)}
KINDS = ([("arr", "long")] * 4 + [("arr", e) for e in ELEM] +
         [("map", "long"), ("map", "arr"), ("map", "fn")] +
         [("lst", "long")] * 2 +
         [("lst", "arr"), ("lst", "str"), ("lst", "fn")] +
         [("var", "long"), ("var", "arr"), ("var", "lst"), ("var", "fn")] +
         [("buf", None)] * 2 + [("str", None)] * 2 + [("fn", None)] * 3 +
         [("node", None)] * 4 + [("ip", None)] * 3)
HANDLES = {"arr", "map", "lst", "var", "buf", "str", "fn"}
FREEABLE = {"arr", "buf", "node", "ip"}
MOVABLE = FREEABLE | {"map"}


def declare(kind, name):
    spelling = CTYPE[kind[0]]
    return spelling + name if spelling.endswith("*") else f"{spelling} {name}"


class Variable:
    def __init__(self, name, kind, nonnull, level, rdepth, **flags):
        self.name, self.kind, self.nonnull = name, kind, nonnull
        self.level, self.rdepth = level, rdepth
        self.role = flags.get("role")          # keep, out, ref, or None
        self.param = flags.get("param", False)
        self.nofree = flags.get("nofree", False)
        self.auto = flags.get("auto", False)
        self.state = "live"                    # a Scope local: live or ended
        self.freed = False


class Helper:
    def __init__(self, name, params, ret, ret_nonnull, bits=True):
        self.name, self.params, self.ret = name, params, ret
        self.ret_nonnull, self.bits = ret_nonnull, bits


class Case:
    """One generated program: provider helpers, consumer helpers, a root."""

    def __init__(self, rng, cid, profile, options):
        self.r, self.cid, self.profile, self.o = rng, cid, profile, options
        self.tags = set()
        self.pv, self.cs = [], []
        self.helpers, self.statics = [], []
        self.arena = profile == "strict" and rng.random() < 0.1
        self.nv, self.opener = 0, False

    # program

    def build(self):
        r = self.r
        if self.profile == "strict":
            choices = [("arr", "long"), ("node", None), ("lst", "long"),
                       ("fn", None), ("ip", None), ("buf", None)]
        else:
            choices = [("arr", "long"), ("lst", "long"), ("fn", None),
                       ("buf", None)]
        for kind in r.sample(choices, r.randint(0, 3)):
            name = f"g{self.cid}_{kind[0]}"
            self.cs.append(f"static {declare(kind, name)};")
            self.statics.append(Variable(name, kind, False, -1, 0))
        self.templates()
        for index in range(r.choice([0, 1, 1, 2, 2, 3])):
            self.function(index)
        self.function(None)
        return self

    def templates(self):
        r, prefix = self.r, f"p{self.cid}_"
        table = TEMPLATES if self.profile == "strict" else \
            [t for t in TEMPLATES if t[0] in CERTIFY_TEMPLATES]
        for name, kinds, text, contract, params, ret, nonnull in \
                r.sample(table, r.randint(0, 4)):
            if self.arena and name in ("move", "make_in"):
                continue
            kind = r.choice(kinds) if kinds else None
            values = {"P": prefix, "T": CTYPE[kind[0]] if kind else "",
                      "FRESH": FRESH.get(kind, "NULL")}
            for line in text.splitlines():
                self.pv.append(line.format(**values))
            for target, effect in contract:
                roll = r.random()
                if roll < self.o["weak"] and effect.startswith("(summary"):
                    effect = "(summary 0 ())"
                    self.tags.add("weak-contract")
                elif roll < self.o["weak"] + self.o["bare"]:
                    self.tags.add("nc-uncontracted")
                    continue
                self.pv.append(
                    f"$region.effect({prefix}{target}, %{effect});")
            for helper, helper_params, helper_ret, helper_nonnull in \
                    zip(*[iter(_flat(params, ret, nonnull))] * 4):
                resolve = lambda k: kind if k == "K" else k
                self.helpers.append(Helper(
                    prefix + helper,
                    [(resolve(k), role) for k, role in helper_params],
                    resolve(helper_ret), helper_nonnull, bits=False))
            self.opener = self.opener or name == "open"
            self.tags.add("tpl-" + name)

    def function(self, index):
        r = self.r
        root = index is None
        self.lines, self.blocks, self.ind = [], [[]], 1
        self.rdepth, self.inline, self.cond, self.skip = 0, [], 0, 0
        self.loop_level, self.simple, self.out_labels = None, False, []
        self.cond_levels = []
        self.label = 0
        params, text, ret = [], [], None
        self.ret_nonnull = True
        if not root:
            pool = [k for k in KINDS if self.kind_ok(k)]
            for _ in range(r.randint(0, 3)):
                kind = r.choice(pool)
                var = self.var(kind, True, param=True)
                params.append((kind, None))
                text.append(declare(kind, var.name))
            if r.random() < 0.3 and not self.arena:
                var = self.var(("scope", None), True, param=True, role="keep")
                params.append((("scope", None), "keep"))
                text.append(f"Scope *{var.name}")
            if r.random() < 0.2 and self.profile == "strict":
                kind = r.choice([("node", None), ("arr", "long"),
                                 ("lst", "long"), ("ip", None)])
                var = self.var(kind, True, param=True, role="out")
                params.append((kind, "out"))
                text.append(
                    f"{CTYPE[kind[0]]} *{var.name}".replace("* *", "**"))
            if r.random() < 0.15 and self.profile == "strict":
                kind = r.choice([("node", None), ("arr", "long"),
                                 ("lst", "long")])
                var = self.var(kind, False, param=True, role="ref")
                params.append((kind, "ref"))
                text.append(f"{CTYPE[kind[0]]} &{var.name}")
            if r.random() < 0.7:
                ret = r.choice(pool)
        self.ret, self.root = ret, root
        text.append("unsigned bits")
        name = f"case_{self.cid}" if root else f"h{self.cid}_{index}"
        result = "int" if root else (CTYPE[ret[0]] if ret else "void")
        head = ("" if root else "static ") + \
            f"{result} {name}({', '.join(text)}) {{".replace("* h", "*h")
        self.budget = r.randint(6, 16)
        self.body(self.budget)
        self.witness_all()
        if root:
            self.emit("return 0;")
        elif ret:
            value = self.expr(ret, bias="inner")
            self.ret_nonnull &= value[1]
            self.emit(f"return {value[0]};")
        self.cs.append(head)
        self.cs.extend(self.lines)
        self.cs.append("}")
        if not root:
            self.helpers.append(Helper(name, params, ret, self.ret_nonnull))

    def kind_ok(self, kind):
        return self.profile == "strict" or kind[0] in HANDLES

    # bookkeeping

    def emit(self, line):
        self.lines.append("  " * self.ind + line)

    def var(self, kind, nonnull, prefix="v", **flags):
        self.nv += 1
        var = Variable(f"{prefix}{self.nv}", kind, nonnull,
                       len(self.blocks) - 1, self.rdepth, **flags)
        self.blocks[-1].append(var)
        return var

    def visible(self, statics=True):
        found = [v for block in self.blocks for v in block]
        return found + self.statics if statics else found

    def values(self):
        return [v for v in self.visible()
                if v.role in (None, "ref") and v.kind[0] != "scope"]

    def pick(self, candidates, bias):
        if not candidates:
            return None
        if bias == "inner":
            weights = [(v.rdepth + 1) ** 2 for v in candidates]
        elif bias == "outer":
            weights = [1.0 / (v.rdepth + 1) ** 2 for v in candidates]
        else:
            weights = [1] * len(candidates)
        return self.r.choices(candidates, weights)[0]

    def bit(self):
        return f"bits & {1 << self.r.randint(0, 7)}"

    def conditional(self):
        return self.cond > 0 or self.skip > 0

    def slots(self):
        return [v for v in self.visible(False) if v.kind[0] == "scope" and
                v.state == "live"]

    def slot(self):
        var = self.pick(self.slots(), None)
        if not var:
            return None
        return var.name if var.role == "keep" else f"&{var.name}"

    # expressions

    def fresh(self, kind):
        r, (base, elem) = self.r, kind
        number = r.randint(1, 9)
        if base == "arr" and elem == "long":
            return f"[{number}]"
        if base == "lst" and elem == "long":
            return r.choice([f"cons({number}, NULL)", f"%({number} 2)"])
        if base in ("arr", "lst"):
            inner = self.pick([v for v in self.values() if v.nonnull and
                               v.kind == ELEM[elem]], "inner")
            if not inner:
                return None
            if base == "arr":
                return f"[{inner.name}]"
            return r.choice([f"cons({inner.name}, NULL)", f"%(${inner.name})"])
        if base == "var":
            return f"{number}L" if elem == "long" else None
        if base == "buf":
            return "Buffer.new(0)"
        if base == "str":
            return '%"s$(fz_uniq++)"'
        if base == "node":
            return "xcalloc(1, sizeof(struct Node))"
        if base == "ip":
            return "xcalloc(1, sizeof(int))"
        if base == "fn":
            return self.closure()
        return None

    def closure(self):
        r = self.r
        # A closure boxes each capture, and boxing a NULL handle raises.
        captured = [v for v in self.values()
                    if v.level >= 0 and v.kind[0] != "node" and
                    (v.nonnull or v.kind[0] == "ip")]
        if not captured:
            return None
        chosen = []
        for _ in range(r.randint(1, 3)):
            var = self.pick(captured, r.choice(["inner", None]))
            if var not in chosen:
                chosen.append(var)
        reads = ", ".join(f"{WIT[v.kind[0]]}({v.name})" for v in chosen)
        by_reference = ""
        if r.random() < 0.15 and self.profile == "strict" and \
                chosen[0].kind[0] != "map":
            by_reference = f" using &{chosen[0].name}"
            self.tags.add("ref-capture")
        self.tags.add("closure")
        return f"%!(){by_reference} => ({reads}, 1)"

    def projections(self, kind, need_nonnull):
        out = []
        for v in self.values():
            if not v.nonnull:
                continue
            base, elem = v.kind
            if base == "node":
                if not need_nonnull:
                    fields = {("node", None): "next", ("arr", "long"): "items",
                              ("fn", None): "fn", ("ip", None): "ptr"}
                    if kind in fields:
                        out.append((f"{v.name}.{fields[kind]}", False, True))
                if kind == ("ip", None):
                    out.append((f"&{v.name}.n", True, True))
            elif base in ("arr", "map", "lst") and elem != "long":
                if ELEM[elem] == kind:
                    read = {"arr": f"{v.name}[0]", "map": f'{v.name}["k"]',
                            "lst": f"{v.name}.car()"}[base]
                    out.append((read, True, True))
            if base == "lst" and kind == v.kind and not need_nonnull:
                out.append((f"{v.name}.cdr()", False, True))
            if base == "var" and elem != "long" and ELEM[elem] == kind:
                out.append((v.name, True, True))
            if base == "arr" and kind == ("lst", elem):
                out.append((v.name, True, True))
            if base == "lst" and kind == ("arr", elem):
                out.append((v.name, True, True))
            if base == "buf" and kind == ("str", None):
                out.append((v.name, True, True))
            if kind[0] == "var" and kind[1] != "long" and \
                    v.kind == ELEM[kind[1]]:
                out.append((v.name, True, True))
        return out

    def expr(self, kind, need_nonnull=False, bias="inner", fresh_ok=True,
             top=True):
        """(text, nonnull, nofree) for a value of `kind`."""
        r = self.r
        same = [v for v in self.values()
                if v.kind == kind and (v.nonnull or not need_nonnull)]
        projections = self.projections(kind, need_nonnull) if top else []
        calls = [h for h in self.helpers if h.ret == kind and
                 (h.ret_nonnull or not need_nonnull)] if top else []
        options = []
        if same:
            options.append(("var", 6))
        if len(same) >= 2 and top:
            options.append(("ternary", 1))
        if fresh_ok and kind[0] != "map":
            options.append(("fresh", 4))
        if projections:
            options.append(("projection", 3))
        if calls:
            options.append(("call", 3))
        if not need_nonnull and kind[0] != "var":
            options.append(("null", 1))
        r.shuffle(options)
        while options:
            choice = r.choices(options, [w for _, w in options])[0]
            options.remove(choice)
            if choice[0] == "var":
                var = self.pick(same, bias)
                return var.name, var.nonnull, var.nofree
            if choice[0] == "ternary":
                first, second = r.sample(same, 2)
                self.tags.add("ternary")
                return (f"({self.bit()} ? {first.name} : {second.name})",
                        first.nonnull and second.nonnull, True)
            if choice[0] == "fresh":
                text = self.fresh(kind)
                if text:
                    return text, True, False
            if choice[0] == "projection":
                return r.choice(projections)
            if choice[0] == "call":
                text = self.call(r.choice(calls))
                if text:
                    return text[0], text[1], True
            if choice[0] == "null":
                return "NULL", False, True
        return "NULL", False, True

    def call(self, helper):
        arguments, after = [], []
        for kind, role in helper.params:
            if kind == "bits":
                arguments.append("bits")
            elif role == "keep":
                slot = self.slot()
                if not slot:
                    return None
                arguments.append(slot)
            elif role in ("out", "ref"):
                var = self.pick([v for v in self.visible(False)
                                 if v.kind == kind and v.role is None and
                                 not v.param and not v.auto], "outer")
                if not var or (self.loop_level is not None and
                               var.level < self.loop_level):
                    return None
                arguments.append(f"&{var.name}" if role == "out" else var.name)
                after.append(var)
            else:
                value = self.expr(kind, need_nonnull=True, top=False)
                if value[0] == "NULL":
                    return None
                arguments.append(value[0])
        for var in after:
            var.nonnull, var.nofree = False, True
        if helper.bits:
            arguments.append("bits")
        self.tags.add("call")
        return f"{helper.name}({', '.join(arguments)})", helper.ret_nonnull

    # statements

    def body(self, count):
        for _ in range(count):
            if self.budget <= 0:
                break
            self.statement()

    def statement(self):
        table = SIMPLE if self.simple else STATEMENTS
        table = [row for row in table
                 if self.profile == "strict" or row[0] not in STRICT_ONLY]
        for _ in range(10):
            name = self.r.choices([n for n, _ in table],
                                  [w for _, w in table])[0]
            if getattr(self, "s_" + name)():
                self.budget -= 1
                return

    def s_declare(self):
        r = self.r
        kind = r.choice([k for k in KINDS if self.kind_ok(k)])
        base = kind[0]
        if base == "map" and r.random() < 0.7:
            inner = "1" if kind[1] == "long" else \
                self.expr(ELEM[kind[1]], need_nonnull=True, top=False)[0]
            if inner == "NULL":
                return False
            var = self.var(kind, True)
            self.emit(f"Map {var.name} = {{}};")
            self.emit(f'{var.name}["k"] = {inner};')
            return True
        if base == "ip" and r.random() < 0.4 and self.profile == "strict":
            self.nv += 1
            local = f"loc{self.nv}"
            if r.random() < 0.7:
                self.emit(f"int {local} = {r.randint(1, 9)};")
                var = self.var(kind, True, nofree=True)
                self.emit(f"int *{var.name} = &{local};")
            else:
                self.emit(f"int {local}[2] = {{1, 2}};")
                var = self.var(kind, True, nofree=True)
                self.emit(f"int *{var.name} = " +
                          r.choice([local, f"&{local}[1]"]) + ";")
            self.tags.add("frame-address")
            return True
        if base == "node" and r.random() < self.o["stack_struct"]:
            self.nv += 1
            record = f"sn{self.nv}"
            self.emit(f"struct Node {record} = {{0}};")
            var = self.var(kind, True, nofree=True)
            self.emit(f"Node {var.name} = &{record};")
            self.tags.add("nc-stack-struct")
            return True
        if base in ("arr", "buf") and r.random() < 0.15:
            text = self.fresh(kind)
            if not text:
                return False
            var = self.var(kind, True, auto=True)
            form = r.choice(["init", "decl"])
            self.emit(f"{declare(kind, var.name)} = auto {text};"
                      if form == "init"
                      else f"auto {declare(kind, var.name)} = {text};")
            self.tags.add("auto-local")
            return True
        text, nonnull, nofree = self.expr(kind)
        var = self.var(kind, nonnull, nofree=nofree)
        self.emit(f"{declare(kind, var.name)} = {text};")
        if text == "xcalloc(1, sizeof(int))":
            self.emit(f"*{var.name} = {r.randint(1, 9)};")
        if (base in FREEABLE and nonnull and not nofree and
                r.random() < 0.08 and self.profile == "strict"):
            self.emit(f"defer {self.free_text(var)};")
            var.auto = True
            self.tags.add("defer-free")
        return True

    def s_scope(self):
        if self.arena or len(self.slots()) > 2:
            return False
        var = self.var(("scope", None), False)
        self.emit(f"Scope {var.name} = NULL;")
        if self.r.random() < 0.3:
            self.emit(f"defer Scope.destroy({var.name});")
            var.auto = True
        self.tags.add("slot")
        return True

    def s_assign(self):
        target = self.pick([v for v in self.values()], "outer")
        if not target:
            return False
        looped = (self.loop_level is not None and
                  target.level < self.loop_level)
        text, nonnull, nofree = self.expr(
            target.kind, need_nonnull=looped and target.nonnull)
        if text == target.name:
            return False
        self.emit(f"{target.name} = {text};")
        target.nonnull = (target.nonnull and nonnull) if self.conditional() \
            or target.level < 0 else nonnull
        target.nofree = target.nofree or nofree
        if target.rdepth < self.rdepth:
            self.tags.add("outer-assign")
        return True

    def s_field(self):
        r = self.r
        node = self.pick([v for v in self.values()
                          if v.kind[0] == "node" and v.nonnull], "outer")
        if not node:
            return False
        field, kind = r.choice([("next", ("node", None)),
                                ("items", ("arr", "long")),
                                ("fn", ("fn", None)), ("ptr", ("ip", None))])
        self.emit(f"{node.name}.{field} = {self.expr(kind)[0]};")
        self.tags.add("field-store")
        return True

    def s_store(self):
        r = self.r
        holder = self.pick([v for v in self.values() if v.nonnull and
                            v.kind[0] in ("arr", "map", "buf", "ip")], "outer")
        if not holder:
            return False
        base, elem = holder.kind
        if base == "buf":
            self.emit(f'{holder.name}.write("z");')
            return True
        if base == "ip":
            self.emit(f"*{holder.name} = {r.randint(1, 9)};")
            return True
        value = str(r.randint(1, 9)) if elem == "long" else \
            self.expr(ELEM[elem], need_nonnull=True)[0]
        if value == "NULL":
            return False
        if base == "map":
            self.emit(f'{holder.name}["k"] = {value};')
        elif r.random() < 0.6:
            self.emit(f"{holder.name}.push({value});")
        else:
            self.emit(f"{holder.name}[0] = {value};")
        self.tags.add("container-store")
        return True

    def s_static(self):
        target = self.pick(self.statics, None)
        if not target:
            return False
        self.emit(f"{target.name} = {self.expr(target.kind)[0]};")
        self.tags.add("static-store")
        return True

    def s_out(self):
        target = self.pick([v for v in self.visible(False)
                            if v.role == "out"], None)
        if not target:
            return False
        self.emit(f"*{target.name} = {self.expr(target.kind)[0]};")
        self.tags.add("out-store")
        return True

    def s_witness(self):
        var = self.pick(self.values(), None)
        if not var:
            return False
        self.emit(f"{WIT[var.kind[0]]}({var.name});")
        return True

    def witness_some(self):
        for var in self.values():
            if self.r.random() < 0.5:
                self.emit(f"{WIT[var.kind[0]]}({var.name});")

    def witness_all(self):
        for var in self.values():
            if self.root or var.level >= 0:
                self.emit(f"{WIT[var.kind[0]]}({var.name});")

    def nested(self, count, region):
        """A body in a new C block."""
        self.blocks.append([])
        self.ind += 1
        self.rdepth += region
        self.body(count)
        self.rdepth -= region
        self.ind -= 1
        self.blocks.pop()

    def inline_body(self, count, closer):
        """A body in the current block, between an open and its close."""
        self.inline.append(closer)
        self.rdepth += 1
        self.body(count)
        self.rdepth -= 1
        self.inline.pop()

    def region_block(self, head, first, last, count):
        skip = self.skip
        self.out_labels.append([None, -1 if last else len(self.inline)])
        self.emit(head)
        self.ind += 1
        for line in first:
            self.emit(line)
        self.ind -= 1
        if last:
            self.blocks.append([])
            self.ind += 1
            self.inline.append(last)
            self.rdepth += 1
            self.body(count)
            self.rdepth -= 1
            self.inline.pop()
            self.emit(last)
            self.ind -= 1
            self.blocks.pop()
        else:
            self.nested(count, 1)
        self.emit("}")
        label = self.out_labels.pop()[0]
        if label:
            self.emit(f"{label}: ;")
        self.skip = skip

    def s_region(self):
        r = self.r
        if self.rdepth >= 3 or self.budget < 2:
            return False
        count = r.randint(1, 5)
        opener = "Scope.open_arena();" if self.arena and r.random() < 0.5 \
            else "Scope.open();"
        forms = ["auto", "scope-defer", "pool-defer", "slot-auto"]
        if self.profile == "strict":
            forms += ["scope-close", "scope-inline", "scope-inline",
                      "pool-close", "pool-inline", "slot-inline",
                      "helper-inline"]
        form = r.choice(forms)
        self.tags.add("region-" + form)
        if form == "auto":
            self.region_block("auto {", [], None, count)
        elif form == "scope-defer":
            self.region_block("{", [opener, "defer Scope.close();"], None,
                              count)
        elif form == "scope-close":
            self.region_block("{", [opener], "Scope.close();", count)
        elif form == "pool-defer":
            self.region_block("{", ["Pool.open();", "defer Pool.close();"],
                              None, count)
        elif form == "pool-close":
            self.region_block("{", ["Pool.open();"], "Pool.close();", count)
        elif form == "slot-auto":
            slot = self.slot()
            if not slot:
                return False
            self.region_block(f"auto ({slot}) {{", [], None, count)
        elif form in ("scope-inline", "pool-inline", "slot-inline",
                      "helper-inline"):
            if self.simple:
                return False
            if form == "scope-inline":
                first, last = opener, "Scope.close();"
            elif form == "pool-inline":
                first, last = "Pool.open();", "Pool.close();"
            elif form == "helper-inline":
                prefix = f"p{self.cid}_"
                if not self.opener:
                    return False
                first, last = f"{prefix}open();", f"{prefix}close();"
            else:
                slot = self.slot()
                if not slot:
                    return False
                first, last = f"Scope.push({slot});", "Scope.pop();"
            self.emit(first)
            self.inline_body(count, last)
            self.emit(last)
        self.witness_some()
        return True

    def s_if(self):
        if self.budget < 2 or len(self.blocks) > 5:
            return False
        self.emit(f"if ({self.bit()}) {{")
        self.cond += 1
        self.cond_levels.append(len(self.blocks))
        self.nested(self.r.randint(1, 3), 0)
        if self.r.random() < 0.4:
            self.emit("} else {")
            self.nested(self.r.randint(1, 3), 0)
        self.cond_levels.pop()
        self.cond -= 1
        self.emit("}")
        self.tags.add("branch")
        return True

    def s_loop(self):
        if self.budget < 2 or len(self.blocks) > 5 or \
                self.loop_level is not None:
            return False
        self.nv += 1
        index = f"i{self.nv}"
        self.emit(f"for (int {index} = 0; {index} < 2; {index}++) {{")
        self.cond += 1
        self.cond_levels.append(len(self.blocks))
        self.loop_level = len(self.blocks)
        self.nested(self.r.randint(1, 3), 0)
        self.loop_level = None
        self.cond_levels.pop()
        self.cond -= 1
        self.emit("}")
        self.tags.add("loop")
        return True

    def s_block(self):
        if self.budget < 2 or len(self.blocks) > 5:
            return False
        self.emit("{")
        self.nested(self.r.randint(1, 3), 0)
        self.emit("}")
        self.witness_some()
        return True

    def s_goto(self):
        if self.simple or self.loop_level is not None:
            return False
        self.label += 1
        label = f"L{self.cid}_{self.nv}_{self.label}"
        self.emit(f"if ({self.bit()}) goto {label};")
        self.simple, self.skip = True, self.skip + 1
        self.body(self.r.randint(1, 2))
        self.simple, self.skip = False, self.skip - 1
        self.emit(f"{label}: ;")
        self.tags.add("goto")
        return True

    def s_goto_out(self):
        if not self.out_labels or self.loop_level is not None or self.simple:
            return False
        slot = self.out_labels[-1]
        if slot[1] != len(self.inline):
            return False
        if not slot[0]:
            self.label += 1
            slot[0] = f"L{self.cid}_{self.nv}_{self.label}"
        self.emit(f"if ({self.bit()}) goto {slot[0]};")
        self.skip += 1
        self.tags.add("goto-out")
        return True

    def free_text(self, var):
        if var.kind[0] in ("arr", "buf"):
            return f"{var.name}.free()"
        return self.r.choice(["xfree", "Scope.free"]) + f"({var.name})"

    def release_context(self, var):
        """Whether a release of `var` here is allowed, tagging its context."""
        if self.loop_level is not None and var.level < self.loop_level:
            return False
        if self.skip or (self.cond_levels and
                         var.level < self.cond_levels[-1]):
            if self.r.random() > self.o["branch_release"]:
                return False
            self.tags.add("nc-branch-release")
        elif var.level < len(self.blocks) - 1:
            self.tags.add("release-in-block")
        return True

    def s_free(self):
        var = self.pick([v for v in self.values() if v.nonnull and
                         not v.nofree and not v.auto and not v.freed and
                         v.level >= 0 and v.kind[0] in FREEABLE], None)
        if not var or not self.release_context(var):
            return False
        self.emit(f"{self.free_text(var)};")
        var.freed = True
        self.tags.add("free")
        return True

    def s_move(self):
        var = self.pick([v for v in self.values() if v.nonnull and
                         v.level >= 0 and not v.freed and
                         (v.kind[0] in ("lst", "str") or
                          (v.kind[0] in MOVABLE and not v.nofree))], "inner")
        if not var:
            return False
        base = var.kind[0]
        if base in ("lst", "str"):
            self.emit(f"{var.name}.promote();")
            self.tags.add("promote")
            return True
        slot = self.slot()
        if not slot or self.arena or var.auto:
            return False
        if base in ("node", "ip"):
            self.emit(f"Scope.move({var.name}, {slot});")
        else:
            self.emit(f"{var.name}.move_to({slot});")
        self.tags.add("move")
        return True

    def s_destroy(self):
        var = self.pick([v for v in self.slots()
                         if v.role is None and not v.auto], None)
        if not var or not self.release_context(var):
            return False
        self.emit(f"Scope.destroy({var.name});")
        if self.r.random() < 0.3:
            self.emit(f"{var.name} = NULL;")
        else:
            var.state = "ended"
        self.tags.add("destroy")
        return True

    def s_call(self):
        r = self.r
        if not self.helpers:
            return False
        helper = r.choice(self.helpers)
        called = self.call(helper)
        if not called:
            return False
        text, nonnull = called
        if not helper.ret or r.random() < 0.15:
            self.emit(f"{text};")
            return True
        roll = r.random()
        target = self.pick([v for v in self.values()
                            if v.kind == helper.ret], "outer")
        if roll < 0.3 and target and not (
                self.loop_level is not None and
                target.level < self.loop_level and not nonnull):
            self.emit(f"{target.name} = {text};")
            target.nonnull = (target.nonnull and nonnull) \
                if self.conditional() or target.level < 0 else nonnull
            target.nofree = True
        elif roll < 0.4:
            self.emit(f"{WIT[helper.ret[0]]}({text});")
        else:
            var = self.var(helper.ret, nonnull, nofree=True)
            self.emit(f"{declare(helper.ret, var.name)} = {text};")
        return True

    def s_defer(self):
        r = self.r
        var = self.pick(self.values(), "inner")
        if not var:
            return False
        nodes = [v for v in self.values()
                 if v.kind[0] == "node" and v.nonnull]
        if nodes and r.random() < 0.3:
            self.emit(f"defer {r.choice(nodes).name}.next = NULL;")
        elif self.statics and r.random() < 0.3:
            self.emit(f"defer {r.choice(self.statics).name} = NULL;")
        else:
            self.emit(f"defer {WIT[var.kind[0]]}({var.name});")
        self.tags.add("defer")
        return True

    def s_return(self):
        if len(self.blocks) < 2 and not self.inline:
            return False
        self.emit(f"if ({self.bit()}) {{")
        self.ind += 1
        for closer in reversed(self.inline):
            self.emit(closer)
        if self.root:
            self.emit("return 0;")
        elif self.ret:
            value = self.expr(self.ret, bias="inner")
            self.ret_nonnull &= value[1]
            self.emit(f"return {value[0]};")
        else:
            self.emit("return;")
        self.ind -= 1
        self.emit("}")
        self.tags.add("early-return")
        return True

    def s_with(self):
        target = self.pick(self.statics, None)
        if not target or self.budget < 2:
            return False
        self.emit(f"with ({target.name} = {self.expr(target.kind)[0]}) {{")
        self.nested(self.r.randint(1, 2), 0)
        self.emit("}")
        self.tags.add("with")
        return True


def _flat(params, ret, nonnull):
    """Template helper rows as (name, params, ret, nonnull) in one list."""
    rows = []
    for name in params:
        rows += [name, params[name], ret.get(name), nonnull.get(name, False)]
    return rows


FRESH = {("arr", "long"): "[1]",
         ("node", None): "xcalloc(1, sizeof(struct Node))",
         ("lst", "long"): "cons(1, NULL)", ("buf", None): "Buffer.new(0)"}
A, N, L, F, B, IP = (("arr", "long"), ("node", None), ("lst", "long"),
                     ("fn", None), ("buf", None), ("ip", None))
AA, LA = ("arr", "arr"), ("lst", "arr")
KEEP = (("scope", None), "keep")

# name, kinds for K, source, contracts, helper params, results, nonnull
TEMPLATES = [
    ("id", [A, N, L, F, B, IP], "{T} {P}id({T} x) => x;",
     [("id", "(summary 0 ((0 return)))")],
     {"id": [("K", None)]}, {"id": "K"}, {"id": True}),
    ("pick", [A, N, L, F, B],
     "{T} {P}pick({T} a, {T} b, unsigned bits) => bits & 1 ? a : b;",
     [("pick", "(summary 0 ((0 return) (1 return)))")],
     {"pick": [("K", None), ("K", None), ("bits", None)]}, {"pick": "K"},
     {"pick": True}),
    ("link", None,
     "void {P}link(Node holder, Node item) {{ holder.next = item; }}",
     [("link", "(summary 0 ((1 (raw 0))))")],
     {"link": [(N, None), (N, None)]}, {}, {}),
    ("push", None,
     "void {P}push(Array holder, Array item) {{ holder.push(item); }}",
     [("push", "(summary 0 ((1 (param 0))))")],
     {"push": [(AA, None), (A, None)]}, {}, {}),
    ("stash", [A, N, L, F, B, IP],
     "static {T} {P}kept;\n"
     "void {P}stash({T} x) {{ {P}kept = x; }}\n"
     "{T} {P}stashed(void) => {P}kept;",
     [("stash", "(summary 0 ((0 static)))"), ("stashed", "(summary 0 ())")],
     {"stash": [("K", None)], "stashed": []}, {"stashed": "K"}, {}),
    ("out", [A, N, L],
     "void {P}out({T} *out, {T} x) {{ *out = x; }}",
     [("out", "(summary 0 ((1 (raw 0))))")],
     {"out": [("K", "out"), ("K", None)]}, {}, {}),
    ("next", None, "Node {P}next(Node n) => n.next;",
     [("next", "(summary 0 ((0 return)))")],
     {"next": [(N, None)]}, {"next": N}, {}),
    ("first", None, "Array {P}first(Array a) => a[0];",
     [("first", "(summary 0 (((element 0) return)))")],
     {"first": [(AA, None)]}, {"first": A}, {"first": True}),
    ("fill", None,
     "void {P}fill(Node holder) {{\n"
     "  holder.next = xcalloc(1, sizeof(struct Node));\n"
     "}}",
     [("fill", "(summary 0 ())")], {"fill": [(N, None)]}, {}, {}),
    ("closure", None, "Func {P}closure(Array a) => %!() => (wit_arr(a), 1);",
     [("closure", "(summary 1 ((0 result)))")],
     {"closure": [(A, None)]}, {"closure": F}, {"closure": True}),
    ("wrap", None, "Array {P}wrap(Array x) => [x];",
     [("wrap", "(summary 1 ((0 result)))")],
     {"wrap": [(A, None)]}, {"wrap": AA}, {"wrap": True}),
    ("cons", None, "List {P}cons(Array x, List rest) => cons(x, rest);",
     [("cons", "(summary 2 ((0 result) (1 result)))")],
     {"cons": [(A, None), (LA, None)]}, {"cons": LA}, {"cons": True}),
    ("drop", None, "void {P}drop(Array a) {{ a.free(); }}",
     [("drop", "(free)")], {"drop": [(A, None)]}, {}, {}),
    ("move", None,
     "void {P}move(Node n, Scope *keep) {{ Scope.move(n, keep); }}",
     [("move", "(move)")], {"move": [(N, None), KEEP]}, {}, {}),
    ("make_in", None,
     "Node {P}make_in(Scope *keep) {{\n"
     "  return Scope.calloc_in(keep, 1, sizeof(struct Node));\n"
     "}}",
     [("make_in", "(alloc slot)")], {"make_in": [KEEP]}, {"make_in": N},
     {"make_in": True}),
    ("make", [A, N, L, B], "{T} {P}make(void) => {FRESH};",
     [("make", "(alloc)")], {"make": []}, {"make": "K"}, {"make": True}),
    ("keep_ptr", None,
     "void {P}keep_ptr(Node holder, int *p) {{ holder.ptr = p; }}",
     [("keep_ptr", "(summary 0 ((1 (raw 0))))")],
     {"keep_ptr": [(N, None), (IP, None)]}, {}, {}),
    ("addr", None, "int *{P}addr(Node n) => &n.n;",
     [("addr", "(summary 0 ((0 return)))")],
     {"addr": [(N, None)]}, {"addr": IP}, {"addr": True}),
    ("items", None, "Array {P}items(Node n) => n.items;",
     [("items", "(summary 0 ((0 return)))")],
     {"items": [(N, None)]}, {"items": A}, {}),
    ("open", None,
     "void {P}open(void) {{ Scope.open(); }}\n"
     "void {P}close(void) {{ Scope.close(); }}",
     [("open", "(open scope)"), ("close", "(close scope)")],
     {}, {}, {}),
]
CERTIFY_TEMPLATES = {"id", "pick", "push", "stash", "closure", "wrap", "cons",
                     "drop", "make"}

STATEMENTS = [("declare", 28), ("assign", 15), ("field", 8), ("store", 8),
              ("static", 5), ("out", 4), ("witness", 5), ("region", 16),
              ("if", 6), ("loop", 2), ("block", 2), ("goto", 2),
              ("goto_out", 2), ("free", 3), ("move", 6), ("destroy", 3),
              ("call", 9), ("defer", 3), ("return", 2), ("with", 1),
              ("scope", 4)]
SIMPLE = [("assign", 10), ("field", 5), ("store", 5), ("static", 3),
          ("witness", 2), ("free", 2), ("move", 3)]
STRICT_ONLY = {"field", "out", "goto", "goto_out", "free", "destroy",
               "return", "with"}
OPTIONS = {"weak": 0.08, "bare": 0.03, "stack_struct": 0.03,
           "branch_release": 0.15}


def write_units(directory, cases):
    """Write support, provider, consumer, and main units for `cases`.
    Returns the line ranges of each case in the provider and consumer."""
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "support.x").write_text(SUPPORT)
    spans = {"pv.x": [], "cs.x": []}
    for unit, include in (("pv.x", "support.x"), ("cs.x", "pv.x")):
        lines = ["#pragma once", f'#include "{include}"'] if unit == "pv.x" \
            else [f'#include "{include}"']
        for case in cases:
            start = len(lines) + 1
            lines.extend(case.pv if unit == "pv.x" else case.cs)
            spans[unit].append((start, len(lines), case.cid))
        (directory / unit).write_text("\n".join(lines) + "\n")
    main = ['#include "x2c.x"', "extern unsigned long wit_sum;"]
    main += [f"int case_{c.cid}(unsigned bits);" for c in cases]
    main += ["int main(int argc, char **argv) {",
             "  unsigned bits = argc > 1",
             "    ? (unsigned) strtoul(argv[1], NULL, 0) : 0;",
             "  for (int i = 2; i < argc; i++) {",
             "    int id = atoi(argv[i]);",
             "    Scope.open();",
             "    Pool.open();",
             "    switch (id) {"]
    main += [f"      case {c.cid}: case_{c.cid}(bits); break;" for c in cases]
    main += ["    }", "    Pool.close();", "    Scope.close();",
             '    printf("%d %lu\\n", id, wit_sum);', "  }", "  return 0;",
             "}"]
    (directory / "main.x").write_text("\n".join(main) + "\n")
    return spans


def generate(seed, batch, index, profile):
    rng = random.Random(f"{seed}:{batch}:{index}:{profile}")
    return Case(rng, index, profile, OPTIONS).build()


DIAGNOSTIC = re.compile(r"^(?:.*/)?(\w+\.x):(\d+):\d+: ([\w-]+): (.*)$")


def translate(directory, units, strict, out):
    """Diagnostics as (unit, line, code, message) and the exit status."""
    command = [str(X2C), "translate", "-q", "--no-deps", "-j", "1",
               "--out-dir", out] + (["--strict-regions"] if strict else [])
    done = subprocess.run(command + units, cwd=directory, text=True,
                          capture_output=True)
    rows = []
    for line in done.stderr.splitlines():
        match = DIAGNOSTIC.match(line)
        if match:
            rows.append((match[1], int(match[2]), match[3], match[4]))
    return rows, done.returncode, done.stderr


def owner(spans, unit, line):
    for start, end, cid in spans.get(unit, []):
        if start <= line <= end:
            return cid
    return None


def build(directory, runtime, optimize="-O0", cc="cc", name="prog"):
    command = [cc, optimize] + SANITIZE + INCLUDES + \
        ["-iquote", "out", "out/support.c", "out/pv.c", "out/cs.c",
         "out/main.c", str(runtime / "libx2c-san.a"), "-lm", "-o", name]
    return subprocess.run(command, cwd=directory, text=True,
                          capture_output=True)


RUN_ENV = dict(os.environ,
               ASAN_OPTIONS="detect_leaks=0:detect_stack_use_after_return=1:"
                            "halt_on_error=1:abort_on_error=0",
               UBSAN_OPTIONS="halt_on_error=1")


def execute(directory, bits, ids, name="prog"):
    """(status, report kind, detail) of one run."""
    try:
        done = subprocess.run([f"./{name}", str(bits)] + [str(i) for i in ids],
                              cwd=directory, text=True, capture_output=True,
                              env=RUN_ENV, timeout=30)
    except subprocess.TimeoutExpired:
        return "invalid", "timeout", ""
    if done.returncode == 0:
        return "clean", None, done.stdout
    match = re.search(r"AddressSanitizer: ([^\n]+)", done.stderr)
    report = match[1] if match else ""
    kind = report.split()[0] if report else ""
    if report.startswith("attempting double-free"):
        kind = "double-free"
    elif report.startswith("attempting free on address"):
        kind = "invalid-free"
    if kind in LIFETIME | {"double-free", "invalid-free"}:
        return "unsound", kind, done.stderr[:3000]
    reason = kind or "exit"
    return "invalid", reason, done.stderr[-600:]


def optimizer_differences(directory, runtime, patterns, ids):
    """{case id: bits} for each case whose run differs between -O0 and -O2
    builds of the same generated C, or None when -O2 does not build."""
    if build(directory, runtime, "-O2", name="prog2").returncode != 0:
        return None
    differ = {}
    for bits in patterns:
        pending = [cid for cid in ids if cid not in differ]
        if not pending or execute(directory, bits, pending) == \
                execute(directory, bits, pending, "prog2"):
            continue
        for cid in pending:
            if execute(directory, bits, [cid]) != \
                    execute(directory, bits, [cid], "prog2"):
                differ[cid] = bits
    return differ


def bit_patterns(seed, batch):
    rng = random.Random(f"bits:{seed}:{batch}")
    return [0, 255, rng.randint(1, 254), rng.randint(1, 254)]


def check_directory(directory, runtime, patterns, certify=False,
                    accepted_only=False):
    """The oracle's verdict for one standalone program directory."""
    directory = Path(directory)
    shutil.rmtree(directory / "out", ignore_errors=True)
    units = ["support.x", "pv.x", "cs.x", "main.x"]
    ids = [int(m) for m in re.findall(r"case (\d+):",
                                      (directory / "main.x").read_text())]
    rows, status, _ = translate(directory, units, True, "out")
    verdict = {"accepted": status == 0, "kind": None, "bits": None,
               "diagnostics": rows}
    if certify:
        verdict["certify"] = certify_units(directory, ids)
    if status != 0:
        if accepted_only:
            return verdict
        _, plain, text = translate(directory, units, False, "out")
        if plain != 0:
            verdict["error"] = text[-400:]
            return verdict
    if build(directory, runtime).returncode != 0:
        verdict["error"] = "cc failed"
        return verdict
    for bits in patterns:
        state, kind, detail = execute(directory, bits, ids)
        if state == "unsound":
            verdict.update(kind=kind, bits=bits, detail=detail)
            break
        if state == "invalid":
            verdict.update(invalid=kind, bits=bits, detail=detail)
    return verdict


# certify


def parse_sexp(text):
    tokens = re.findall(r'\(|\)|"(?:[^"\\]|\\.)*"|[^\s()]+', text)
    stack = [[]]
    for token in tokens:
        if token == "(":
            stack.append([])
        elif token == ")":
            done = stack.pop()
            stack[-1].append(done)
        else:
            stack[-1].append(token.strip('"'))
    return stack[0][0] if stack[0] else []


def certify_units(directory, ids):
    """Per-case certify status: proved, violation, or incomplete."""
    command = [str(GRAPH), "certify"]
    for cid in ids:
        command += ["--root", f"case_{cid}"]
    done = subprocess.run(command + ["pv.x", "cs.x"], cwd=directory,
                          text=True, capture_output=True)
    if done.returncode == 2:
        return {cid: "error" for cid in ids}
    tree = parse_sexp(done.stdout)
    status = {cid: "proved" for cid in ids}

    def blame(rows, verdict):
        for row in rows:
            targets = [t for t in (row[1] if row and isinstance(row[1], list)
                                   else []) if isinstance(t, list)]
            if row and row[0] == "finding":
                targets = [row[1]]
            name = targets[0][2] if targets and len(targets[0]) > 2 else ""
            match = re.match(r"(?:case_|h|p)(\d+)", name)
            hit = [int(match[1])] if match else ids
            for cid in hit:
                if cid in status and status[cid] != "violation":
                    status[cid] = verdict

    for section in tree[1:] if tree else []:
        if isinstance(section, list) and section:
            if section[0] == "violations":
                blame(section[1:], "violation")
            elif section[0] == "obstacles":
                blame(section[1:], "incomplete")
    return status


# batches


def run_batch(job):
    seed, batch, count, work, profile, runtime, keep, certify, optimize = job
    work, runtime = Path(work), Path(runtime)
    directory = work / f"b{batch}"
    shutil.rmtree(directory, ignore_errors=True)
    cases = [generate(seed, batch, k, profile) for k in range(count)]
    rows = {c.cid: {"id": f"{seed}-{batch}-{c.cid}", "tags": sorted(c.tags),
                    "status": "rejected", "lines": len(c.cs) + len(c.pv)}
            for c in cases}
    units = ["support.x", "pv.x", "cs.x", "main.x"]
    # The compiler stops listing errors after a fixed count, so rejected
    # cases leave the batch until strict mode accepts the units whole.
    active = list(cases)
    for _ in range(count + 1):
        spans = write_units(directory, active)
        dropped = set()
        for unit in ("pv.x", "cs.x"):
            found, status, text = translate(directory, [unit], True, "strict")
            for name, line, code, message in found:
                cid = owner(spans, name, line)
                dropped.add(cid)
                if cid is not None and code not in REGION_CODES:
                    rows[cid].update(status="generator-error", detail=message)
            if status != 0 and not found:
                dropped.add(None)
        if None in dropped:
            for case in active:
                rows[case.cid].update(status="generator-error",
                                      detail=text[-300:])
            return list(rows.values())
        if not dropped:
            break
        active = [c for c in active if c.cid not in dropped]
    accepted = [c.cid for c in active]
    for cid in accepted:
        rows[cid]["status"] = "accepted"
    if accepted and translate(directory, units, True, "out")[1] != 0:
        for cid in accepted:
            rows[cid]["status"] = "generator-error"
        accepted = []
    if certify and active:
        for cid, verdict in certify_units(
                directory, [c.cid for c in active]).items():
            rows[cid]["certify"] = verdict
        accepted = [c.cid for c in active
                    if c.cid in accepted or
                    rows[c.cid].get("certify") == "proved"]
    if accepted:
        if build(directory, runtime).returncode != 0:
            for cid in accepted:
                rows[cid]["status"] = "generator-error"
                rows[cid]["detail"] = "cc failed"
            return list(rows.values())
        for bits in bit_patterns(seed, batch):
            pending = [cid for cid in accepted
                       if "kind" not in rows[cid] and
                       "invalid" not in rows[cid]]
            if not pending or execute(directory, bits, pending)[0] == "clean":
                continue
            for cid in pending:
                state, kind, detail = execute(directory, bits, [cid])
                if state == "unsound":
                    rows[cid].update(kind=kind, bits=bits)
                elif state == "invalid":
                    rows[cid].update(invalid=kind, bits=bits,
                                     detail=detail[-200:])
    if optimize and accepted:
        clean = [cid for cid in accepted if "kind" not in rows[cid] and
                 "invalid" not in rows[cid]]
        differ = optimizer_differences(directory, runtime,
                                       bit_patterns(seed, batch), clean)
        for cid in clean:
            if differ is None:
                rows[cid].update(status="generator-error",
                                 detail="cc -O2 failed")
            elif cid in differ:
                rows[cid].update(status="optimizer-difference",
                                 bits=differ[cid])
                target = work / "optimizer" / rows[cid]["id"]
                shutil.rmtree(target, ignore_errors=True)
                write_units(target, [c for c in cases if c.cid == cid])
                (target / "meta.json").write_text(json.dumps(rows[cid]))
    for cid in accepted:
        row = rows[cid]
        if "invalid" in row:
            row["status"] = "invalid"
        elif "kind" in row:
            target = work / "found" / row["id"]
            shutil.rmtree(target, ignore_errors=True)
            write_units(target, [c for c in cases if c.cid == cid])
            verdict = check_directory(target, runtime, [row["bits"]],
                                      certify=certify)
            alone = verdict.get("certify", {}).get(cid)
            row["standalone"] = bool(verdict["accepted"] and verdict["kind"])
            row["certify_standalone"] = alone
            (target / "meta.json").write_text(json.dumps(row))
            if row["status"] == "accepted" and row["standalone"]:
                row["status"] = "unsound"
            elif row["status"] == "accepted":
                row["status"] = "unsound-batch-only"
            if row.get("certify") == "proved" and verdict["kind"] and \
                    alone == "proved":
                row["certify_unsound"] = True
            shutil.rmtree(target / "out", ignore_errors=True)
            for name in ("prog", "prog.dSYM"):
                path = target / name
                if path.is_dir():
                    shutil.rmtree(path)
                elif path.exists():
                    path.unlink()
    if not keep:
        shutil.rmtree(directory, ignore_errors=True)
    return list(rows.values())


def command_run(args):
    work = Path(args.work).resolve()
    runtime = work / "runtime"
    if not (runtime / "libx2c-san.a").exists():
        sys.exit(f"no sanitized runtime: run '{sys.argv[0]} runtime {work}'")
    jobs = [(args.seed, batch, args.cases, str(work), args.profile,
             str(runtime), args.keep, args.certify, args.optimizer)
            for batch in range(args.first, args.first + args.batches)]
    totals = {}
    log = (work / f"results-{args.profile}-{args.seed}.jsonl").open("a")
    with ProcessPoolExecutor(args.jobs) as pool:
        for done, rows in enumerate(pool.map(run_batch, jobs), 1):
            for row in rows:
                log.write(json.dumps(row) + "\n")
                totals[row["status"]] = totals.get(row["status"], 0) + 1
                if "certify" in row:
                    key = "certify-" + row["certify"]
                    totals[key] = totals.get(key, 0) + 1
                if row.get("certify_unsound"):
                    totals["certify-unsound"] = \
                        totals.get("certify-unsound", 0) + 1
            log.flush()
            if done % 10 == 0 or done == len(jobs):
                print(done, json.dumps(totals, sort_keys=True), flush=True)


# sanitized runtime


POOL_PATCHES = [
    (r"(static void \* \w+____take_slot\([^)]*\)\{\n  void \* slot = "
     r"block -> free;\n  if\(slot\)\{\n)",
     r"\1    __asan_unpoison_memory_region(slot, "
     r"CLASS_SIZES[class_index]);\n"),
    (r"(  block -> used \+= (\w+pool_class_sizes)\[class_index\];\n)"
     r"(  return slot;)",
     r"\1  __asan_unpoison_memory_region(slot, \2[class_index]);\n\3"),
    (r"(static void \w+____reset\([^)]*\)\{\n.*?memset\(block -> keep, 0, "
     r"sizeof block -> keep\);\n)",
     r"\1  __asan_poison_memory_region((char *) block + 64, "
     r"block -> bytes - 64);\n"),
    # The runtime rebuilds a block's free list over slots already freed.
    (r"(static void \w+____push_free\([^)]*\)\{\n)"
     r"(  \*\(void \* \*\) slot = block -> free;\n"
     r"  block -> free = slot;\n)",
     r"\1  __asan_unpoison_memory_region(slot, sizeof(void *));\n\2"
     r"  __asan_poison_memory_region(slot, "
     r"CLASS_SIZES[block -> class_index]);\n"),
]


def poison_pool(source):
    """A copy of the generated pool.c that poisons released pool slots, so
    the sanitizer sees a read of a pooled value after Pool.close. The
    runtime keeps released pool blocks in a depot and has no such hooks."""
    sizes = re.search(r"\w+pool_class_sizes", source)
    for pattern, replacement in POOL_PATCHES:
        replacement = replacement.replace("CLASS_SIZES", sizes[0])
        source, count = re.subn(pattern, replacement, source, count=1,
                                flags=re.S)
        if count != 1:
            return None
    return "#include <sanitizer/asan_interface.h>\n" + source


def compile_member(job):
    source, target = job
    return subprocess.run(["cc", "-O1"] + SANITIZE + INCLUDES +
                          ["-c", source, "-o", target]).returncode


def command_runtime(args):
    work = Path(args.work).resolve()
    runtime = work / "runtime"
    objects = runtime / "objects"
    objects.mkdir(parents=True, exist_ok=True)
    listing = subprocess.run(["ar", "-t", str(BUILD / "libx2c.a")],
                             text=True, capture_output=True, check=True)
    members = [m for m in listing.stdout.splitlines()
               if not m.startswith("__")]
    jobs = []
    for member in members:
        source = BUILD / "lib" / (member[:-2] + ".c")
        if member == "pool.o" and not args.no_pool_poison:
            patched = poison_pool(source.read_text())
            if patched is None:
                print("pool poisoning does not apply to this pool.c; "
                      "Pool.open brackets are not observed", file=sys.stderr)
            else:
                source = runtime / "pool.c"
                source.write_text(patched)
        jobs.append((str(source), str(objects / member)))
    with ProcessPoolExecutor(args.jobs) as pool:
        if any(pool.map(compile_member, jobs)):
            sys.exit("runtime compilation failed")
    archive = runtime / "libx2c-san.a"
    archive.unlink(missing_ok=True)
    subprocess.run(["ar", "rcs", str(archive)] +
                   [str(objects / m) for m in members], check=True)
    subprocess.run(["ranlib", str(archive)], check=True)
    print(archive)


# standalone programs


def command_emit(args):
    case = generate(args.seed, args.batch, args.case, args.profile)
    write_units(Path(args.directory), [case])
    print(json.dumps({"tags": sorted(case.tags)}))


def command_check(args):
    runtime = Path(args.runtime).resolve()
    patterns = [args.bits] if args.bits is not None else [0, 255, 85, 170]
    verdict = check_directory(args.directory, runtime, patterns,
                              certify=args.certify)
    verdict.pop("detail", None) if not args.verbose else None
    print(json.dumps(verdict, indent=1))


# reducer


class Node:
    """A line, or a block with a head line, children, an optional `} else {`
    line with its own children, and a closing line."""

    def __init__(self, head, block=False):
        self.head, self.children = head, [] if block else None
        self.middle, self.other, self.tail = None, None, None


def parse_lines(lines):
    root = Node(None, True)
    stack, current, into = [], root, root.children
    for line in lines:
        text = line.strip()
        if text.startswith("}") and text.endswith("{") and stack:
            current.middle, current.other = line, []
            into = current.other
        elif text.startswith("}") and stack:
            current.tail = line
            current, into = stack.pop()
        elif text.endswith("{"):
            node = Node(line, True)
            into.append(node)
            stack.append((current, into))
            current, into = node, node.children
        else:
            into.append(Node(line))
    return root


def render(node, out):
    if node.head is not None:
        out.append(node.head)
    for child in node.children or []:
        render(child, out)
    if node.middle is not None:
        out.append(node.middle)
        for child in node.other:
            render(child, out)
    if node.tail is not None:
        out.append(node.tail)
    return out


OPENS = [(r"Scope\.open(_arena)?\(\);$", "scope"),
         (r"p\d+_open\(\);$", "scope"), (r"Pool\.open\(\);$", "pool"),
         (r"Scope\.push\(.*\);$", "slot")]
CLOSES = [(r"(defer )?Scope\.close\(\);$", "scope"),
          (r"p\d+_close\(\);$", "scope"),
          (r"(defer )?Pool\.close\(\);$", "pool"),
          (r"Scope\.pop\(\);$", "slot")]


def region_kind(text, table):
    for pattern, kind in table:
        if re.match(pattern, text):
            return kind
    return None


def balanced(nodes, outer=()):
    """Whether every region a block opens is closed in that block, and a
    block that ends in `return` closes every region still open around it.
    The reducer keeps programs inside this form."""
    last = nodes[-1].head.strip() if nodes and nodes[-1].children is None \
        else ""
    leaves = last.startswith("return")
    stack = list(outer) if leaves else []
    for node in nodes:
        if node.children is not None:
            if region_kind(node.head.strip() + "X", OPENS):
                return False
            around = tuple(stack) if leaves else tuple(outer) + tuple(stack)
            for body in (node.children, node.other):
                if body is not None and not balanced(body, around):
                    return False
            continue
        text = node.head.strip()
        opened = region_kind(text, OPENS)
        if opened:
            stack.append(opened)
            continue
        closed = region_kind(text, CLOSES)
        if closed:
            if not stack or stack.pop() != closed:
                return False
    return not stack


def well_formed(path):
    root = parse_lines(path.read_text().splitlines())
    return all(balanced(node.children) for node in root.children
               if node.children is not None)


def reduce_file(path, holds):
    """Greedy tree reduction of one file while `holds()` stays true."""
    root = parse_lines(path.read_text().splitlines())

    def attempt():
        saved = path.read_text()
        path.write_text("\n".join(render(root, [])) + "\n")
        if holds():
            return True
        path.write_text(saved)
        return False

    def walk(siblings, top):
        changed = False
        index = 0
        while index < len(siblings):
            node = siblings[index]
            text = node.head.strip()
            if node.children is None and \
                    text.startswith(("return", "$region.effect(")):
                index += 1
                continue
            # A provider function leaves with its contracts, and an inline
            # region leaves as its open and close together.
            partners = []
            defined = re.search(r"\b(p\d+_\w+)\(", text) if top else None
            if defined:
                partners = [n for n in siblings if n.head.strip().startswith(
                    f"$region.effect({defined[1]},")]
            opened = region_kind(text, OPENS) if node.children is None \
                else None
            if opened:
                level = 0
                for other in siblings[index + 1:]:
                    if other.children is not None:
                        continue
                    if region_kind(other.head.strip(), OPENS) == opened:
                        level += 1
                    elif region_kind(other.head.strip(), CLOSES) == opened:
                        if level == 0:
                            partners = [other]
                            break
                        level -= 1
            saved = list(siblings)
            siblings[:] = [n for n in siblings
                           if n is not node and n not in partners]
            if attempt():
                changed = True
                continue
            siblings[:] = saved
            if node.children is None:
                index += 1
                continue
            replaced = False
            for body in ([] if top else [node.children, node.other]):
                if body is None:
                    continue
                siblings[index:index + 1] = body
                if attempt():
                    changed = replaced = True
                    break
                siblings[index:index + len(body)] = [node]
            if replaced:
                continue
            if node.other is not None:
                middle, other = node.middle, node.other
                node.middle, node.other = None, None
                if attempt():
                    changed = True
                else:
                    node.middle, node.other = middle, other
            changed |= walk(node.children, False)
            if node.other is not None:
                changed |= walk(node.other, False)
            index += 1
        return changed

    while walk(root.children, True):
        pass


def signature(directory):
    text = (directory / "pv.x").read_text() + (directory / "cs.x").read_text()
    names = {}
    def rename(match):
        return names.setdefault(match[0], f"x{len(names)}")
    text = re.sub(r"\b(?:v|loc|sn|i|h|g|p|case_|L)\d+\w*", rename, text)
    text = re.sub(r"\b\d+\b", "N", text)
    return hashlib.sha1(re.sub(r"\s+", " ", text).encode()).hexdigest()[:10]


def command_reduce(args):
    directory = Path(args.directory).resolve()
    runtime = Path(args.runtime).resolve()
    first = check_directory(directory, runtime,
                            [args.bits] if args.bits is not None
                            else [0, 255, 85, 170], certify=args.certify)
    if not first["accepted"] or not first["kind"]:
        sys.exit(f"not an unsound acceptance: {json.dumps(first)[:300]}")
    kind, bits = first["kind"], first["bits"]
    want_proved = args.certify and \
        list(first.get("certify", {}).values()) == ["proved"]

    def holds():
        if not (well_formed(directory / "cs.x") and
                well_formed(directory / "pv.x")):
            return False
        verdict = check_directory(directory, runtime, [bits],
                                  certify=want_proved, accepted_only=True)
        if want_proved and \
                list(verdict.get("certify", {}).values()) != ["proved"]:
            return False
        return verdict["accepted"] and verdict["kind"] == kind

    for _ in range(3):
        before = (directory / "cs.x").read_text() + \
            (directory / "pv.x").read_text()
        reduce_file(directory / "cs.x", holds)
        reduce_file(directory / "pv.x", holds)
        if before == (directory / "cs.x").read_text() + \
                (directory / "pv.x").read_text():
            break
    holds()
    print(json.dumps({"kind": kind, "bits": bits,
                      "signature": signature(directory)}))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    runtime = commands.add_parser("runtime")
    runtime.add_argument("work")
    runtime.add_argument("--jobs", type=int, default=os.cpu_count())
    runtime.add_argument("--no-pool-poison", action="store_true")
    runtime.set_defaults(run=command_runtime)
    run = commands.add_parser("run")
    run.add_argument("work")
    run.add_argument("--seed", type=int, default=1)
    run.add_argument("--first", type=int, default=0)
    run.add_argument("--batches", type=int, default=10)
    run.add_argument("--cases", type=int, default=40)
    run.add_argument("--jobs", type=int, default=max(1, os.cpu_count() - 2))
    run.add_argument("--profile", choices=["strict", "certify"],
                     default="strict")
    run.add_argument("--certify", action="store_true")
    run.add_argument("--optimizer", action="store_true")
    run.add_argument("--keep", action="store_true")
    run.set_defaults(run=command_run)
    emit = commands.add_parser("emit")
    emit.add_argument("batch", type=int)
    emit.add_argument("case", type=int)
    emit.add_argument("directory")
    emit.add_argument("--seed", type=int, default=1)
    emit.add_argument("--profile", default="strict")
    emit.set_defaults(run=command_emit)
    for name, action in (("check", command_check), ("reduce", command_reduce)):
        sub = commands.add_parser(name)
        sub.add_argument("directory")
        sub.add_argument("--runtime", required=True)
        sub.add_argument("--bits", type=int)
        sub.add_argument("--certify", action="store_true")
        sub.add_argument("--verbose", action="store_true")
        sub.set_defaults(run=action)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
