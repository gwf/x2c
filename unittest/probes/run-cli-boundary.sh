#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
BUILD="$ROOT/unittest/build/cli-boundary"
X2C=${X2C:-"$ROOT/builds/0/x2c"}
FIXTURES="$ROOT/unittest/compiler-fixtures"

rm -rf "$BUILD"
mkdir -p "$BUILD/out" "$BUILD/a" "$BUILD/b" \
  "$BUILD/space dir" "$BUILD/includes/first" "$BUILD/includes/second"
mkdir -p "$ROOT/builds/0/libexec"
cp "$ROOT/commands/manifest.txt" "$ROOT/builds/0/libexec/commands.txt"

"$X2C" --help >"$BUILD/top.help"
"$X2C" translate --help >"$BUILD/translate.help"
"$X2C" build --help >"$BUILD/build.help"
"$X2C" run --help >"$BUILD/run.help"
"$X2C" script --help >"$BUILD/script.help"
"$X2C" env --help >"$BUILD/env.help"
"$X2C" install --help >"$BUILD/install.help"
"$X2C" remove --help >"$BUILD/remove.help"
"$X2C" list --help >"$BUILD/list.help"
"$X2C" new --help >"$BUILD/new.help"
"$X2C" help --help >"$BUILD/help.help"
"$X2C" help help >"$BUILD/help-command.help"
"$X2C" -h >"$BUILD/top-short.help"
"$X2C" translate -h >"$BUILD/translate-short.help"
"$X2C" build -h >"$BUILD/build-short.help"
"$X2C" run -h >"$BUILD/run-short.help"
"$X2C" script -h >"$BUILD/script-short.help"
"$X2C" help -h >"$BUILD/help-short.help"
diff -u "$FIXTURES/cli-top.help" "$BUILD/top.help"
diff -u "$FIXTURES/cli-translate.help" "$BUILD/translate.help"
diff -u "$FIXTURES/cli-build.help" "$BUILD/build.help"
diff -u "$FIXTURES/cli-run.help" "$BUILD/run.help"
diff -u "$FIXTURES/cli-script.help" "$BUILD/script.help"
diff -u "$FIXTURES/cli-env.help" "$BUILD/env.help"
diff -u "$FIXTURES/cli-install.help" "$BUILD/install.help"
diff -u "$FIXTURES/cli-remove.help" "$BUILD/remove.help"
diff -u "$FIXTURES/cli-list.help" "$BUILD/list.help"
diff -u "$FIXTURES/cli-new.help" "$BUILD/new.help"
diff -u "$FIXTURES/cli-help.help" "$BUILD/help.help"
cmp "$BUILD/help.help" "$BUILD/help-command.help"
cmp "$BUILD/top.help" "$BUILD/top-short.help"
cmp "$BUILD/translate.help" "$BUILD/translate-short.help"
cmp "$BUILD/build.help" "$BUILD/build-short.help"
cmp "$BUILD/run.help" "$BUILD/run-short.help"
cmp "$BUILD/script.help" "$BUILD/script-short.help"
cmp "$BUILD/help.help" "$BUILD/help-short.help"
[[ $("$X2C" --version) == "x2c 0.17.0" ]] || exit 1
[[ $("$X2C" -V) == "x2c 0.17.0" ]] || exit 1
set +e
"$X2C" help '' >"$BUILD/help-empty.stdout" 2>"$BUILD/help-empty.stderr"
help_empty_status=$?
set -e
[[ $help_empty_status == 2 ]] || exit 1
[[ $(<"$BUILD/help-empty.stderr") == "x2c: error: unknown help command ''" ]] || exit 1
"$X2C" build -q --help >"$BUILD/build-short-quiet.help"
"$X2C" build --compile-only --help >"$BUILD/build-long-compile.help"
"$X2C" build -j 1 --help >"$BUILD/build-short-jobs.help"
"$X2C" build --jobs 1 --help >"$BUILD/build-long-jobs.help"
cmp "$BUILD/build.help" "$BUILD/build-short-quiet.help"
cmp "$BUILD/build.help" "$BUILD/build-long-compile.help"
cmp "$BUILD/build.help" "$BUILD/build-short-jobs.help"
cmp "$BUILD/build.help" "$BUILD/build-long-jobs.help"

printf '#include "x2c.x"\nint quoted(void) { return 7; }\n' \
  >"$BUILD/space dir/quoted.x"
printf 'translate\n--out-dir\n%s\n"%s"\n' \
  "$BUILD/out" "$BUILD/space dir/quoted.x" >"$BUILD/inner.rsp"
printf '# first non-whitespace comment\n@%s\n' "$BUILD/inner.rsp" \
  >"$BUILD/outer.rsp"
"$X2C" @"$BUILD/outer.rsp"
[[ -f "$BUILD/out/quoted.c" && -f "$BUILD/out/quoted.h" ]] || exit 1

# Attached translate options use the same values as their separate forms.
mkdir -p "$BUILD/attached" "$BUILD/separate"
"$X2C" translate -q -j8 "-I$ROOT/lib" --out-dir "$BUILD/attached" \
  "$BUILD/space dir/quoted.x"
"$X2C" translate -q -j 8 -I "$ROOT/lib" --out-dir "$BUILD/separate" \
  "$BUILD/space dir/quoted.x"
cmp "$BUILD/attached/quoted.c" "$BUILD/separate/quoted.c"
cmp "$BUILD/attached/quoted.h" "$BUILD/separate/quoted.h"
set +e
"$X2C" translate -not-a-real-option >"$BUILD/unknown.stdout" \
  2>"$BUILD/unknown.stderr"
unknown_status=$?
set -e
[[ $unknown_status == 2 ]] || exit 1
grep -Fxq "x2c: error: unknown option '-not-a-real-option'" "$BUILD/unknown.stderr"
if grep -Fq 'note:' "$BUILD/unknown.stderr"; then
  echo "unknown option printed a note" >&2
  exit 1
fi

# An omitted output directory writes beside the invocation, not the source.
(cd "$BUILD" && umask 022 && "$X2C" translate "$BUILD/space dir/quoted.x")
cmp "$BUILD/quoted.c" "$BUILD/out/quoted.c"
cmp "$BUILD/quoted.h" "$BUILD/out/quoted.h"
[[ -f "$BUILD/quoted.d" ]] || exit 1
[[ ! -e "$BUILD/space dir/quoted.c" ]] || exit 1

# Explicit empty destinations are missing values, in both option forms.
python3 - "$X2C" "$BUILD" <<'PY'
import subprocess
import sys
from pathlib import Path

compiler, build = sys.argv[1], Path(sys.argv[2])
for suffix in ('c', 'h', 'd', 'xi'):
    output = build / ('quoted.' + suffix)
    assert output.stat().st_mode & 0o777 == 0o644, output
for command, option in [('build', '--output'), ('translate', '--out-dir')]:
    for value in [[option + '='], [option, '']]:
        result = subprocess.run(
            [compiler, command, *value, str(build / 'space dir/quoted.x')],
            cwd=build, capture_output=True, text=True)
        assert result.returncode == 2, (value, result)
        assert result.stderr == f"x2c: error: option '{option}' requires a value\n", result
assert not (build / 'a.out').exists()
PY

# Fixture warnings survive spaces in paths and unfamiliar compiler output.
python3 - "$ROOT" "$X2C" "$BUILD" <<'PY'
import os
from pathlib import Path
import subprocess
import sys

root, compiler, build = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
fixtures = build / 'warning fixtures'
fixtures.mkdir()
(fixtures / 'sample.x').write_text('int main(void) { return 0; }\n')
(fixtures / 'sample.phases').write_text('status\n')
(fixtures / 'sample.status').write_text('0\n')
wrapper = fixtures / 'cc'
wrapper.write_text('''#!/usr/bin/env bash
set -e
"${REAL_CC:-cc}" "$@"
if [[ "$1" != --version ]]; then
  printf '%s\\n' "$FIXTURE_WARNING" >&2
fi
''')
wrapper.chmod(0o755)
env = dict(os.environ, X2C=compiler, CC=str(wrapper),
           FIXTURE_DIR=str(fixtures),
           FIXTURE_BUILD=str(build / 'warning build'))
message = 'warning: refer to /other/file.c:4:9: trouble'
warning = f'{fixtures}/sample.c:3:7: {message}'
env['FIXTURE_WARNING'] = (f"{fixtures}/sample.c: In function 'main':\n" + warning +
                          '\n    3 | #warning refer to /other/file.c:4:9: trouble'
                          '\n      | ^\n1 warning generated.')
runner = [str(root / 'unittest/compiler-fixtures/run.sh'), 'check', '--fixture', 'sample']
def run():
    return subprocess.run(runner, env=env, capture_output=True, text=True)
result = run()
assert result.returncode != 0, result
assert f'sample.c: {message}' in result.stderr, result
(fixtures / 'sample.phases').write_text('status cc-stderr\n')
(fixtures / 'sample.cc-stderr').write_text(f'sample.c: {message}\n')
result = run()
assert result.returncode == 0, result
env['FIXTURE_WARNING'] = 'unrecognized compiler diagnostic'
result = run()
assert result.returncode != 0, result
assert 'unrecognized compiler diagnostic' in result.stdout + result.stderr, result
PY


printf '#include "x2c.x"\n' >"$BUILD/space dir/hash#name.x"
printf "translate --out-dir %s '%s/space dir/hash#name.x'\n" \
  "$BUILD/out" "$BUILD" >"$BUILD/single-quote.rsp"
"$X2C" @"$BUILD/single-quote.rsp"
printf 'translate --out-dir %s %s/space\\ dir/quoted.x\n' \
  "$BUILD/out" "$BUILD" >"$BUILD/backslash.rsp"
"$X2C" @"$BUILD/backslash.rsp"

printf '#include "x2c.x"\n' >"$BUILD/@literal.x"
printf 'translate --out-dir out @@literal.x\n' >"$BUILD/literal.rsp"
(cd "$BUILD" && "$X2C" @literal.rsp)
[[ -f "$BUILD/out/@literal.c" ]] || exit 1

printf '@%s\n' "$BUILD/cycle-b.rsp" >"$BUILD/cycle-a.rsp"
printf '@%s\n' "$BUILD/cycle-a.rsp" >"$BUILD/cycle-b.rsp"
set +e
"$X2C" @"$BUILD/cycle-a.rsp" >"$BUILD/cycle.stdout" \
  2>"$BUILD/cycle.stderr"
cycle_status=$?
printf 'translate "unterminated\n' >"$BUILD/malformed.rsp"
"$X2C" @"$BUILD/malformed.rsp" >"$BUILD/malformed.stdout" \
  2>"$BUILD/malformed.stderr"
malformed_status=$?
printf '\377' >"$BUILD/invalid-utf8.rsp"
"$X2C" @"$BUILD/invalid-utf8.rsp" >"$BUILD/utf8.stdout" \
  2>"$BUILD/utf8.stderr"
utf8_status=$?
"$X2C" @ >"$BUILD/empty-reference.stdout" 2>"$BUILD/empty-reference.stderr"
empty_reference_status=$?
set -e
[[ $cycle_status == 2 && $malformed_status == 2 && $utf8_status == 2 ]] || exit 1
[[ $empty_reference_status == 2 ]] || exit 1
grep -Fq "recursive response-file inclusion" "$BUILD/cycle.stderr"
grep -Fq "unterminated quote" "$BUILD/malformed.stderr"
grep -Fq "input is not valid UTF-8" "$BUILD/utf8.stderr"
[[ $(<"$BUILD/empty-reference.stderr") == \
   "x2c: error: empty response-file reference '@'" ]] || exit 1

printf '#include "x2c.x"\n' >"$BUILD/a/item.x"
printf '#include "x2c.x"\n' >"$BUILD/b/item.x"

"$X2C" translate --dump-cpp "$BUILD/a/item.x" \
  >"$BUILD/dump-cpp.stdout" 2>"$BUILD/dump-cpp.stderr"
"$X2C" translate --dump-cpp-text "$BUILD/a/item.x" \
  >"$BUILD/dump-cpp-text.stdout" 2>"$BUILD/dump-cpp-text.stderr"
cmp "$BUILD/dump-cpp.stdout" "$BUILD/dump-cpp-text.stdout"
cmp "$BUILD/dump-cpp.stderr" "$BUILD/dump-cpp-text.stderr"

"$X2C" translate --color=auto --out-dir "$BUILD/out" \
  "$BUILD/a/item.x" >"$BUILD/receipt.stdout" \
  2>"$BUILD/receipt.stderr"
[[ ! -s "$BUILD/receipt.stdout" ]] || exit 1
grep -Fq "Translated 1 x2c file to $BUILD/out" "$BUILD/receipt.stderr"
grep -Fq "Generated 1 C file and 1 header" "$BUILD/receipt.stderr"
if LC_ALL=C grep -q $'\033' "$BUILD/receipt.stderr" ||
   LC_ALL=C grep -q $'\r' "$BUILD/receipt.stderr"; then
  echo "redirected receipt contains terminal control bytes" >&2
  exit 1
fi

"$X2C" translate --quiet --out-dir "$BUILD/out" "$BUILD/a/item.x" \
  >"$BUILD/quiet.stdout" 2>"$BUILD/quiet.stderr"
[[ ! -s "$BUILD/quiet.stdout" && ! -s "$BUILD/quiet.stderr" ]] || exit 1

"$X2C" translate --color=always --out-dir "$BUILD/out" \
  "$BUILD/a/item.x" >"$BUILD/color.stdout" 2>"$BUILD/color.stderr"
LC_ALL=C grep -q $'\033' "$BUILD/color.stderr"
"$X2C" translate --plain --color=always --out-dir "$BUILD/out" \
  "$BUILD/a/item.x" >"$BUILD/plain.stdout" 2>"$BUILD/plain.stderr"
if LC_ALL=C grep -q $'\033' "$BUILD/plain.stderr" ||
   LC_ALL=C grep -q $'\r' "$BUILD/plain.stderr"; then
  echo "plain receipt contains terminal control bytes" >&2
  exit 1
fi

"$X2C" translate --verbose --out-dir "$BUILD/out" "$BUILD/a/item.x" \
  >"$BUILD/verbose.stdout" 2>"$BUILD/verbose.stderr"
grep -Fq "x2c: translate --out-dir" "$BUILD/verbose.stderr"
if grep -Fq "Translated 1 x2c file" "$BUILD/verbose.stderr"; then
  echo "verbose transcript contains a completion receipt" >&2
  exit 1
fi

# Several inputs translate in parallel by default; under Make, serially.
mkdir -p "$BUILD/jobs"
cp "$BUILD/a/item.x" "$BUILD/jobs/first.x"
cp "$BUILD/a/item.x" "$BUILD/jobs/second.x"
for level in 0 1; do
  MAKELEVEL=$level "$X2C" translate --verbose --out-dir "$BUILD/jobs" \
    "$BUILD/jobs/first.x" "$BUILD/jobs/second.x" 2>"$BUILD/jobs-$level.stderr"
