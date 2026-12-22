// Run against a disposable Particle Studio draft via a WebMCP client.
// The caller supplies execute(toolName, arguments) and a fresh draft.
import assert from "node:assert/strict";
import {setTimeout as delay} from "node:timers/promises";

export async function checkParameterFields(execute) {
  const draft = await execute("read_source", {});
  assert.equal(draft.file, "packages/x2cui/examples/particle-studio.x");
  // Swapping two labels catches clients that accidentally use visible text.
  const cases = [
    ["settings", "speed", "Speed", "Force", 1.7],
    ["settings", "gravity", "Force", "Speed", 0.8],
    ["settings", "spin", "Twist", "Rotation", -1.25],
    ["settings", "stars", "Particles", "Count", 870],
    ["light", "radius", "Size", "Radius", 3],
    ["light", "trail", "Trail", "Tail", 0.2],
    ["light", "glow", "Glow", "Halo", false],
    ["light", "tint", "Color", "Ink", "#a07bffff"]
  ];
  const labels = new Map(cases.map(([, , old, next]) => [old, next]));
  const replacement = draft.source.replace(/label: "(\w+)"/g, (match, label) =>
    labels.has(label) ? 'label: "' + labels.get(label) + '"' : match);

  async function check({file, revision}, renamed) {
    const target = {file, revision};
    const build = await execute("build_and_run", target);
    assert.ok(build.attempt, JSON.stringify(build));
    let rows;
    for (let i = 0; i < 100; i++) {
      await delay(200);
      const state = await execute("workspace_status", {});
      if (state.building) continue;
      assert.ok(state.running && !state.previous && state.matchesLastAttempt &&
        state.outputAttempt === build.attempt, JSON.stringify(await execute("diagnostics", {})));
      rows = (await execute("inspect_parameters", target)).parameters;
      if (rows?.length) break;
    }
    assert.equal(rows?.length, cases.length);
    for (const [inspector, field, old, next, value] of cases) {
      const row = rows.find(r => r.inspector === inspector && r.field === field);
      assert.equal(row?.keySource, "struct", field);
      assert.equal(row.label, renamed ? next : old);
      const result = await execute("set_parameter", {...target, inspector, field, value});
      assert.equal(result.parameter?.field, field, JSON.stringify(result));
    }
    for (const field of ["Particles", "Count"]) {
      const result = await execute("set_parameter", {...target, inspector:"settings", field, value:100});
      assert.ok(result.error);
    }
    const actual = (await execute("inspect_parameters", target)).parameters;
    for (const [inspector, field, , , value] of cases) {
      const row = actual.find(r => r.inspector === inspector && r.field === field);
      assert.equal(row.value, row.type === "float" ? Math.fround(value) : value);
    }
    assert.ok((await execute("inspect_app",target)).items.some(i => i.label.includes("870 particles")));
  }
  await check(draft, false);
  const edited = await execute("apply_edit", {file:draft.file, revision:draft.revision,
    find:draft.source, replacement});
  await check(edited, true);
}
