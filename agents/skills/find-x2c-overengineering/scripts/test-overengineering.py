"""Optional scanner probe after make commands. Use an isolated tree and state."""

import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parents[3]


def scan(tree):
    result = subprocess.check_output([
        "builds/0/x2c", "script", SCRIPTS.relative_to(ROOT) / "overengineering",
        "scan", "--state-root", tree / "state",
    ], cwd=tree, text=True)
    run = Path(result.splitlines()[0])
    inventory = json.loads((run / "inventory.json").read_text())
    selected = json.loads((run / "selection.json").read_text())["selected"]
    assert not inventory["unlocated"]
    for row in inventory["regions"]:
        raw = (tree / row["path"]).read_bytes()
        start, end = row["span"]
        assert 0 <= start < end <= len(raw)
        assert row["start"] == raw[:start].count(b"\n") + 1
        assert row["end"] == raw[:end - 1].count(b"\n") + 1
        assert row["source_digest"] == hashlib.sha256(raw[start:end]).hexdigest()
    return run, inventory, {r["candidate_id"] for r in selected}


def probe(tree):
    for name in ("builds", "tools"):
        (tree / name).symlink_to(ROOT / name)
    scripts = tree / SCRIPTS.relative_to(ROOT)
    scripts.mkdir(parents=True)
    for name in ("overengineering", "regions.x"):
        shutil.copy(SCRIPTS / name, scripts)
    (tree / "lib").mkdir()
    for name in ("review.x", "duplicate-a.x", "duplicate-b.x"):
        shutil.copy(ROOT / "commands/lint/tests/src" / name, tree / "lib")
    unit = tree / "src/t"
    (unit / "sub").mkdir(parents=True)
    (unit / "t.x").write_text(
        'module { "part.x" }\nstatic int same(void) { return 1; }\n'
        'macro Unit $define(Name $name) { int $name(void) { return 0; } }\n'
        '$define(generated);\n')
    (unit / "part.x").write_text(
        'module { "sub/inner.x" }\nstatic int same(void) { return 2; }\n'
        'static typedef enum Color { A, B, C, D, E } Color;\n')
    member = unit / "sub/inner.x"
    member.write_text('static typedef struct Record { int a,b,c,d,e; } Record;\n')
    for name in ("src/linked-meta.x", "lib/x2c.x"):
        (tree / name).write_text("excluded\n")
    subprocess.run(["git", "init", "-q"], cwd=tree, check=True)
    subprocess.run(["git", "add", "lib", "src"], cwd=tree, check=True)
    subprocess.run(["git", "-c", "user.name=test", "-c", "user.email=test@example.org",
                    "commit", "-qm", "scanner fixture"], cwd=tree, check=True)
    run, inventory, selected = scan(tree)
    rows = {r["candidate_id"]: r for r in inventory["regions"]}
    assert len(inventory["paths"]) == 6 and len(selected) <= 5
    assert "src/t/t.x:same" in rows and "src/t/part.x:same" in rows
    assert "src/t/t.x:generated" not in rows
    for name, points in {"copy_pair": 3, "count_everything": 0, "route_one": 3,
                         "duplicate_a": 1, "duplicate_b": 1}.items():
        row = next(r for r in rows.values() if r["symbol"] == name)
        assert f"structure-rule overlap +{points}" in row["signals"]
    changed, same = "src/t/sub/inner.x:Record", "src/t/part.x:Color"
    assert {changed, same, "src/t/t.x:same"} <= selected
    (run / "attempts.jsonl").write_text("".join(
        json.dumps(dict(candidate_id=k, source_digest=rows[k]["source_digest"],
                        outcome="empty", reason="fixture")) + "\n"
        for k in (changed, same)))
    member.write_text(member.read_text().replace("d,e", "d,e,f"))
    _, current, next_selection = scan(tree)
    assert current["source_digest"] != inventory["source_digest"]
    updated = next(r for r in current["regions"] if r["candidate_id"] == changed)
    assert updated["history"]["commit_count"] == 0
    assert changed in next_selection and same not in next_selection
    assert "src/t/t.x:same" in next_selection


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        probe(Path(directory))
    print("scanner probe passed")