done
processors=$(getconf _NPROCESSORS_ONLN 2>/dev/null ||
  sysctl -n hw.ncpu 2>/dev/null || echo 1)
if [[ "$processors" -gt 1 ]]; then
  grep -Fq "translate with 2 workers over 2 files" "$BUILD/jobs-0.stderr"
elif grep -Fq "workers" "$BUILD/jobs-0.stderr"; then
  echo "single-processor translation started workers" >&2
  exit 1
fi
if grep -Fq "workers" "$BUILD/jobs-1.stderr"; then
  echo "translation under Make started workers" >&2
  exit 1
fi

# Parallel translation reports each failing unit's diagnostics whole and in
# input order, including raw bytes from meta code. The first failing unit is
# the slowest to fail.
failing="$BUILD/failing"
mkdir -p "$failing/out" "$failing/serial"
for name in a b c d e f; do
  printf 'int %s_value(void) => 1;\n' "$name" >"$failing/$name.x"
done
awk 'BEGIN { print "#include \"x2c.x\""
             print "meta int noise(void) { fputc(0, stderr); return 1; }"
             print "int marker(void) { return $noise(); }"
             for (i = 0; i < 5000; i++) printf "int b%d(void) => %d;\n", i, i
             print "int b_value(void) { int undefined_b = ; }" }' \
  >"$failing/b.x"
printf 'int d_value(void) { int undefined_d = ; }\n' >"$failing/d.x"
printf 'int f_value(void) { int undefined_f = ; }\n' >"$failing/f.x"
: >"$failing/expected"
for name in b d f; do
  "$X2C" translate -j 1 -q --out-dir "$failing/serial" "$failing/$name.x" \
    2>>"$failing/expected" && exit 1
done
for command in translate build; do
  if [[ $command == translate ]]; then
    outputs=(--out-dir "$failing/out")
  else
    outputs=(--build-dir "$failing/build" --output "$failing/program")
  fi
  "$X2C" $command -j 6 -q "${outputs[@]}" "$failing"/[a-f].x \
    2>"$failing/$command.stderr" && exit 1
  diff -u "$failing/expected" "$failing/$command.stderr"
done

# ended PID... waits up to five seconds for each process to end.
ended() {
  for pid; do
    for _ in $(seq 100); do
      kill -0 "$pid" 2>/dev/null || continue 2
      sleep 0.05
    done
    return 1
  done
}

# A stopped parallel translation stops its workers.
stopped="$BUILD/stopped"
mkdir -p "$stopped/out"
for name in first second; do
  awk -v name="$name" 'BEGIN { for (i = 0; i < 40000; i++)
    printf "int %s%d(void) => %d;\n", name, i, i }' >"$stopped/$name.x"
done
"$X2C" translate -j 2 -q --out-dir "$stopped/out" \
  "$stopped/first.x" "$stopped/second.x" &
parent=$!
workers=
for _ in $(seq 100); do
  workers=$(pgrep -P "$parent" | tr '\n' ' ' || true)
  [[ $(wc -w <<<"$workers") -eq 2 ]] && break
  sleep 0.05
done
[[ $(wc -w <<<"$workers") -eq 2 ]] || exit 1
kill -TERM "$parent"
stopped_status=0
wait "$parent" || stopped_status=$?
[[ $stopped_status == 143 ]] || exit 1
if ! ended $workers; then
  echo "a translation worker outlived its stopped parent" >&2
  kill -KILL $workers 2>/dev/null || true
  exit 1
fi
[[ ! -e "$stopped/out/first.c" && ! -e "$stopped/out/second.c" ]] || exit 1

set +e
"$X2C" translate --color=invalid --out-dir "$BUILD/out" \
  "$BUILD/a/item.x" >"$BUILD/color-invalid.stdout" \
  2>"$BUILD/color-invalid.stderr"
color_status=$?
"$X2C" translate --color= --out-dir "$BUILD/out" \
  "$BUILD/a/item.x" >"$BUILD/color-empty.stdout" \
  2>"$BUILD/color-empty.stderr"
color_empty_status=$?
set -e
[[ $color_status == 2 && $color_empty_status == 2 ]] || exit 1
grep -Fq "invalid color mode 'invalid'" "$BUILD/color-invalid.stderr"
grep -Fq "color requires auto, always, or never" \
  "$BUILD/color-empty.stderr"

rm -f "$BUILD/out/item.c" "$BUILD/out/item.h"
set +e
"$X2C" translate --out-dir "$BUILD/invalid-out" "$BUILD/a/item.x" \
  "$BUILD/missing.x" >"$BUILD/preflight.stdout" 2>"$BUILD/preflight.stderr"
preflight_status=$?
"$X2C" translate --out-dir "$BUILD/out" "$BUILD/a/item.x" \
  "$BUILD/b/item.x" >"$BUILD/collision.stdout" 2>"$BUILD/collision.stderr"
collision_status=$?
"$X2C" translate --out-dir "$BUILD/absent/nested" "$BUILD/a/item.x" \
  >"$BUILD/out-dir.stdout" 2>"$BUILD/out-dir.stderr"
out_dir_status=$?
"$X2C" translate --out-dir "$BUILD/out" "$BUILD/a" \
  >"$BUILD/directory.stdout" 2>"$BUILD/directory.stderr"
directory_status=$?
set -e
[[ $preflight_status == 2 && $collision_status == 2 ]] || exit 1
[[ $out_dir_status == 0 && $directory_status == 2 ]] || exit 1
[[ -f "$BUILD/absent/nested/item.c" && ! -e "$BUILD/invalid-out" ]] || exit 1
[[ ! -e "$BUILD/out/item.c" && ! -e "$BUILD/out/item.h" ]] || exit 1
grep -Fq "$BUILD/missing.x" "$BUILD/preflight.stderr"
grep -Fq "$BUILD/a" "$BUILD/directory.stderr"
grep -Fq "inputs produce the same output stem 'item'" \
  "$BUILD/collision.stderr"

"$X2C" translate -### --out-dir "$BUILD/dry-out" "$BUILD/a/item.x" \
  >"$BUILD/dry-run.stdout" 2>"$BUILD/dry-run.stderr"
[[ ! -e "$BUILD/out/item.c" && ! -e "$BUILD/out/item.h" ]] || exit 1
[[ ! -e "$BUILD/dry-out" ]] || exit 1
"$X2C" translate --dump-tokens --out-dir "$BUILD/inspect-out" \
  "$BUILD/a/item.x" >/dev/null
[[ ! -e "$BUILD/inspect-out" ]] || exit 1
grep -Fq "x2c: translate --out-dir" "$BUILD/dry-run.stderr"

# Each shown translate command reads back in a shell as the words it names,
# with its arguments quoted as the native actions' are.
printf 'int main(void) { return 0; }\n' >"$BUILD/space dir/a b.x"
"$X2C" translate -### --out-dir "$BUILD/space out" "$BUILD/space dir/a b.x" \
  2>"$BUILD/space-translate.stderr"
"$X2C" build -### --output "$BUILD/space dir/ab" "$BUILD/space dir/a b.x" \
  2>"$BUILD/space-dry.stderr"
"$X2C" build -v --output "$BUILD/space dir/ab" "$BUILD/space dir/a b.x" \
  2>"$BUILD/space-verbose.stderr"
