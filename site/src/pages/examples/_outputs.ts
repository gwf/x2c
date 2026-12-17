export default import.meta.glob<string>([
  "../../../../examples/expected/*.stdout",
  "../../../../packages/*/examples/expected/*.stdout",
], {
  query: "?raw", import: "default", eager: true,
});
