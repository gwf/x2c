import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { groups } from "../src/lib/nature.ts";

test("each Nature program appears in exactly one group", () => {
  const manifest = readFileSync(new URL("../../examples/manifest.txt", import.meta.url), "utf8");
  const names = [...manifest.matchAll(/^cbn\/([^|]+)\|/gm)].map(match => match[1]);
  assert.equal(names.length, 39);
  assert.deepEqual(Object.values(groups).flat().sort(), names.sort());
});