translate_words() {
  local input=$2 mapping=${3:-} line
  line=$(grep '^x2c: translate ' "$1")
  eval "set -- ${line#x2c: translate }"
  [[ $1 == --out-dir && -n $2 ]]
  shift 2
  if [[ -n $mapping ]]; then
    [[ $1 == "$mapping" ]]
    shift
  fi
  [[ $# == 1 && $1 == "$input" ]]
}
translate_words "$BUILD/space-translate.stderr" "$BUILD/space dir/a b.x"
translate_words "$BUILD/space-dry.stderr" "$BUILD/space dir/a b.x" --source-map
translate_words "$BUILD/space-verbose.stderr" "$BUILD/space dir/a b.x" --source-map
quoted="--out-dir '$BUILD/space out' '$BUILD/space dir/a b.x'"
grep -Fqx "x2c: translate $quoted" "$BUILD/space-translate.stderr"

# An input the driver may not open names the system's reason.
if [[ $(id -u) != 0 ]]; then
  mkdir -p "$BUILD/denied"
  printf 'int main(void) { return 0; }\n' >"$BUILD/denied/input.x"
  chmod 000 "$BUILD/denied/input.x"
  set +e
  "$X2C" translate --out-dir "$BUILD/denied" "$BUILD/denied/input.x" \
    >/dev/null 2>"$BUILD/denied/input.stderr"
  denied_status=$?
  set -e
  chmod 644 "$BUILD/denied/input.x"
  [[ $denied_status == 1 ]] || exit 1
  grep -Fq "cannot read input file '$BUILD/denied/input.x': Permission denied" \
    "$BUILD/denied/input.stderr"
fi

# An inspection covers every input, so a later input's error fails it.
printf 'int broken(void) { return 1 +; }\n' >"$BUILD/b/broken.x"
set +e
"$X2C" translate --dump-code "$BUILD/a/item.x" "$BUILD/b/broken.x" \
  >"$BUILD/dump-later.stdout" 2>"$BUILD/dump-later.stderr"
dump_later_status=$?
set -e
[[ $dump_later_status == 1 ]] || exit 1
grep -Fq "expected atomic expression" "$BUILD/dump-later.stderr"

# Template documentation keeps each argument's spelling through forwarding.
cat >"$BUILD/doc-holes.x" <<'EOF'
#include "x2c.x"
int x;
typedef int DocFamily;
macro Unit $documented(Name $name, Expr $left, Expr $right) {
  /** name=$name left=$left right=$right unknown=$unknown */
  int $name(void) { return $left + $right; }
}
macro Unit $forwarded(Name $name, Expr $left, Expr $right) {
  $documented($name, $left, $right);
}
macro Unit $type_documented(Type $family) {
  /** Reads $family.get. */
  int $family.doc_get($family value) { return value; }
}
macro Unit $type_forwarded(Type $outer) {
  $type_documented($outer);
}
$documented(direct, x+1, x + 1);
$forwarded(forwarded, x+2, x + 2);
$type_forwarded(DocFamily);
EOF
"$X2C" translate -q --dump-definitions "$BUILD/doc-holes.x" \
  >"$BUILD/doc-holes.stdout"
grep -Fq 'name=direct left=x+1 right=x + 1 unknown=$unknown' \
  "$BUILD/doc-holes.stdout"
grep -Fq 'name=forwarded left=x+2 right=x + 2 unknown=$unknown' \
  "$BUILD/doc-holes.stdout"
grep -Fq 'Reads DocFamily.get.' "$BUILD/doc-holes.stdout"

set +e
"$X2C" "$BUILD/a/item.x" >"$BUILD/no-command.stdout" \
  2>"$BUILD/no-command.stderr"
no_command_status=$?
"$X2C" -o "$BUILD/out" "$BUILD/a/item.x" >"$BUILD/old-o.stdout" \
  2>"$BUILD/old-o.stderr"
old_o_status=$?
"$X2C" -dump-ast "$BUILD/a/item.x" >"$BUILD/one-dash.stdout" \
  2>"$BUILD/one-dash.stderr"
one_dash_status=$?
set -e
[[ $no_command_status == 2 && $old_o_status == 2 ]] || exit 1
[[ $one_dash_status == 2 ]] || exit 1
grep -Fq "expected a command before" "$BUILD/no-command.stderr"
grep -Fq "option '-o' needs build or run" "$BUILD/old-o.stderr"
grep -Fq "one-dash long option '-dump-ast' was removed" \
  "$BUILD/one-dash.stderr"

printf 'typedef struct Pick { int first; } Pick;\n' \
  >"$BUILD/includes/first/choice.x"
printf 'typedef struct Pick { int second; } Pick;\n' \
  >"$BUILD/includes/second/choice.x"
printf '#include "choice.x"\nint read(Pick p) { return p.first; }\n' \
  >"$BUILD/includes/source.x"
"$X2C" translate --dump-symbols -I "$BUILD/includes/first" \
  -I "$BUILD/includes/second" "$BUILD/includes/source.x" \
  >"$BUILD/includes/first.symbols"
"$X2C" translate --dump-symbols -I "$BUILD/includes/second" \
  -I "$BUILD/includes/first" "$BUILD/includes/source.x" \
  >"$BUILD/includes/second.symbols"
"$X2C" translate --dump-symbols \
  --x-include-dir "$BUILD/includes/first" "$BUILD/includes/source.x" \
  >"$BUILD/includes/x-only.symbols"
grep -Fq "( struct Pick first ) ==>" "$BUILD/includes/first.symbols"
grep -Fq "( struct Pick second ) ==>" "$BUILD/includes/second.symbols"
grep -Fq "( struct Pick first ) ==>" "$BUILD/includes/x-only.symbols"

mkdir -p "$BUILD/batch" "$BUILD/solo"
"$X2C" translate --out-dir "$BUILD/batch" \
  "$BUILD/a/item.x" "$BUILD/space dir/quoted.x"
"$X2C" translate --out-dir "$BUILD/solo" "$BUILD/a/item.x"
"$X2C" translate --out-dir "$BUILD/solo" "$BUILD/space dir/quoted.x"
cmp "$BUILD/batch/item.c" "$BUILD/solo/item.c"
cmp "$BUILD/batch/item.h" "$BUILD/solo/item.h"
cmp "$BUILD/batch/quoted.c" "$BUILD/solo/quoted.c"
cmp "$BUILD/batch/quoted.h" "$BUILD/solo/quoted.h"
grep -Fq "space\\ dir/quoted.x" "$BUILD/batch/quoted.d"
grep -Fq "hash\\#name.x" "$BUILD/out/hash#name.d"

mkdir -p "$BUILD/deps/src" "$BUILD/deps/bad-src" "$BUILD/deps/out"
mkdir -p "$BUILD/deps/live-out" "$BUILD/deps/repo-out"
printf 'typedef struct Leaf { int value; } Leaf;\n' \
  >"$BUILD/deps/src/leaf.x"
printf '#include "leaf.x"\n' >"$BUILD/deps/src/middle.x"
printf '#include "x2c.x"\n#include "middle.x"\n' \
  >"$BUILD/deps/src/root.x"
printf '#include "x2c.x"\nint other(void) { return 1; }\n' \
  >"$BUILD/deps/src/other.x"
"$X2C" translate --out-dir "$BUILD/deps/out" -I "$BUILD/deps/src" \
  "$BUILD/deps/src/root.x" "$BUILD/deps/src/other.x"
grep -Fq "$BUILD/deps/src/root.x" "$BUILD/deps/out/root.d"
grep -Fq "$BUILD/deps/src/middle.x" "$BUILD/deps/out/root.d"
grep -Fq "$BUILD/deps/src/leaf.x" "$BUILD/deps/out/root.d"
grep -Fq "$ROOT/lib/x2c.x" "$BUILD/deps/out/root.d"
grep -Fq "$BUILD/deps/src/leaf.x:" "$BUILD/deps/out/root.d"
"$X2C" translate --live-symbols --out-dir "$BUILD/deps/live-out" \
  -I "$BUILD/deps/src" "$BUILD/deps/src/root.x"
grep -Fq "$BUILD/deps/src/leaf.x" "$BUILD/deps/live-out/root.d"
"$X2C" translate --out-dir "$BUILD/deps/repo-out" "$ROOT/src/main.x"
grep -Fq "$ROOT/lib/list/list.x" "$BUILD/deps/repo-out/main.d"
cp "$BUILD/deps/out/root.d" "$BUILD/deps/root.d.saved"
printf 'int broken( {\n' >"$BUILD/deps/bad-src/root.x"
set +e
"$X2C" translate --out-dir "$BUILD/deps/out" -I "$BUILD/deps/src" \
  "$BUILD/deps/bad-src/root.x" >"$BUILD/deps/stale.stdout" \
  2>"$BUILD/deps/stale.stderr"
stale_dep_status=$?
set -e
[[ $stale_dep_status == 1 ]] || exit 1
cmp "$BUILD/deps/root.d.saved" "$BUILD/deps/out/root.d"

rm -f "$BUILD/deps/out/root.d"
"$X2C" translate --no-deps --out-dir "$BUILD/deps/out" \
  -I "$BUILD/deps/src" "$BUILD/deps/src/root.x"
[[ ! -e "$BUILD/deps/out/root.d" ]] || exit 1

"$X2C" translate --no-phony-deps \
  --dep-file "$BUILD/deps/custom.d" --dep-target "custom target" \
  --out-dir "$BUILD/deps/out" -I "$BUILD/deps/src" \
  "$BUILD/deps/src/root.x"
grep -Fq "custom\\ target:" "$BUILD/deps/custom.d"
[[ $(grep -c '^[^#]' "$BUILD/deps/custom.d") == 1 ]] || exit 1

# Escaped target colons must preserve translation reuse on an unchanged build.
python3 - "$X2C" "$BUILD/deps/reuse" <<'PY_DEP_REUSE'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

from pathlib import Path
import subprocess
import sys

compiler, directory = sys.argv[1:]
root = Path(directory)
root.mkdir(parents=True)
source = root / 'main.x'
source.write_text('int main(void) { return 0; }\n')
for name in ('plain', 'with:colon'):
    args = [compiler, 'build', '-v', '--build-dir', str(root / name),
            '--output', str(root / (name + '-app')), str(source)]
    for attempt in (1, 2):
        result = subprocess.run(args, text=True, capture_output=True)
        (root / f'{name}-{attempt}.stderr').write_text(result.stderr)
        assert result.returncode == 0, result.stderr
        translated = any(line.startswith('x2c: translate ')
                         for line in result.stderr.splitlines())
        assert translated == (attempt == 1), result.stderr
    subprocess.run([args[args.index('--output') + 1]], check=True)
PY_DEP_REUSE

set +e
"$X2C" translate --dep-file "$BUILD/deps/ambiguous.d" \
  --out-dir "$BUILD/deps/out" "$BUILD/deps/src/root.x" \
  "$BUILD/deps/src/other.x" >"$BUILD/deps/multi.stdout" \
  2>"$BUILD/deps/multi.stderr"
multi_dep_status=$?
set -e
[[ $multi_dep_status == 2 ]] || exit 1
grep -Fq "require exactly one input" "$BUILD/deps/multi.stderr"

printf 'int broken( {\n' >"$BUILD/deps/bad-src/bad.x"
set +e
"$X2C" translate --out-dir "$BUILD/deps/out" -I "$BUILD/deps/src" \
  "$BUILD/deps/bad-src/bad.x" >"$BUILD/deps/bad.stdout" \
  2>"$BUILD/deps/bad.stderr"
bad_dep_status=$?
set -e
[[ $bad_dep_status == 1 ]] || exit 1
[[ ! -e "$BUILD/deps/out/bad.d" ]] || exit 1

mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"
}
{
  printf 'SOURCE := build/cli-boundary/deps/src\n'
  printf 'BUILD := build/cli-boundary/deps/make-out\n'
  printf 'X2CFLAGS += -I $(SOURCE)\n'
  printf 'include ../etc/x2c.mk\n'
  printf 'default: $(C_FILES)\n'
} >"$BUILD/deps/Makefile"
make -C "$ROOT/unittest" -f build/cli-boundary/deps/Makefile \
  default >/dev/null
# Touching an included file retranslates only its includer, whose depfile
# records the translation. Its unchanged C keeps its time, and the next
# build translates nothing.
root_before=$(mtime "$BUILD/deps/make-out/root.d")
root_c_before=$(mtime "$BUILD/deps/make-out/root.c")
other_before=$(mtime "$BUILD/deps/make-out/other.d")
sleep 1
touch "$BUILD/deps/src/leaf.x"
make -C "$ROOT/unittest" -f build/cli-boundary/deps/Makefile \
  default >/dev/null
root_after=$(mtime "$BUILD/deps/make-out/root.d")
other_after=$(mtime "$BUILD/deps/make-out/other.d")
[[ $root_after -gt $root_before ]] || exit 1
[[ $(mtime "$BUILD/deps/make-out/root.c") == "$root_c_before" ]] || exit 1
[[ $other_after == "$other_before" ]] || exit 1
make -C "$ROOT/unittest" -f build/cli-boundary/deps/Makefile \
  default >"$BUILD/deps/make-again.log"
! grep -q ' translate ' "$BUILD/deps/make-again.log" || exit 1

# A recursive build adds the default job count unless the command line sets
# a job limit. An option argument holding a j sets none. GNU Make records
# -j1 in MFLAGS, so it stays serial; Make 3.81 omits it.
printf 'include %s/etc/make-command.mk\nshow:\n\t@echo "$(PARALLEL_MAKE)"\n' \
  "$ROOT" >"$BUILD/jobs.mk"
for make_program in make gmake; do
  command -v "$make_program" >/dev/null || continue
  jobs_make() {
    MAKEFLAGS= MFLAGS= MAKELEVEL= \
      "$make_program" -s -f "$BUILD/jobs.mk" "$@" show BUILD_JOBS=7
  }
  [[ $(jobs_make -I /home/jo/inc) == *" -j7" ]] || exit 1
  [[ $make_program == make && $(make --version) == *" 3."* ]] && continue
  [[ $(jobs_make -j1) != *" -j7" ]] || exit 1
  [[ $(jobs_make -j 1) != *" -j7" ]] || exit 1
done

# A stopped parallel run stops what its jobs started. Background jobs ignore
# SIGINT, so their children would otherwise outlive an interrupt.
printf '#!/bin/sh\nexec sleep 37\n' >"$BUILD/slow-make"
chmod +x "$BUILD/slow-make"
for check in commands gate; do
  if [[ $check == commands ]]; then
    sh -c '. "$1/commands/parallel.sh"
      parallel_start slow sh -c "sleep 37; :"
      parallel_wait' sh "$ROOT" >/dev/null 2>&1 &
  else
    MAKE="$BUILD/slow-make" sh "$ROOT/tools/run-make-steps.sh" \
      "$BUILD/slow-gate" -- slow >/dev/null 2>&1 &
  fi
  runner=$!
  sleeper=
  for _ in $(seq 100); do
    job=$(pgrep -P "$runner" | paste -sd, - || true)
    sleeper=$([[ -n $job ]] && pgrep -x -P "$job" sleep || true)
    [[ -n $sleeper ]] && break
    sleep 0.05
  done
  [[ -n $sleeper ]] || exit 1
  kill -TERM "$runner"
  wait "$runner" || true
  if ! ended $sleeper; then
    echo "a $check job's child outlived its stopped run" >&2
    kill $sleeper
    exit 1
  fi
done

# GNU Make 4 remakes a deleted included file, and the unit that included it
# then translates again. Keep its jobserver separate from the parent Make.
gnu_make=$(command -v gmake || command -v make)
if [[ $("$gnu_make" --version 2>/dev/null) == "GNU Make "[4-9]* ]]; then
  mv "$BUILD/deps/src/leaf.x" "$BUILD/deps/leaf.gone"
  MAKEFLAGS= MFLAGS= MAKELEVEL= \
  "$gnu_make" -C "$ROOT/unittest" -f build/cli-boundary/deps/Makefile \
    default >"$BUILD/deps/gone.out" 2>&1 || true
  grep -q 'translate .*root\.x' "$BUILD/deps/gone.out"
  mv "$BUILD/deps/leaf.gone" "$BUILD/deps/src/leaf.x"
fi

mkdir -p "$BUILD/direct/a" "$BUILD/direct/b"
printf '#include "x2c.x"\nint main(void) { puts("one"); return 0; }\n' \
  >"$BUILD/direct/one.x"
"$X2C" build --output "$BUILD/direct/one" "$BUILD/direct/one.x"
[[ $("$BUILD/direct/one") == one ]] || exit 1

(
  cd "$BUILD/direct"
  "$X2C" build --save-temps --output keep-default one.x
)
[[ $(find "$BUILD/direct/.x2c-build/gen" -name one.c | wc -l |
      tr -d ' ') == 1 ]] || exit 1
"$X2C" build --save-temps="$BUILD/direct/saved" \
  --output "$BUILD/direct/keep-assigned" "$BUILD/direct/one.x"
[[ $(find "$BUILD/direct/saved/gen" -name one.c | wc -l |
      tr -d ' ') == 1 ]] || exit 1

printf '#include "x2c.x"\nint helper(void) { return 4; }\n' \
  >"$BUILD/direct/helper.x"
printf '%s\n' '#include "x2c.x"' 'int helper(void);' 'int main(void) {' \
  '  printf("%d\n", helper()); return helper() == 4 ? 0 : 1;' '}' \
  >"$BUILD/direct/many-main.x"
"$X2C" build --output "$BUILD/direct/many" \
  "$BUILD/direct/many-main.x" "$BUILD/direct/helper.x"
[[ $("$BUILD/direct/many") == 4 ]] || exit 1

printf 'int c_source(void) { return 2; }\n' >"$BUILD/direct/source.c"
"$X2C" build -### -j2 -I"$BUILD/includes/first" -DCLI_ATTACHED=1 \
  -Oarbitrary --output "$BUILD/direct/dry-run" "$BUILD/direct/source.c" \
  >"$BUILD/direct/dry-run.stdout" 2>"$BUILD/direct/dry-run.stderr"
grep -Fq -- '-Oarbitrary' "$BUILD/direct/dry-run.stderr"
grep -Fq -- '-DCLI_ATTACHED=1' "$BUILD/direct/dry-run.stderr"
printf 'int object_value(void) { return 3; }\n' >"$BUILD/direct/object.c"
printf 'int archive_value(void) { return 4; }\n' >"$BUILD/direct/archive.c"
host_cc=${CC:-cc}
host_ar=${AR:-ar}
"$host_cc" -c "$BUILD/direct/object.c" -o "$BUILD/direct/object.o"
"$host_cc" -c "$BUILD/direct/archive.c" -o "$BUILD/direct/archive.o"
"$host_ar" rcs "$BUILD/direct/libarchive.a" "$BUILD/direct/archive.o"
printf '%s\n' '#include "x2c.x"' \
  'int c_source(void); int object_value(void);' \
  'int archive_value(void);' 'int main(void) {' \
  '  int value = c_source() + object_value() + archive_value();' \
  '  printf("%d\n", value); return value == 9 ? 0 : 1;' '}' \
  >"$BUILD/direct/mixed.x"
"$X2C" build --output "$BUILD/direct/mixed" \
  "$BUILD/direct/mixed.x" "$BUILD/direct/source.c" \
  "$BUILD/direct/object.o" "$BUILD/direct/libarchive.a"
[[ $("$BUILD/direct/mixed") == 9 ]] || exit 1

printf '#include "x2c.x"\nint library_value(void) { return 9; }\n' \
  >"$BUILD/direct/library.x"
"$X2C" build --kind static-library \
  --output "$BUILD/direct/libdirect.a" "$BUILD/direct/library.x"
"$host_ar" -t "$BUILD/direct/libdirect.a" >"$BUILD/direct/archive.list"
[[ $(grep -c '\.o$' "$BUILD/direct/archive.list") == 1 ]] || exit 1

# A static-library build does not link x2c and must not require a matching
# runtime beside the invoking compiler.
mkdir -p "$BUILD/standalone/bin" "$BUILD/standalone/libexec/x2c" \
  "$BUILD/standalone/include" "$BUILD/standalone/etc"
cp "$ROOT/etc/compiler-prelude.x" "$BUILD/standalone/etc/"
cp "$X2C" "$BUILD/standalone/bin/x2c"
cp "$(dirname "$X2C")/libexec/x2c-build" "$BUILD/standalone/libexec/x2c/"
(
  cd "$BUILD/standalone"
  ./bin/x2c build --kind static-library \
    --output libstandalone.a ../direct/source.c
)
[[ -f "$BUILD/standalone/libstandalone.a" ]] || exit 1

# Accounting belongs to REPL/LSP child startup, not the invoking compiler or
# unrelated commands. Stubs expose only the child's environment.
cp "$ROOT/commands/manifest.txt" "$BUILD/standalone/libexec/x2c/commands.txt"
for command in repl lsp new; do
  printf '%s\n' '#!/bin/sh' 'printf "%s\n" "${X2C_SCOPE_ACCOUNTING-unset}"' \
    >"$BUILD/standalone/libexec/x2c/x2c-$command"
  chmod +x "$BUILD/standalone/libexec/x2c/x2c-$command"
done
launcher="$BUILD/standalone/bin/x2c"
for command in repl lsp; do
  [[ $(env -u X2C_SCOPE_ACCOUNTING "$launcher" "$command") == 1 ]] || exit 1
done
[[ $(env -u X2C_SCOPE_ACCOUNTING "$launcher" new) == unset ]] || exit 1
[[ $(X2C_SCOPE_ACCOUNTING=0 "$launcher" repl) == 1 ]] || exit 1
[[ $(X2C_SCOPE_ACCOUNTING=0 "$launcher" new) == 0 ]] || exit 1

# A directory named builds is not sufficient to identify a repository stage.
mkdir -p "$BUILD/standalone/src" "$BUILD/standalone/include" \
  "$BUILD/standalone/lib" "$BUILD/relocated/builds"
cp "$ROOT/builds/0/libx2c.a" "$BUILD/standalone/lib/libx2c.a"
mv "$BUILD/standalone" "$BUILD/relocated/builds/prefix"
printf 'int main(void) { return 0; }\n' >"$BUILD/relocated/main.c"
"$BUILD/relocated/builds/prefix/bin/x2c" build \
  --output "$BUILD/relocated/app" "$BUILD/relocated/main.c"
"$BUILD/relocated/app"

printf '%s\n' '#include <stdio.h>' 'int library_value(void);' \
  'int main(void) {' \
  '  printf("%d\n", library_value()); return 0;' '}' \
  >"$BUILD/direct/consumer.c"
"$host_cc" "$BUILD/direct/consumer.c" "$BUILD/direct/libdirect.a" \
  "$ROOT/builds/0/libx2c.a" -lm -o "$BUILD/direct/consumer"
[[ $("$BUILD/direct/consumer") == 9 ]] || exit 1

# A native caller compiled against an earlier runtime header still links:
# exported runtime functions stay exported.
printf '%s\n' 'extern int String_len(const char *);' \
  'int main(void) { return String_len((const char *) 0); }' \
  >"$BUILD/direct/native-caller.c"
"$host_cc" "$BUILD/direct/native-caller.c" "$ROOT/builds/0/libx2c.a" \
  -pthread -lm -o "$BUILD/direct/native-caller"
"$BUILD/direct/native-caller"

retained="$BUILD/direct/retained-link"
mkdir -p "$retained/first" "$retained/second"
for value in 1 2 3; do
  printf 'int library_value(void) { return %s; }\n' "$value" \
    >"$retained/value.c"
  "$host_cc" -c "$retained/value.c" -o "$retained/value.o"
  library_dir="$retained/second"
  if [[ $value == 3 ]]; then library_dir="$retained/first"; fi
  "$host_ar" rcs "$library_dir/libvalue.a" "$retained/value.o"
  "$X2C" build -v --build-dir "$retained/build" \
    --output "$retained/app" "$BUILD/direct/consumer.c" \
    -L "$retained/first" -L "$retained/second" -lvalue \
    >"$retained/$value.stdout" 2>"$retained/$value.stderr"
  [[ $("$retained/app") == "$value" ]] || exit 1
  if [[ $value != 1 ]]; then
    grep -Fq 'x2c: up-to-date compile ' "$retained/$value.stderr"
    grep -Fq 'x2c: link ' "$retained/$value.stderr"
  fi
done

# A dry run records no archive state, so after a failed archive step the next
# build still archives the object compiled from the current source.
archived="$BUILD/direct/retained-archive"
mkdir -p "$archived"
printf '#!/bin/sh\nexit 1\n' >"$archived/failing-ar"
chmod +x "$archived/failing-ar"
build_archive() {
  "$X2C" build --kind static-library --build-dir "$archived/build" \
    --output "$archived/libvalue.a" "$archived/value.c" "$@"
}
printf 'int library_value(void) { return 1; }\n' >"$archived/value.c"
build_archive >"$archived/first.stdout" 2>"$archived/first.stderr"
printf 'int library_value(void) { return 2; }\n' >"$archived/value.c"
set +e
build_archive --ar "$archived/failing-ar" >"$archived/failed.stdout" \
  2>"$archived/failed.stderr"
failed_archive_status=$?
set -e
[[ $failed_archive_status == 1 ]] || exit 1
build_archive -### >"$archived/dry.stdout" 2>"$archived/dry.stderr"
build_archive -v >"$archived/last.stdout" 2>"$archived/last.stderr"
"$host_cc" "$BUILD/direct/consumer.c" "$archived/libvalue.a" \
  -o "$archived/consumer"
[[ $("$archived/consumer") == 2 ]] || exit 1

# Binding groups belong to a translation unit.
bindings="$BUILD/binding-units"
mkdir -p "$bindings"
for unit in first second; do
  value=1
  if [[ $unit == second ]]; then value=2; fi
  printf '#define UNIT %s\n#define VALUE %s\n' "$unit" "$value" \
    >"$bindings/$unit.x"
  cat >>"$bindings/$unit.x" <<'EOF'
#include "x2c.x"
$lisp.binding(shared, "same")
static int value(void) { return VALUE; }
int UNIT(void) {
  Lisp first = Lisp.new(), second = Lisp.new();
  $lisp.install(first, shared);
  $lisp.install(first, shared);
  $lisp.install(second, shared);
  int result = first.eval_string("(same)").integer();
  int other = second.eval_string("(same)").integer();
  first.destroy();
  second.destroy();
  return result == other ? result : -1;
}
EOF
done
cat >"$bindings/main.x" <<'EOF'
int first(void);
int second(void);
int main(void) { return first() != 1 || second() != 2; }
EOF
"$X2C" build -j 1 --quiet --build-dir "$bindings/build" \
  --output "$bindings/app" "$bindings/first.x" "$bindings/second.x" \
  "$bindings/main.x" >"$bindings/build.stdout" 2>"$bindings/build.stderr"
"$bindings/app"

# Retained translation must follow newly selected x2c includes too.
for case in build:. build:nested script:nested; do
  kind=${case%%:*}
  suffix=${case#*:}
  python3 - "$X2C" "$BUILD/translation-reuse/$kind/$suffix" "$suffix" "$kind" <<'PY_XLAT_REUSE'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

from pathlib import Path
import os
import subprocess
import sys

compiler, directory, suffix, kind = sys.argv[1:]
suffix = Path(suffix)
root = Path(directory).resolve()
for name in ('first', 'second', 'source'):
    (root / name).mkdir(parents=True, exist_ok=True)
source = root / 'source/main.x'
source.write_text('#include "meta.x"\n'
                  f'#include "{suffix / "choice.x"}"\n'
                  'meta static List name(TypeInfo type) {\n'
                  '  String field = type.assoc(<fields>).car().car();\n'
                  '  return $!String{ $field };\n}\n'
                  'macro Expression $pick.name(Expr $p) => $name($p);\n'
                  'int main(void) { Pick p = {1};\n'
                  '  printf("%s\\n", $pick.name(p)); return 0; }\n')
(root / 'second' / suffix).mkdir(parents=True, exist_ok=True)
choice = root / 'first' / suffix / 'choice.x'
def write_choice(directory, field):
    text = f'typedef struct Pick {{ int {field}; }} Pick;\n'
    for extension in ('.x', '.h'):
        (directory / ('choice' + extension)).write_text(text)
write_choice(root / 'second' / suffix, 'first')
args = [compiler, 'build', '-v', '--build-dir', str(root / 'cache'),
        '--output', str(root / 'app'), '-I', str(root / 'first'),
        '-I', str(root / 'second'), str(source)]
env = dict(os.environ, X2C_CACHE_DIR=str(root / 'script-cache'))
if kind == 'script':
    text = source.read_text().replace('int main(void) { ', '')
    source.write_text('#!/usr/bin/env -S x2c script\n' +
                      text.replace(' return 0; }', ''))
    args = [compiler, 'script', '-v', '-I', str(root / 'first'),
            '-I', str(root / 'second'), str(source)]
def check(name, expected, cached):
    result = subprocess.run(args, env=env, text=True, capture_output=True)
    (root / (name + '.stderr')).write_text(result.stderr)
    assert result.returncode == 0, result.stderr
    if kind == 'script':
        output = result.stdout.strip()
        hit = 'x2c: translate ' not in result.stderr
    else:
        output = subprocess.check_output([str(root / 'app')], text=True).strip()
        hit = 'up-to-date translate ' in result.stderr
    assert output == expected, (name, output, expected)
    assert hit == cached, (name, result.stderr)
check('initial', 'first', False)
check('unchanged', 'first', True)
(root / 'first' / suffix).mkdir(parents=True, exist_ok=True)
write_choice(root / 'first' / suffix, 'second')
check('shadow', 'second', False)
check('shadow-unchanged', 'second', True)
choice.unlink()
(root / 'first' / suffix / 'choice.h').unlink()
check('removed', 'first', False)
check('removed-unchanged', 'first', True)
(root / 'extra').mkdir(exist_ok=True)
env['CPATH'] = str(root / 'extra')
check('environment', 'first', False)
check('environment-unchanged', 'first', True)
PY_XLAT_REUSE
done

# Reuse follows the native preprocessor, including newly selected headers
# and availability tests that do not add an included file to the depfile.
python3 - "$X2C" "$BUILD/native-reuse" <<'PY_NATIVE_REUSE'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import os
from pathlib import Path
import subprocess
import sys

compiler, directory = sys.argv[1:]
root = Path(directory).resolve()
for part in ('first', 'second'):
    (root / part).mkdir(parents=True)
source = root / 'main.c'
helper = root / 'helper.c'
helper.write_text('int helper(void) { return 0; }\n')
source.write_text('#include <stdio.h>\n#include <value.h>\n'
                  'int main(void) { printf("%d\\n", VALUE); }\n')
(root / 'second/value.h').write_text('#define VALUE 1\n')
args = [compiler, 'build', '-v', '-j', '2',
        '--build-dir', str(root / 'cache'),
        '--output', str(root / 'app'), str(source), str(helper)]
env = dict(os.environ, CPATH=str(root / 'second'))
def check(expected, name, reused=False):
    result = subprocess.run(args, env=env, text=True, capture_output=True)
    (root / (name + '.stderr')).write_text(result.stderr)
    assert result.returncode == 0, result.stderr
    output = subprocess.check_output([str(root / 'app')], text=True).strip()
    assert output == str(expected), (name, output, expected)
    hit = f'up-to-date compile {source}\n' in result.stderr
    assert hit == reused, result.stderr
check(1, 'initial')
check(1, 'unchanged', True)
(root / 'first/value.h').write_text('#define VALUE 2\n')
env['CPATH'] = str(root / 'first')
check(2, 'environment')
(root / 'first/value.h').unlink()
env.pop('CPATH')
args += ['-Xcc', '-I' + str(root / 'first'),
         '-Xcc', '-I' + str(root / 'second')]
check(1, 'search')
(root / 'first/value.h').write_text('#define VALUE 3\n')
check(3, 'shadow')
source.write_text('#include <stdio.h>\n'
                  '#if __has_include("optional.h")\n#define VALUE 4\n'
                  '#else\n#define VALUE 5\n#endif\n'
                  'int main(void) { printf("%d\\n", VALUE); }\n')
check(5, 'absent')
(root / 'optional.h').touch()
check(4, 'present')
check(4, 'present-unchanged', True)
PY_NATIVE_REUSE

printf '#include "x2c.x"\nint first_item(void) { return 5; }\n' \
  >"$BUILD/direct/a/item.x"
printf '#include "x2c.x"\nint second_item(void) { return 6; }\n' \
  >"$BUILD/direct/b/item.x"
printf '%s\n' 'int first_item(void); int second_item(void);' \
  'int main(void) {' \
  '  return first_item() + second_item() == 11 ? 0 : 1;' '}' \
  >"$BUILD/direct/collision-main.c"
"$X2C" build --build-dir "$BUILD/direct/collision-build" \
  --output "$BUILD/direct/collision" "$BUILD/direct/a/item.x" \
  "$BUILD/direct/b/item.x" "$BUILD/direct/collision-main.c"
"$BUILD/direct/collision"
[[ $(find "$BUILD/direct/collision-build/gen" -name item.c | wc -l |
      tr -d ' ') == 2 ]] || exit 1

# Build defaults respect the host and outer Make; explicit jobs own the limit.
# Parallel units retain separate same-stem outputs and prerequisite sets.
python3 - "$X2C" "$BUILD/direct" <<'PY_BUILD_JOBS'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import json
import os
import pathlib
import re
import subprocess
import sys

compiler = sys.argv[1]
root = pathlib.Path(sys.argv[2]).resolve()
env = dict(os.environ)
env.pop('MAKELEVEL', None)
count = os.sysconf('SC_NPROCESSORS_ONLN')
count = count if 0 < count <= 2147483647 else 1
for side, value in [('a', 5), ('b', 6)]:
    (root / side / (side + '-dep.x')).write_text(
        'int ' + side + '_value(void) { return ' + str(value) + '; }\n')
    name = 'first' if side == 'a' else 'second'
    (root / side / 'item.x').write_text(
        '#include "' + side + '-dep.x"\nint ' + name + '_item(void) { '
        'return ' + side + '_value(); }\n')
inputs = [str(root / side / name) for side in ('a', 'b')
          for name in ('item.x', side + '-dep.x')]
inputs.append(str(root / 'collision-main.c'))

def build(name, expected, options=(), level=None):
    run_env = dict(env)
    if level is not None:
        run_env['MAKELEVEL'] = level
    # Compare emitted bytes across output directories without mapped paths.
    args = [compiler, 'build', '--plain', '--no-source-map',
            '--build-dir', str(root / name),
            '--output', str(root / (name + '.exe')), *options, *inputs]
    result = subprocess.run(args + ['--verbose'], env=run_env,
                            capture_output=True, text=True)
    text = result.stdout + result.stderr
    (root / (name + '.log')).write_text(text)
    assert result.returncode == 0, text
    if expected > 1:
        assert f'translate with {min(expected, 4)} workers over 4 files' in text
    else:
        assert 'translate with' not in text
    result = subprocess.run(args, env=run_env, capture_output=True, text=True)
    receipt = result.stdout + result.stderr
    (root / (name + '.receipt.log')).write_text(receipt)
    assert result.returncode == 0, receipt
    assert re.search(r'using ' + str(expected) + r' jobs?\b', receipt), receipt
    subprocess.run([str(root / (name + '.exe'))], check=True)
    return text

build('jobs-serial', 1, ('-j1',))
build('jobs-parallel', 2, ('-j2',))
build('jobs-default', count)
build('jobs-make', 1, level='1')
build('jobs-override', 2, ('-j2',), level='1')
serial = root / 'jobs-serial/gen'
parallel = root / 'jobs-parallel/gen'
for source in serial.glob('*/*'):
    if source.suffix in ('.c', '.h'):
        assert source.read_bytes() == (
            parallel / source.relative_to(serial)).read_bytes(), source
for depfile in parallel.glob('*/item.d'):
    text = depfile.read_text()
    side = 'a' if str(root / 'a/item.x') in text else 'b'
    other = 'b' if side == 'a' else 'a'
    assert str(root / side / (side + '-dep.x')) in text, text
    assert str(root / other / (other + '-dep.x')) not in text, text
(root / 'a/a-dep.x').write_text('int a_value(void) { return 5 + 0; }\n')
result = subprocess.run(
    [compiler, 'build', '--no-source-map', '--verbose', '-j2', '--build-dir',
     str(root / 'jobs-parallel'), '--output',
     str(root / 'jobs-parallel.exe'), *inputs], env=env,
    capture_output=True, text=True)
assert result.returncode == 0, result.stderr
assert result.stderr.count('x2c: up-to-date translate') == 2, result.stderr
assert 'translate with 2 workers over 2 files' in result.stderr, result.stderr
(root / 'a/item.x').write_text('int broken(void) { return (1; }\n')
result = subprocess.run(
    [compiler, 'build', '-j2', '--build-dir', str(root / 'jobs-failing'),
     '--output', str(root / 'jobs-failing.exe'), *inputs], env=env,
    capture_output=True, text=True)
assert result.returncode != 0
assert not (root / 'jobs-failing.exe').exists()

package = root / 'packages/sample'
(package / 'src').mkdir(parents=True)
(package / 'builds').mkdir()
(package / 'src/sample.x').write_text('int value(void);\n')
(package / 'builds/sample.h').write_text('')
(root / 'first.x').write_text('import "sample"; int first(void) { return 1; }\n')
(root / 'later.x').write_text('int later(void) { return 2; }\n')
database = root / 'package-order.json'
result = subprocess.run(
    [compiler, 'build', '-j2', '--kind', 'static-library', '--package-dir',
     str(root / 'packages'), '--build-dir', str(root / 'package-order'),
     '--compile-commands', str(database), '--output', str(root / 'order.a'),
     str(root / 'first.x'), str(root / 'later.x')], env=env,
    capture_output=True, text=True)
assert result.returncode == 0, result.stderr
row = next(row for row in json.loads(database.read_text())
           if pathlib.Path(row['file']).name == 'first.c')
args = row['arguments']
dirs = [args[i + 1] for i, arg in enumerate(args) if arg == '-iquote']
first = next(i for i, path in enumerate(dirs) if '/gen/first-' in path)
later = next(i for i, path in enumerate(dirs) if '/gen/later-' in path)
assert first < dirs.index(str(package / 'builds')) < later, dirs
assert dirs.index(str(package / 'builds')) < dirs.index(str(package / 'src')) < later
PY_BUILD_JOBS

"$X2C" build -c --output "$BUILD/direct/single.o" \
  "$BUILD/direct/source.c"
[[ -f "$BUILD/direct/single.o" ]] || exit 1
"$X2C" build -c --build-dir "$BUILD/direct/multiple-objects" \
  "$BUILD/direct/helper.x" "$BUILD/direct/source.c"
[[ $(find "$BUILD/direct/multiple-objects/obj" -name '*.o' | wc -l |
      tr -d ' ') == 2 ]] || exit 1

set +e
"$X2C" build -c --output "$BUILD/direct/ambiguous.o" \
  "$BUILD/direct/source.c" "$BUILD/direct/object.c" \
  >"$BUILD/direct/compile-only.stdout" \
  2>"$BUILD/direct/compile-only.stderr"
compile_only_status=$?
X2C_CACHE_DIR="$BUILD/direct/run-cache" "$X2C" run "$BUILD/direct/one.x" \
  >"$BUILD/direct/run.stdout" 2>"$BUILD/direct/run.stderr"
run_status=$?
set -e
[[ $compile_only_status == 2 && $run_status == 0 ]] || exit 1
[[ $(cat "$BUILD/direct/run.stdout") == one ]] || exit 1
grep -q '^Built executable .* in ' "$BUILD/direct/run.stderr"

# Defaults, retained builds, and directory aliases share the native driver.
python3 - "$X2C" "$BUILD/defaults" <<'PY_DEFAULTS'
import json
import pathlib
import subprocess
import sys

compiler, directory = sys.argv[1:]
root = pathlib.Path(directory)
root.mkdir()
(root / 'first.x').write_text('int first(void) { return 42; }\n')
(root / 'main.c').write_text(
    'int first(void); int main(void) { return first() != 42; }\n')

def run(*args, cwd=root, status=0):
    result = subprocess.run([compiler, *args], cwd=cwd, text=True,
                            capture_output=True)
    assert result.returncode == status, (args, result.stdout, result.stderr)
    return result

run('build', '-q', 'first.x', 'main.c')
assert (root / 'a.out').is_file()
subprocess.run([str(root / 'a.out')], check=True)
run('build', '-q', '-c', 'first.x', 'main.c')
assert all((root / name).is_file() for name in ['first.o', 'main.o'])
run('build', '-q', 'first.o', 'main.o', '-o', 'linked')
subprocess.run([str(root / 'linked')], check=True)
run('build', '-q', '-c', 'first.x')
run('build', '-q', '--kind', 'static-library', 'first.x')
assert (root / 'libfirst.a').is_file()
module = run('build', '-###', '--kind', 'meta-module', 'first.x')
assert '-o first.so' in module.stderr, module.stderr

for options, product in [(['-o', 'short'], 'short'),
                         (['-oattached'], 'attached'),
                         (['-o', 'unused', '--output', 'long'], 'long'),
                         (['--output', 'unused', '-olast'], 'last')]:
    run('build', '-q', 'first.x', 'main.c', *options)
    assert (root / product).is_file()
assert not (root / 'unused').exists()
run('run', '-q', '-oran', 'first.x', 'main.c')
assert (root / 'ran').is_file()
run('run', '-q', '--output', 'long-ran', 'first.x', 'main.c')
assert (root / 'long-ran').is_file()
run('translate', '-o', 'bad', 'first.x', status=2)
for options in [['--build-dir='], ['--build-dir', ''], ['--save-temps=']]:
    result = run('build', *options, 'first.x', 'main.c', status=2)
    assert 'requires' in result.stderr

# Every retention spelling enables reuse, and input changes rebuild.
for index, (options, work) in enumerate([
        (['--save-temps'], '.x2c-build'),
        (['--save-temps=saved'], 'saved'),
        (['--build-dir', 'named'], 'named'),
        (['--compile-commands', 'commands.json'], '.x2c-build')]):
    command = ['build', '-q', '-v', *options, 'first.x', 'main.c']
    run(*command)
    warm = run(*command)
    assert 'x2c: compile ' not in warm.stderr, warm.stderr
    assert 'up-to-date compile' in warm.stderr, warm.stderr
    assert (root / work / '.x2c-state').is_dir()
    with (root / 'main.c').open('a') as source:
        source.write(f'int changed_{index}(void) {{return 1;}}\n')
    assert 'x2c: compile ' in run(*command).stderr

for options, chosen, ignored in [
    (['--build-dir', 'ignored1', '--save-temps=chosen1'], 'chosen1', 'ignored1'),
    (['--save-temps=ignored2', '--build-dir', 'chosen2', '--save-temps'],
     'chosen2', 'ignored2')]:
    run('build', '-q', *options, 'first.x', 'main.c')
    assert (root / chosen / '.x2c-state').is_dir()
    assert not (root / ignored).exists()

run('build', '-q', '-c', '--save-temps', '--compile-commands', 'objects.json',
    'first.x', 'main.c')
rows = json.loads((root / 'objects.json').read_text())
assert {row['output'] for row in rows} == {'first.o', 'main.o'}, rows
run('build', '-q', '-c', '--save-temps=objects', 'first.x', 'main.c')
assert len(list((root / 'objects/obj').glob('*.o'))) == 2
(root / 'other').mkdir()
(root / 'other/first.c').write_text('int other(void) {return 0;}\n')
(root / 'collision').mkdir()
run('build', '-q', '-c', '../first.x', '../other/first.c',
    cwd=root / 'collision', status=2)
assert not list((root / 'collision').iterdir())
run('translate', '--out-dir', 'main.c', 'first.x', status=2)
run('build', '-q', '-c', '--build-dir', 'separate', 'first.x', 'other/first.c')
assert len(list((root / 'separate/obj').glob('*.o'))) == 2

(root / 'nested').mkdir()
(root / 'x2c.toml').write_text(
    '[project]\nbuild-dir="configured"\n'
    '[target.app]\nsources=["first.x", "main.c"]\n')
run('build', '-q', '--save-temps', cwd=root / 'nested')
assert (root / 'configured/app').is_file()
run('build', '-q', '--save-temps=override', '-omanifest-app',
    cwd=root / 'nested')
assert (root / 'nested/manifest-app').is_file()
assert (root / 'nested/override/.x2c/app/.x2c-state').is_dir()
run('run', '-q', '--save-temps=override', '-omanifest-app',
    cwd=root / 'nested')
PY_DEFAULTS

cat >"$BUILD/direct/terminal.c" <<'EOF'
#include <stdio.h>
#include <unistd.h>
int main(void) {
  printf("ready tty=%d%d%d\n", isatty(0), isatty(1), isatty(2));
  fflush(stdout);
  return getchar() == 'x' ? 23 : 1;
}
EOF
python3 - "$X2C" "$BUILD/direct/terminal.c" <<'PY'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import os
import pty
import select
import signal
import subprocess
import sys
import time

master, slave = pty.openpty()
process = subprocess.Popen(
    [sys.argv[1], 'run', sys.argv[2]],
    stdin=slave, stdout=slave, stderr=slave, start_new_session=True)
os.close(slave)
try:
    output = b''
    deadline = time.monotonic() + 20
    while b'ready tty=111' not in output:
        remaining = deadline - time.monotonic()
        assert remaining > 0, 'run withheld the terminal prompt: ' + repr(output)
        if select.select([master], [], [], remaining)[0]:
            output += os.read(master, 65536)
    os.write(master, b'x\n')
    assert process.wait(timeout=10) == 23
finally:
    if process.poll() is None:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
    os.close(master)
PY

# A terminal build clears its active progress line before each receipt.
python3 - "$X2C" "$BUILD/direct/progress" <<'PY_PROGRESS'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import os
import pathlib
import pty
import select
import shutil
import subprocess
import sys

compiler = sys.argv[1]
root = pathlib.Path(sys.argv[2])
root.mkdir()
wrapper = root / 'slow-cc'
wrapper.write_text('#!/bin/sh\nsleep 0.3\nexec "$PROGRESS_CC" "$@"\n')
wrapper.chmod(0o755)
sources = []
for name in ('first', 'second'):
    source = root / (name + '.c')
    source.write_text('int ' + name + '(void) { return 0; }\n')
    sources.append(str(source))
env = dict(os.environ, PROGRESS_CC=shutil.which('cc'), TERM='xterm')
env.pop('MAKELEVEL', None)
master, slave = pty.openpty()
process = subprocess.Popen(
    [compiler, 'build', '-c', '-j1', '--cc', str(wrapper),
     '--build-dir', str(root / 'build'), *sources],
    stdin=subprocess.DEVNULL, stdout=slave, stderr=slave, env=env)
os.close(slave)
output = b''
try:
    while True:
        if not select.select([master], [], [], 20)[0]:
            break
        try:
            data = os.read(master, 65536)
        except OSError:
            break
        if not data:
            break
        output += data
    status = process.wait(timeout=20)
finally:
    if process.poll() is None:
        process.kill()
        process.wait()
    os.close(master)
assert b'Compile [' in output, output
assert status == 0, (status, output)
PY_PROGRESS

"$X2C" build -### --build-dir "$BUILD/direct/matched-dry" \
  "$BUILD/direct/source.c" >"$BUILD/direct/matched.stdout" \
  2>"$BUILD/direct/matched.stderr"
grep -Fq "$ROOT/builds/0/libx2c.a" "$BUILD/direct/matched.stderr"
[[ ! -e "$BUILD/direct/matched-dry" ]] || exit 1

python3 - "$X2C" "$BUILD/scheduling" <<'PY_SCHEDULING'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import os
from pathlib import Path
import shutil
import subprocess
import sys

compiler, directory = sys.argv[1:]
root = Path(directory)
root.mkdir()
wrapper = root / 'cc-wrapper'
wrapper.write_text(r"""#!/usr/bin/env python3
import fcntl
import os
from pathlib import Path
import subprocess
import sys
import time

if '-c' not in sys.argv:
    os.execv(os.environ['SCHEDULING_CC'],
             [os.environ['SCHEDULING_CC'], *sys.argv[1:]])
root = Path(os.environ['SCHEDULING_STATE'])
name = Path(sys.argv[sys.argv.index('-c') + 1]).stem

def event(kind):
    with (root / 'events').open('a') as output:
        fcntl.flock(output, fcntl.LOCK_EX)
        output.write(kind + ' ' + name + '\n')
        output.flush()

event('start')
print('stdout-' + name, flush=True)
print('stderr-' + name, file=sys.stderr, flush=True)
if name == 'third':
    (root / 'third-started').touch()
if name == 'first':
    marker = 'second-finished' if os.environ['SCHEDULING_FAIL'] else 'third-started'
    deadline = time.monotonic() + 5
    while not (root / marker).exists():
        if time.monotonic() >= deadline:
            event('timeout')
            sys.exit(98)
        time.sleep(0.005)
    if os.environ['SCHEDULING_FAIL']:
        time.sleep(0.1)
if name == 'second' and os.environ['SCHEDULING_FAIL']:
    event('finish')
    (root / 'second-finished').touch()
    sys.exit(23)
status = subprocess.call([os.environ['SCHEDULING_CC'], *sys.argv[1:]])
event('finish')
sys.exit(status)
""")
wrapper.chmod(0o755)
sources = []
for name in ('first', 'second', 'third'):
    source = root / (name + '.c')
    source.write_text('int ' + name + '(void) { return 0; }\n')
    sources.append(str(source))
for fail in (False, True):
    state = root / ('failure' if fail else 'success')
    state.mkdir()
    env = dict(os.environ, SCHEDULING_STATE=str(state),
               SCHEDULING_FAIL='1' if fail else '',
               SCHEDULING_CC=shutil.which('cc'))
    result = subprocess.run(
        [compiler, 'build', '-c', '-j2', '--cc', str(wrapper),
         '--build-dir', str(state / 'build'), *sources],
        env=env, text=True, capture_output=True, timeout=20)
    (state / 'stdout').write_text(result.stdout)
    (state / 'stderr').write_text(result.stderr)
    assert (result.returncode != 0) == fail, result.stderr
    active = set()
    started = set()
    for row in (state / 'events').read_text().splitlines():
        kind, name = row.split()
        if kind == 'start':
            assert name not in started
            started.add(name)
            active.add(name)
            assert len(active) <= 2
        else:
            assert kind == 'finish', row
            active.remove(name)
    assert not active, 'build returned before draining its children'
    assert started == ({'first', 'second'} if fail else
                       {'first', 'second', 'third'})
    for name in started:
        assert result.stderr.count('stdout-' + name) == 1
        assert result.stderr.count('stderr-' + name) == 1
    if fail:
        assert 'compile failed with status 23' in result.stderr
PY_SCHEDULING

python3 - "$X2C" "$BUILD/compile-commands" <<'PY_COMMANDS'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

compiler, directory = sys.argv[1:]
root = Path(directory).resolve()
root.mkdir()
source = root / 'native space.c'
source.write_text('int main(void) { return 0; }\n')
helper = root / 'helper.x'
helper.write_text('int helper(void) { return 7; }\n')
wrapper = root / 'compiler wrapper'
capture = root / 'actual.jsonl'
wrapper.write_text(r'''#!/usr/bin/env python3
import json
import os
import sys
if '-c' in sys.argv:
    with open(os.environ['DB_CAPTURE'], 'a') as output:
        output.write(json.dumps(sys.argv) + '\n')
os.execv(os.environ['DB_CC'], [os.environ['DB_CC'], *sys.argv[1:]])
''')
wrapper.chmod(0o755)
env = dict(os.environ, DB_CAPTURE=str(capture), DB_CC=shutil.which('cc'))
database = root / 'compile_commands.json'
command = [compiler, 'build', '-c', '--compile-commands', str(database),
           '--build-dir', 'build space', '--cc', str(wrapper),
           '-Xcc', '-DDB_TEXT="a\\\"b\\\\c"',
           '-Xcc', '-fdebug-prefix-map=a\tb\nc"\\=mapped',
           str(source), str(helper)]
def run(command, name, status=0):
    result = subprocess.run(command, cwd=root, env=env, text=True,
                            capture_output=True, timeout=30)
    (root / (name + '.stderr')).write_text(result.stderr)
    assert result.returncode == status, result.stderr
    return result
run(command, 'first')
first = database.read_bytes()
rows = json.loads(first)
actual = [json.loads(row) for row in capture.read_text().splitlines()]
assert len(rows) == len(actual) == 2
for row, argv in zip(rows, actual):
    assert row['directory'] == str(root)
    assert row['arguments'] == argv
    assert row['file'] == argv[argv.index('-c') + 1]
    assert row['output'] == argv[argv.index('-o') + 1]
    assert (root / row['file']).is_file()
    assert (root / row['output']).is_file()
objects = [str(root / row['output']) for row in rows]
run([compiler, 'build', '--kind', 'static-library',
     '--compile-commands', 'empty.json', '--output', 'libempty.a', *objects],
    'objects-only')
assert json.loads((root / 'empty.json').read_text()) == []
capture.unlink()
run(command, 'warm')
assert database.read_bytes() == first
assert not capture.exists(), 'warm build executed a native compilation'
run(command[:2] + ['-###'] + command[2:], 'dry')
assert database.read_bytes() == first
assert not capture.exists()
source.write_text('int broken( {\n')
run(command, 'failure', 1)
assert database.read_bytes() == first
assert not list(root.glob('compile_commands.json.tmp.*'))
run_source = root / 'run.x'
run_source.write_text('int main(void) { return 23; }\n')
run([compiler, 'run', '--compile-commands', 'run.json', str(run_source)],
    'run', 23)
run_rows = json.loads((root / 'run.json').read_text())
assert len(run_rows) == 1
assert (root / run_rows[0]['file']).is_file()
assert '.x2c-build' in run_rows[0]['file']
assert (root / run_rows[0]['output']).is_file()
blocked = root / 'db-directory'
blocked.mkdir()
run([compiler, 'build', '-c', '--compile-commands', str(blocked), str(helper)],
    'write-failure', 1)
assert blocked.is_dir()
assert not list(root.glob('db-directory.tmp.*'))
run([compiler, 'build', '-c', '--compile-commands', 'bytes.json',
     '-D', b'DB_BYTES=\xff', str(helper)], 'bytes')
bytes_rows = json.loads((root / 'bytes.json').read_bytes())
assert 'DB_BYTES=\ufffd' in bytes_rows[0]['arguments']
print('compilation database argv, cache, retention, failure, run: passed')
PY_COMMANDS

X2C="$X2C" sh "$ROOT/unittest/probes/run-project-libraries.sh"

manifest="$BUILD/manifest"
mkdir -p "$manifest/src" "$manifest/nested" "$manifest/include"
printf 'int leaf_value(void) { return 8; }\n' >"$manifest/src/leaf.x"
printf '%s\n' '#include "x2c.x"' '#include "leaf.x"' \
  'int core_value(void) { return leaf_value(); }' \
  >"$manifest/src/core.x"
printf '#define NATIVE_VALUE 2\n' >"$manifest/include/native.h"
printf '%s\n' '#include "native.h"' 'int native_value(void) {' \
  '  return NATIVE_VALUE;' '}' >"$manifest/src/native.c"
printf '%s\n' '#include "x2c.x"' \
  'int core_value(void); int native_value(void);' 'int main(void) {' \
  '  int value = core_value() + native_value();' \
  '  printf("%d\n", value); return 0;' '}' >"$manifest/src/main.x"
printf 'int main(void) { return 99; }\n' >"$manifest/src/excluded.x"
{
  printf '[project]\n'
  printf 'name = "manifest-probe"\n'
  printf 'default-target = "app"\n'
  printf 'build-dir = "out"\n\n'
  printf '[target.core]\n'
  printf 'kind = "static-library"\n'
  printf 'sources = ["src/**/core.x", "src/leaf.x"]\n\n'
  printf '[target.app]\n'
  printf 'sources = ["src/*.x", "src/native.c"]\n'
  printf 'exclude = ["src/core.x", "src/leaf.x", "src/excluded.x"]\n'
  printf 'dependencies = ["core"]\n'
  printf 'include-dirs = ["include"]\n\n'
  printf '[target.app.profile.release]\n'
  printf 'optimization = "O2"\n'
  printf 'debug = true\n'
} >"$manifest/x2c.toml"

(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --compile-commands "$manifest/compile_commands.json") \
  >"$manifest/first.stdout" 2>"$manifest/first.stderr"
[[ $("$manifest/out/app") == 10 ]] || exit 1
grep -Fq "excluded $manifest/src/excluded.x from target app" \
  "$manifest/first.stderr"
archive_line=$(grep -n '^x2c: archive ' "$manifest/first.stderr" |
  cut -d: -f1)
link_line=$(grep -n '^x2c: link ' "$manifest/first.stderr" |
  cut -d: -f1)
[[ $archive_line -lt $link_line ]] || exit 1
grep -Fq -- '-O2 -g' "$manifest/first.stderr"

cp "$manifest/compile_commands.json" "$manifest/commands-first.json"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --compile-commands "$manifest/compile_commands.json") \
  >"$manifest/noop.stdout" 2>"$manifest/noop.stderr"
cmp "$manifest/commands-first.json" "$manifest/compile_commands.json"
python3 - "$manifest" <<'PY_MANIFEST_COMMANDS'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
rows = json.loads((root / 'compile_commands.json').read_text())
assert len(rows) == 4
assert {Path(row['file']).stem for row in rows} == {'core', 'leaf', 'main', 'native'}
for row in rows:
    assert row['directory'] == str(root / 'nested')
    assert Path(row['file']).is_file()
    assert Path(row['output']).is_file()
    argv = row['arguments']
    assert argv[argv.index('-c') + 1] == row['file']
    assert argv[argv.index('-o') + 1] == row['output']
PY_MANIFEST_COMMANDS
[[ $(grep -c '^x2c: up-to-date ' "$manifest/noop.stderr") == 8 ]] || exit 1
[[ $(grep -c '^x2c: compile ' "$manifest/noop.stderr") == 0 ]] || exit 1
grep -Fq 'x2c: up-to-date archive ' "$manifest/noop.stderr"
grep -Fq 'x2c: link ' "$manifest/noop.stderr"

printf '\n  # A presentation-only manifest edit.\n\n' >>"$manifest/x2c.toml"
(cd "$manifest/nested" && "$X2C" build -v --profile release) \
  >"$manifest/comment.stdout" 2>"$manifest/comment.stderr"
[[ $(grep -c '^x2c: up-to-date ' "$manifest/comment.stderr") == 8 ]] || exit 1
[[ $(grep -c '^x2c: compile ' "$manifest/comment.stderr") == 0 ]] || exit 1
[[ $("$manifest/out/app") == 10 ]] || exit 1

printf 'defines = ["MANIFEST_PROBE=1"]\n' >>"$manifest/x2c.toml"
(cd "$manifest/nested" && "$X2C" build -v --profile release) \
  >"$manifest/setting.stdout" 2>"$manifest/setting.stderr"
[[ $(grep -c '^x2c: compile ' "$manifest/setting.stderr") == 2 ]] || exit 1
grep '^x2c: compile ' "$manifest/setting.stderr" |
  grep -Fq -- '-DMANIFEST_PROBE=1'
grep -Fq 'x2c: up-to-date archive ' "$manifest/setting.stderr"
[[ $("$manifest/out/app") == 10 ]] || exit 1

printf '%s\n' '#include "x2c.x"' \
  'int core_value(void); int native_value(void);' 'int main(void) {' \
  '  int value = core_value() + native_value();' \
  '  printf("%d\n", value); return value < 0;' '}' \
  >"$manifest/src/main.x"
(cd "$manifest/nested" && "$X2C" build -v --profile release) \
  >"$manifest/source.stdout" 2>"$manifest/source.stderr"
[[ $(grep -c '^x2c: translate ' "$manifest/source.stderr") == 1 ]] || exit 1
[[ $(grep -c '^x2c: compile ' "$manifest/source.stderr") == 1 ]] || exit 1

printf 'int leaf_value(void) { return 10; }\n' >"$manifest/src/leaf.x"
(cd "$manifest/nested" && "$X2C" build -v --profile release) \
  >"$manifest/xdep.stdout" 2>"$manifest/xdep.stderr"
grep -Fq "x2c: translate --out-dir" "$manifest/xdep.stderr"
grep -Fq "$manifest/src/core.x" "$manifest/xdep.stderr"
grep -Fq "x2c: archive " "$manifest/xdep.stderr"
[[ $("$manifest/out/app") == 12 ]] || exit 1

printf '#define NATIVE_VALUE 3\n' >"$manifest/include/native.h"
(cd "$manifest/nested" && "$X2C" build -v --profile release) \
  >"$manifest/cdep.stdout" 2>"$manifest/cdep.stderr"
[[ $(grep -c '^x2c: compile ' "$manifest/cdep.stderr") == 1 ]] || exit 1
grep -Fq "$manifest/src/native.c" "$manifest/cdep.stderr"
[[ $("$manifest/out/app") == 13 ]] || exit 1

(cd "$manifest/nested" && "$X2C" build -v --profile release -O0) \
  >"$manifest/override.stdout" 2>"$manifest/override.stderr"
grep '^x2c: compile ' "$manifest/override.stderr" |
  grep -Fq -- '-O0'
if grep '^x2c: compile ' "$manifest/override.stderr" |
   grep -Fq -- '-O2'; then
  echo "an -O0 override left -O2 on the compile command" >&2
  exit 1
fi

(cd "$manifest/nested" && "$X2C" build -v) \
  >"$manifest/profile-change.stdout" \
  2>"$manifest/profile-change.stderr"
[[ $(grep -c '^x2c: compile ' "$manifest/profile-change.stderr") -ge 1 ]] || exit 1

real_cc=$(command -v cc)
printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$real_cc" \
  >"$manifest/cc-wrapper"
chmod +x "$manifest/cc-wrapper"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --cc "$manifest/cc-wrapper") >"$manifest/tool-first.stdout" \
  2>"$manifest/tool-first.stderr"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --cc "$manifest/cc-wrapper") >"$manifest/tool-noop.stdout" \
  2>"$manifest/tool-noop.stderr"
[[ $(grep -c '^x2c: compile ' "$manifest/tool-noop.stderr") == 0 ]] || exit 1
printf '#!/usr/bin/env bash\n# changed identity\nexec "%s" "$@"\n' "$real_cc" \
  >"$manifest/cc-wrapper"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --cc "$manifest/cc-wrapper") >"$manifest/tool-change.stdout" \
  2>"$manifest/tool-change.stderr"
[[ $(grep -c '^x2c: compile ' "$manifest/tool-change.stderr") -ge 1 ]] || exit 1

rm "$manifest/out/app"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --cc "$manifest/cc-wrapper") >"$manifest/removed.stdout" \
  2>"$manifest/removed.stderr"
[[ $(grep -c '^x2c: link ' "$manifest/removed.stderr") == 1 ]] || exit 1

final_state=$(find "$manifest/out/.x2c/core/.x2c-state" \
  -name 'final-*' -type f)
printf 'corrupt private state\n' >"$final_state"
(cd "$manifest/nested" && "$X2C" build -v --profile release \
  --cc "$manifest/cc-wrapper") >"$manifest/corrupt.stdout" \
  2>"$manifest/corrupt.stderr"
[[ $(grep -c '^x2c: link ' "$manifest/corrupt.stderr") == 1 ]] || exit 1
[[ $(grep -c '^x2c: archive ' "$manifest/corrupt.stderr") == 1 ]] || exit 1

"$X2C" run --manifest-path "$manifest/x2c.toml" \
  --profile release -- -leading program.x \
  >"$manifest/run.stdout" 2>"$manifest/run.stderr"
[[ $(cat "$manifest/run.stdout") == 13 ]] || exit 1

mkdir -p "$manifest/direct-nearby"
printf '[broken\n' >"$manifest/direct-nearby/x2c.toml"
printf 'int main(void) { return 0; }\n' \
  >"$manifest/direct-nearby/main.c"
(cd "$manifest/direct-nearby" && "$X2C" build \
  --output explicit main.c)
[[ -x "$manifest/direct-nearby/explicit" ]] || exit 1

{
  printf '[target.a]\n'
  printf 'sources = ["src/native.c"]\n'
  printf 'dependencies = ["b"]\n'
  printf '[target.b]\n'
  printf 'kind = "static-library"\n'
  printf 'sources = ["src/native.c"]\n'
  printf 'dependencies = ["a"]\n'
} >"$manifest/cycle.toml"
{
  printf '[target.missing]\n'
  printf 'sources = ["src/no-match-*.x"]\n'
} >"$manifest/unmatched.toml"
set +e
"$X2C" build --manifest-path "$manifest/cycle.toml" --target a \
  >"$manifest/cycle.stdout" 2>"$manifest/cycle.stderr"
cycle_manifest_status=$?
"$X2C" build --manifest-path "$manifest/unmatched.toml" \
  >"$manifest/unmatched.stdout" 2>"$manifest/unmatched.stderr"
unmatched_status=$?
set -e
[[ $cycle_manifest_status == 2 && $unmatched_status == 2 ]] || exit 1
grep -Fq 'target dependency cycle' "$manifest/cycle.stderr"
grep -Fq 'unmatched source pattern' "$manifest/unmatched.stderr"

# A glob matches a source that is a link to a file, as naming it does.
mkdir -p "$manifest/linked/src" "$manifest/linked/real"
printf 'int main(void) { return 0; }\n' >"$manifest/linked/real/main.x"
ln -s ../real/main.x "$manifest/linked/src/main.x"
printf '[target.linked]\nsources = ["src/*.x"]\n' \
  >"$manifest/linked/x2c.toml"
"$X2C" build -q --manifest-path "$manifest/linked/x2c.toml" \
  --output "$manifest/linked/app"
[[ -x "$manifest/linked/app" ]] || exit 1

equivalent="$BUILD/equivalent"
mkdir -p "$equivalent"
printf 'int main(void) { return 0; }\n' >"$equivalent/main.c"
{
  printf '[project]\n'
  printf 'default-target = "app"\n'
  printf '[target.app]\n'
  printf 'sources = ["main.c"]\n'
} >"$equivalent/x2c.toml"
"$X2C" build -### --manifest-path "$equivalent/x2c.toml" \
  --build-dir "$equivalent/build" --output "$equivalent/app" \
  >"$equivalent/manifest.stdout" 2>"$equivalent/manifest.stderr"
"$X2C" build -### --build-dir "$equivalent/build/.x2c/app" \
  --output "$equivalent/app" "$equivalent/main.c" \
  >"$equivalent/direct.stdout" 2>"$equivalent/direct.stderr"
cmp "$equivalent/manifest.stderr" "$equivalent/direct.stderr"

# A build that keeps a build directory but cannot read its own fingerprint
# treats that as a cache miss and builds. Without PATH, some host linkers
# cannot find their own tools, so the build stops at the object.
nostate="$BUILD/no-state"
mkdir -p "$nostate"
printf 'int main(void) { printf("built\\n"); return 0; }\n' \
  >"$nostate/hello.x"
for run in first second; do
  rm -f "$nostate/out.o"
  (cd "$nostate" && env -u PATH "$X2C" build -c --plain --build-dir bd \
    --output out.o hello.x) >"$nostate/$run.stdout" 2>"$nostate/$run.stderr"
  [[ -s "$nostate/out.o" ]] || exit 1
done

# A state record, depfile, or script record that is not text is out of date,
# as a missing one is, so the next build runs. Pruning keeps a cache entry
# whose recorded source is not text, as it keeps an unreadable one.
corrupt="$BUILD/corrupt-state"
mkdir -p "$corrupt"
printf 'int main(void) { printf("built\\n"); return 0; }\n' >"$corrupt/c.x"
corrupt_build() {
  "$X2C" build -q --build-dir "$corrupt/bd" --output "$corrupt/c" \
    "$corrupt/c.x"
  [[ $("$corrupt/c") == built ]]
}
corrupt_build
for record in "$corrupt"/bd/.x2c-state/* "$corrupt"/bd/gen/*/c.d; do
  printf '\0' >>"$record"
  corrupt_build
done
corrupt_script() {
  local output
  output=$(X2C_CACHE_DIR="$corrupt/cache" "$X2C" script "$@" "$corrupt/c.x")
  [[ $output == built ]]
}
corrupt_script
mkdir "$corrupt/cache/scripts/stale"
printf '%s\0' "$corrupt/gone.x" >"$corrupt/cache/scripts/stale/source"
corrupt_script --rebuild
[[ -d "$corrupt/cache/scripts/stale" ]] || exit 1
printf '\0' >>"$(echo "$corrupt"/cache/scripts/c-*/.x2c-state/script)"
corrupt_script
printf 'int one(void) => 1;\n' >"$corrupt/one.x"
printf 'int two(void) => 2;\n' >"$corrupt/two.x"
"$X2C" translate -q --out-dir "$corrupt/out" "$corrupt/one.x"
printf '\0' >>"$corrupt/out/one.d"
"$X2C" translate -q -j 2 --out-dir "$corrupt/out" "$corrupt/one.x" \
  "$corrupt/two.x"

# A path holding a percent is a path, not a format.
percent="$BUILD/percent"
mkdir -p "$percent"
printf 'int main(void) { printf("percent\\n"); return 0; }\n' \
  >"$percent/r%s.x"
[[ $("$X2C" run -q "$percent/r%s.x") == percent ]] || exit 1
"$X2C" build -q --output "$percent/out" "$percent/r%s.x"
[[ $("$percent/out") == percent ]] || exit 1
X2C_CACHE_DIR="$percent/cache" "$X2C" script "$percent/r%s.x" \
  >"$percent/script.stdout"
[[ $(cat "$percent/script.stdout") == percent ]] || exit 1
X2C_CACHE_DIR="$percent/cache" "$X2C" script "$percent/r%s.x" \
  >"$percent/warm.stdout"
[[ $(cat "$percent/warm.stdout") == percent ]] || exit 1

# A requested dump is data on stdout.
[[ -s $("$X2C" translate --dump-cpp "$percent/r%s.x" \
  >"$percent/cpp.stdout" 2>"$percent/cpp.stderr"; echo "$percent/cpp.stdout") ]] || exit 1
[[ ! -s "$percent/cpp.stderr" ]] || exit 1
"$X2C" translate --dump-cpp-text "$percent/r%s.x" >"$percent/cpp-text.stdout"
cmp "$percent/cpp.stdout" "$percent/cpp-text.stdout"

# A long option carries its value after '=' as it does as a separate word.
joined="$BUILD/joined"
mkdir -p "$joined/out"
printf 'int main(void) { return 0; }\n' >"$joined/main.x"
"$X2C" build -q --jobs=2 --output "$joined/app" "$joined/main.x"
[[ -x "$joined/app" ]] || exit 1
"$X2C" translate --out-dir="$joined/out" "$joined/main.x" >/dev/null
[[ -f "$joined/out/main.c" ]] || exit 1
set +e
"$X2C" build -q --plain=yes --output "$joined/app" "$joined/main.x" \
  2>"$joined/value.stderr"
joined_status=$?
set -e
[[ $joined_status == 2 ]] || exit 1
grep -Fq "option '--plain' takes no value" "$joined/value.stderr"

# Manifest options describe a manifest build, so operands refuse them.
set +e
"$X2C" build -q --target app --output "$joined/app" "$joined/main.x" \
  2>"$joined/target.stderr"
joined_target=$?
"$X2C" build -q --profile release --output "$joined/app" "$joined/main.x" \
  2>"$joined/profile.stderr"
joined_profile=$?
"$X2C" build -q -c --manifest-path "$manifest/x2c.toml" \
  2>"$joined/compile.stderr"
joined_compile=$?
set -e
[[ $joined_target == 2 && $joined_profile == 2 && $joined_compile == 2 ]] || exit 1
grep -Fq -- "--target conflicts with explicit inputs" "$joined/target.stderr"
grep -Fq -- "--profile conflicts with explicit inputs" "$joined/profile.stderr"
grep -Fq -- "--compile-only needs input operands" "$joined/compile.stderr"

# A manifest array may span lines, and an unclosed one is an error.
spanning="$BUILD/spanning"
mkdir -p "$spanning/src"
printf 'int main(void) { printf("spanning\\n"); return 0; }\n' \
  >"$spanning/src/main.x"
printf '[target.spanning]\nsources = [\n  "src/*.x",\n]\n' \
  >"$spanning/x2c.toml"
[[ $("$X2C" run -q --manifest-path "$spanning/x2c.toml") == spanning ]] || exit 1
printf '[target.spanning]\nsources = [\n  "src/*.x"\n' \
  >"$spanning/open.toml"
set +e
"$X2C" build --manifest-path "$spanning/open.toml" 2>"$spanning/open.stderr"
spanning_status=$?
set -e
[[ $spanning_status == 2 ]] || exit 1
grep -Fq 'unterminated array' "$spanning/open.stderr"

# A field without a value is an error at its line, and so is a second
# [dependencies] section, even after an empty first one.
invalid="$BUILD/invalid-manifest"
mkdir -p "$invalid"
printf 'int main(void) { return 0; }\n' >"$invalid/main.x"
printf '[target.a]\nsources =\n' >"$invalid/empty.toml"
printf '[dependencies]\n[dependencies]\n[target.a]\nsources = ["main.x"]\n' \
  >"$invalid/repeated.toml"
set +e
"$X2C" build -### --manifest-path "$invalid/empty.toml" \
  2>"$invalid/empty.stderr"
invalid_empty=$?
"$X2C" build -### --manifest-path "$invalid/repeated.toml" \
  2>"$invalid/repeated.stderr"
invalid_repeated=$?
set -e
[[ $invalid_empty == 2 ]] || exit 1
grep -Fq "empty.toml':2: expected an array of quoted strings" \
  "$invalid/empty.stderr"
[[ $invalid_repeated == 2 ]] || exit 1
grep -Fq "repeated.toml':2: duplicate dependencies section" \
  "$invalid/repeated.stderr"

# A profile reaches the dependency targets that define it.
profiles="$BUILD/profiles"
mkdir -p "$profiles/src"
printf '%s\n' '#ifndef CORE_VALUE' '#define CORE_VALUE 1' '#endif' \
  'int core_value(void) { return CORE_VALUE; }' >"$profiles/src/core.x"
printf '%s\n' '#include "x2c.x"' 'int core_value(void);' \
  'int main(void) { printf("%d\n", core_value()); return 0; }' \
  >"$profiles/src/main.x"
{
  printf '[project]\ndefault-target = "app"\n\n'
  printf '[target.core]\nkind = "static-library"\nsources = ["src/core.x"]\n\n'
  printf '[target.core.profile.release]\ndefines = ["CORE_VALUE=100"]\n\n'
  printf '[target.app]\nsources = ["src/main.x"]\ndependencies = ["core"]\n\n'
  printf '[target.app.profile.release]\noptimization = "O2"\n'
} >"$profiles/x2c.toml"
[[ $(cd "$profiles" && "$X2C" run -q) == 1 ]] || exit 1
rm -rf "$profiles/.x2c-build"
[[ $(cd "$profiles" && "$X2C" run -q --profile release) == 100 ]] || exit 1

# A dry run on a manifest whose target consumes a planned archive prints the
# actions and creates nothing.
rm -rf "$profiles/.x2c-build"
(cd "$profiles" && "$X2C" build -###) >"$profiles/dry.stdout" \
  2>"$profiles/dry.stderr"
grep -q '^x2c: archive ' "$profiles/dry.stderr"
grep -q '^x2c: link ' "$profiles/dry.stderr"
[[ ! -e "$profiles/.x2c-build" ]] || exit 1

# Builds of one project may run at the same time.
(cd "$profiles" && "$X2C" build -q)
parallel_jobs=()
for i in 1 2 3 4 5 6; do
  (cd "$profiles" && "$X2C" build --plain) \
    >"$profiles/parallel-$i.stdout" 2>"$profiles/parallel-$i.stderr" &
  parallel_jobs+=($!)
done
parallel_failed=0
for job in "${parallel_jobs[@]}"; do wait "$job" || parallel_failed=1; done
[[ $parallel_failed == 0 ]] || {
  echo "a concurrent build in one project failed" >&2
  cat "$profiles"/parallel-*.stderr >&2
  exit 1
}
[[ $("$profiles/.x2c-build/app") == 1 ]] || exit 1

# A script edited while it builds is never reused for the source it was not
# built from.
edited="$BUILD/edited"
mkdir -p "$edited"
printf 'int main(void) { printf("first\\n"); return 0; }\n' >"$edited/e.x"
X2C_CACHE_DIR="$edited/cache" "$X2C" script "$edited/e.x" >/dev/null
( sleep 0.1
  printf 'int main(void) { printf("second\\n"); return 0; }\n' \
    >"$edited/e.x" ) &
edit_job=$!
X2C_CACHE_DIR="$edited/cache" "$X2C" script --rebuild "$edited/e.x" \
  >/dev/null
wait "$edit_job"
X2C_CACHE_DIR="$edited/cache" "$X2C" script "$edited/e.x" \
  >"$edited/after.stdout"
[[ $(cat "$edited/after.stdout") == second ]] || exit 1

# Source mapping is independent of -g and belongs to translation reuse.
python3 - "$X2C" "$BUILD/source-map" <<'PY_SOURCE_MAP'
if not __debug__:
    raise SystemExit("this check cannot run with optimized Python")

from pathlib import Path
import subprocess
import sys

compiler = sys.argv[1]
root = Path(sys.argv[2]).resolve()
source_dir = root / 'source "quote\\ and space'
source_dir.mkdir(parents=True)
source = source_dir / 'mapped.x'
helper = source_dir / 'included.x'
provider = source_dir / 'where.x'
provider.write_text(
    'int imported_where(int line) => line;\n'
    'macro Expression $imported_where() => imported_where(__LINE__);\n')
source.write_text(r'''#include "x2c.x"
#include "included.x"
#include "where.x"
macro Expression $where() => __LINE__;
int main(void) {
  printf("source=%s:%d\n", __FILE__, __LINE__);
  printf("multiline=%d\n",
    __LINE__);
  printf("macro=%d\n", $where());
  printf("imported=%d\n",
    $imported_where());
  defer printf("cleanup=%d\n", __LINE__);
  return included();
}
''')
helper.write_text(r'''#include "x2c.x"
int included(void) {
  printf("included=%s:%d\n", __FILE__, __LINE__);
  return 0;
}
''')


def run(arguments):
    result = subprocess.run(arguments, capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr
    return result.stdout


command = [compiler, 'build', '--no-source-map', '--quiet', '-g', '-O0',
           '--build-dir',
           str(root / 'build'), '--output', str(root / 'app'),
           str(source), str(helper), str(provider)]
run(command)
generated = list((root / 'build').rglob('*.c'))
assert generated and all('#line ' not in p.read_text() for p in generated)
mapped = command[:2] + command[3:]
run(mapped)
expected = (f'source={source}:6\nmultiline=8\nmacro=9\nimported=11\n'
            f'included={helper}:3\ncleanup=12\n')
assert run([str(root / 'app')]) == expected
assert all('#line ' in p.read_text() for p in generated)
artifacts = generated + list((root / 'build').rglob('*.h'))
stamps = [p.stat().st_mtime_ns for p in artifacts]
run(mapped)
assert stamps == [p.stat().st_mtime_ns for p in artifacts]
run(command)
assert all('#line ' not in p.read_text() for p in generated)
output = root / 'translated'
output.mkdir()
run([compiler, 'translate', '--quiet', '--source-map', '--out-dir',
     str(output), str(source)])
assert '#line ' in (output / 'mapped.c').read_text()
PY_SOURCE_MAP

printf '%s\n' '#include "x2c.x"' \
  'static int result(void) {' \
  '  try { return 1; } finally { return 2; }' \
  '}' 'int main(void) { printf("%d\n", result()); return 0; }' \
  >"$BUILD/finally-return.x"
"$X2C" build --quiet -Xcc -Werror=return-type \
  --output "$BUILD/finally-return" "$BUILD/finally-return.x"
[[ $("$BUILD/finally-return") == 2 ]] || exit 1

SCRIPT="$BUILD/script"
mkdir -p "$SCRIPT/bin"
ln -s "$X2C" "$SCRIPT/bin/x2c"
run_script() { X2C_CACHE_DIR="$SCRIPT/cache" "$X2C" script "$@"; }
printf '%s\n' 'macro Expression $greeting() => "hello";' \
  >"$SCRIPT/greeting.x"
cat >"$SCRIPT/args.x" <<'EOF'
#!/usr/bin/env -S x2c script
#include "greeting.x"
int main(int argc, char **argv) {
  printf("%s", $greeting());
  for (int i = 1; i < argc; i++) printf(" [%s]", argv[i]);
  printf("\n");
  return argc - 1;
}
EOF
chmod +x "$SCRIPT/args.x"
set +e
script_output=$(run_script "$SCRIPT/args.x" "two words" "" -- --help @none \
  2>"$SCRIPT/first.stderr")
script_status=$?
set -e
[[ $script_status == 5 &&
   $script_output == 'hello [two words] [] [--] [--help] [@none]' ]] || exit 1
[[ ! -s "$SCRIPT/first.stderr" ]] || exit 1
[[ $(PATH="$SCRIPT/bin:$PATH" X2C_CACHE_DIR="$SCRIPT/cache" \
     "$SCRIPT/args.x") == hello ]] || exit 1
# A script is x2c source by its shebang line, whatever its name.
cp "$SCRIPT/args.x" "$SCRIPT/greet"
[[ $(PATH="$SCRIPT/bin:$PATH" X2C_CACHE_DIR="$SCRIPT/cache" \
     "$SCRIPT/greet" there) == 'hello [there]' ]] || exit 1
# Copying `greet` beside the script changed a directory the build searched,
# so the next run rebuilds. After that a warm run builds nothing at all. The
# logs go outside the script directory, because a new file there is itself a
# change the cache must notice.
run_script "$SCRIPT/args.x" >/dev/null 2>&1
run_script -v "$SCRIPT/args.x" >/dev/null 2>"$BUILD/script-warm.stderr"
if grep -Eq '^x2c: (translate|compile|preprocess|link) ' \
   "$BUILD/script-warm.stderr"; then
  echo "a warm script run rebuilt" >&2
  exit 1
fi
grep -q '^x2c: run ' "$BUILD/script-warm.stderr"
# A file added to a searched directory changes what a build would resolve.
: >"$SCRIPT/added.txt"
run_script -v "$SCRIPT/args.x" >/dev/null 2>"$BUILD/script-dir.stderr"
grep -q '^x2c: link ' "$BUILD/script-dir.stderr"
printf '%s\n' 'macro Expression $greeting() => "changed";' \
  >"$SCRIPT/greeting.x"
[[ $(run_script "$SCRIPT/args.x") == changed ]] || exit 1
run_script -v --rebuild "$SCRIPT/args.x" >/dev/null 2>"$SCRIPT/rebuild.stderr"
grep -q '^x2c: link ' "$SCRIPT/rebuild.stderr"
rm -rf "$SCRIPT/cache"
script_jobs=()
for i in 1 2 3; do
  run_script "$SCRIPT/args.x" >"$SCRIPT/parallel-$i.stdout" &
  script_jobs+=($!)
done
for job in "${script_jobs[@]}"; do wait "$job"; done
for i in 1 2 3; do
  [[ $(cat "$SCRIPT/parallel-$i.stdout") == changed ]] || exit 1
done
printf '%s\n' -v >"$SCRIPT/options.rsp"
run_script "@$SCRIPT/options.rsp" "$SCRIPT/args.x" >/dev/null \
  2>"$SCRIPT/response.stderr"
grep -q '^x2c: run ' "$SCRIPT/response.stderr"
printf '%s\n' 'int main(void) { return missing(; }' >"$SCRIPT/broken.x"
set +e
run_script "$SCRIPT/broken.x" >/dev/null 2>"$SCRIPT/broken.stderr"
broken_status=$?
run_script >/dev/null 2>"$SCRIPT/none.stderr"
none_status=$?
set -e
[[ $broken_status == 1 ]] || exit 1
grep -q 'broken.x:1:' "$SCRIPT/broken.stderr"
[[ $none_status == 2 ]] || exit 1
grep -q 'script requires a script file' "$SCRIPT/none.stderr"
[[ $(X2C_CACHE_DIR="$SCRIPT/cache" "$X2C" env cache_dir) == "$SCRIPT/cache" ]] || exit 1
cp "$SCRIPT/args.x" "$SCRIPT/doomed.x"
run_script "$SCRIPT/doomed.x" >/dev/null
compgen -G "$SCRIPT/cache/scripts/doomed-*" >/dev/null
rm "$SCRIPT/doomed.x"
run_script --rebuild "$SCRIPT/args.x" >/dev/null
if compgen -G "$SCRIPT/cache/scripts/doomed-*" >/dev/null; then
  echo "a removed script kept its cache entry" >&2
  exit 1
fi
[[ -z $(run_script --clean "$SCRIPT/args.x") ]] || exit 1
if compgen -G "$SCRIPT/cache/scripts/args-*" >/dev/null; then
  echo "--clean left the cache entry behind" >&2
  exit 1
fi
run_script --clean "$SCRIPT/args.x"

cat >"$SCRIPT/unit.x" <<'EOF'
#!/usr/bin/env -S x2c script
String first = args ? args.car().string() : %"none";
printf("%d:%s\n", args.len(), first);
if (first == "fail") {
  %(sh -c "exit 7").job().run();
}
return args.len();
EOF
set +e
unit_output=$(run_script "$SCRIPT/unit.x" first second 2>"$SCRIPT/unit.stderr")
unit_status=$?
run_script "$SCRIPT/unit.x" fail >/dev/null 2>"$SCRIPT/fail.stderr"
fail_status=$?
set -e
[[ $unit_status == 2 && $unit_output == '2:first' ]] || exit 1
[[ $fail_status == 7 ]] || exit 1
grep -Fq 'command (sh -c "exit 7") failed with status 7' "$SCRIPT/fail.stderr"

cat >"$SCRIPT/missing.x" <<'EOF'
#!/usr/bin/env -S x2c script
Path path = "/x2c-script-probe-missing";
printf("%s", path.read_text());
EOF
set +e
run_script "$SCRIPT/missing.x" >/dev/null 2>"$SCRIPT/missing.stderr"
missing_status=$?
"$X2C" translate --cpp-symbols --out-dir "$SCRIPT" "$SCRIPT/unit.x" \
  >/dev/null 2>"$SCRIPT/cpp.stderr"
cpp_status=$?
set -e
[[ $missing_status == 1 ]] || exit 1
grep -Fq \
    'not-found ((operation "Path.read_text") (path "/x2c-script-probe-missing")' \
    "$SCRIPT/missing.stderr"
[[ $cpp_status == 1 ]] || exit 1
grep -q 'script units use the default symbol collection' "$SCRIPT/cpp.stderr"
if [[ $(uname) == Darwin ]]; then
  run_script --source-map -g "$SCRIPT/unit.x" >/dev/null
  [[ -d $(echo "$SCRIPT"/cache/scripts/unit-*/run.dSYM) ]] || exit 1
fi

mkdir -p "$SCRIPT/helpers/lib"
cat >"$SCRIPT/helpers/lib/inner.x" <<'EOF'
#pragma once
int inner_value(void);
int inner_value(void) => 40;
EOF
cat >"$SCRIPT/helpers/greet.x" <<'EOF'
#pragma once
#include "lib/inner.x"
String greeting(void);
String greeting(void) => %"answer $(inner_value() + 2)";
EOF
cat >"$SCRIPT/helpers/uses.x" <<'EOF'
#!/usr/bin/env -S x2c script
#include "greet.x"
printf("%s\n", greeting());
EOF
[[ $(run_script "$SCRIPT/helpers/uses.x") == 'answer 42' ]] || exit 1
printf '%s\n' '#include "greet.x"' \
  'int main(void) { printf("%s\n", greeting()); return 0; }' \
  >"$SCRIPT/helpers/program.x"
(cd "$SCRIPT/helpers" &&
  "$X2C" build --quiet --output program program.x greet.x lib/inner.x)
[[ $("$SCRIPT/helpers/program") == 'answer 42' ]] || exit 1
sed 's/=> 40;/=> 50;/' "$SCRIPT/helpers/lib/inner.x" \
  >"$SCRIPT/helpers/lib/inner.next" &&
  mv "$SCRIPT/helpers/lib/inner.next" "$SCRIPT/helpers/lib/inner.x"
[[ $(run_script "$SCRIPT/helpers/uses.x") == 'answer 52' ]] || exit 1

# Syntax data under the checkout's etc/ directory supplies runtime helpers.
run_script "$ROOT/tools/syntax-spec" summary >"$SCRIPT/syntax-summary.stdout"
grep -q '^grammar: .* rules; entry ' "$SCRIPT/syntax-summary.stdout"
grep -q '^extensions: .* families; baseline ' "$SCRIPT/syntax-summary.stdout"

# Module members are text in their entry, while an ordinary helper beside
# them remains a separate unit. Nested member edits still invalidate a run.
mkdir -p "$SCRIPT/module/app/part"
cat >"$SCRIPT/module/app/ordinary.x" <<'EOF'
int ordinary(void);
int ordinary(void) => 2;
EOF
cat >"$SCRIPT/module/app/part/inner.x" <<'EOF'
module int nested_value = 40;
EOF
cat >"$SCRIPT/module/app/part.x" <<'EOF'
module { "part/inner.x" }
int answer(void) => nested_value + ordinary();
EOF
cat >"$SCRIPT/module/app.x" <<'EOF'
#include "x2c.x"
#include "app/ordinary.x"
module /* Member paths can follow a comment. */ { "app/part.x" }
int main(void) { printf("%d\n", answer()); return 0; }
EOF
[[ $(run_script "$SCRIPT/module/app.x") == 42 ]] || exit 1
[[ $(run_script "$SCRIPT/module/app.x") == 42 ]] || exit 1
sed 's/= 40;/= 41;/' "$SCRIPT/module/app/part/inner.x" \
  >"$SCRIPT/module/app/part/inner.next" &&
  mv "$SCRIPT/module/app/part/inner.next" "$SCRIPT/module/app/part/inner.x"
[[ $(run_script "$SCRIPT/module/app.x") == 43 ]] || exit 1

mkdir -p "$SCRIPT/search/first" "$SCRIPT/search/second"
printf '%s\n' '#define WHICH "second"' >"$SCRIPT/search/second/config.h"
cat >"$SCRIPT/search/pick.x" <<'EOF'
#!/usr/bin/env -S x2c script
#include "config.h"
#if __has_include("optional.h")
printf("%s optional\n", WHICH);
#else
printf("%s plain\n", WHICH);
#endif
EOF
pick() {
  run_script -I "$SCRIPT/search/first" -I "$SCRIPT/search/second" \
    "$SCRIPT/search/pick.x"
}
[[ $(pick) == 'second plain' ]] || exit 1
printf '%s\n' '#define WHICH "first"' >"$SCRIPT/search/first/config.h"
[[ $(pick) == 'first plain' ]] || exit 1
: >"$SCRIPT/search/second/optional.h"
[[ $(pick) == 'first optional' ]] || exit 1

# Flat package translation and every requested consumer use current inputs.
python3 - "$ROOT" "$BUILD/package-inputs" "$X2C" <<'PY_PACKAGE_INPUTS'
import os
from pathlib import Path
import shlex
import subprocess
import sys
import time

root, work, compiler = map(Path, sys.argv[1:])
package = work / 'demo'
(package / 'src').mkdir(parents=True, exist_ok=True)
(package / 'examples').mkdir(exist_ok=True)
(package / 'Makefile').write_text(
    'PACKAGE := demo\ninclude $(ROOT)/packages/package.mk\n'
    'PACKAGE_C_FLAGS := --c-include-dir src\n')
(package / 'src/native.h').write_text('int dependency(void);\n')
(package / 'src/demo.x').write_text(
    '#include "native.h"\nint choice(void) => CHOICE;\n'
    'int linked(void) => dependency();\n')
(package / 'examples/sample.x').write_text(
    'import "demo";\nint main(void) {\n'
    '  printf("%d %d\\n", demo.choice(), demo.linked()); return 0;\n}\n')
for number in (11, 22):
    source = work / f'native-{number}.c'
    source.write_text(f'int dependency(void) {{ return {number}; }}\n')
    subprocess.run(['cc', '-c', str(source), '-o', str(source.with_suffix('.o'))],
                   check=True)
    subprocess.run(['ar', 'rcs', str(source.with_suffix('.a')),
                    str(source.with_suffix('.o'))], check=True)
wrapper = work / 'compiler'
calls = work / 'calls'
wrapper.write_text('#!/bin/sh\nif [ "$1" = translate ]; then\n'
                   f'  echo translate >> {shlex.quote(str(calls))}\nfi\n'
                   f'exec {shlex.quote(str(compiler))} "$@"\n')
wrapper.chmod(0o755)

def make(label, choice=7, library=11, tool=wrapper, target='builds/sample',
         extra=(), good=True):
    command = ['make', '-s', '-C', str(package), target, f'ROOT={root}',
               f'X2C={tool}',
               f'PACKAGE_X_FLAGS=--x-include-dir src --package-dir .. --cpp -DCHOICE={choice}',
               f'PACKAGE_LINK={work}/native-{library}.a ' +
               ('-lm' if library == 11 else '-pthread'), *extra]
    result = subprocess.run(command, text=True, capture_output=True)
    (work / f'{label}.log').write_text(result.stdout + result.stderr)
    assert (result.returncode == 0) == good, (label, result.returncode,
                                            result.stdout, result.stderr)

def output():
    return subprocess.check_output([str(package / 'builds/sample')],
                                   text=True).strip()

make('first')
assert output() == '7 11', output()
make('changed-flags', choice=9)
assert output() == '9 11', ('changed flags', output())
archive = package / 'builds/libdemo.a'
stamp = archive.stat().st_mtime_ns
make('changed-link', choice=9, library=22)
assert output() == '9 22', ('changed link', output())
assert archive.stat().st_mtime_ns == stamp, 'link-only change rebuilt archive'
response = package / 'builds/demo.native.rsp'
assert response.read_text().splitlines() == [str(work / 'native-22.a'), '-pthread']
tracked = [package / 'builds/demo.c', package / 'builds/demo.h', response,
           *sorted((package / 'builds/cc').glob('obj/*.o'))]
stamps = [p.stat().st_mtime_ns for p in tracked]
translations = calls.read_text()
make('unchanged', choice=9, library=22)
assert [p.stat().st_mtime_ns for p in tracked] == stamps
assert calls.read_text() == translations
older = work / 'older-compiler'
older.write_text(wrapper.read_text())
older.chmod(0o755)
os.utime(older, (1, 1))
make('older-compiler', choice=9, library=22, tool=older)
assert len(calls.read_text()) > len(translations), 'compiler selection reused translation'
translations = calls.read_text()
# Make 3.81 compares whole seconds; replace the wrapper in a later second.
time.sleep(1.01 - time.time() % 1)
older.write_text(older.read_text() + '# replaced wrapper\n')
make('replaced-compiler', choice=9, library=22, tool=older)
assert len(calls.read_text()) > len(translations), 'compiler replacement reused translation'
make('clean-missing-compiler', tool=work / 'absent', target='clean')
make('missing-compiler', tool=work / 'absent', good=False)
print('package translation, link response, consumer freshness, and reuse passed')
PY_PACKAGE_INPUTS

echo "CLI, dependency, build, run, script, manifest, and state probes passed"
