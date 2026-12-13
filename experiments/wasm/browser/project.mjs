import {prepare, instantiate} from './engine.mjs';

// One fresh compiler worker per translation. Only the protocol loop is
// precompiled. Every project source and table comes from this translation.
export async function project(extend) {
  const build = await prepare(extend);
  let guest, exchange;
  const stats = {queries:0, bytes:0};
  const queryFailure = {};
  function link(path, fs) {
    const dir = path.slice(0, path.lastIndexOf('/'));
    // A deferred parse failure can leave partial C. Link exactly the groups
    // the compiler selected for its dispatch table, retaining all headers.
    const sources = fs.readFile(dir + '/sources', {encoding:'utf8'}).split('\n');
    const files = {};
    for (const name of [...sources, ...fs.readdir(dir).filter(n => n.endsWith('.h'))])
      files[name] = fs.readFile(dir + '/' + name);
    const result = build(files, sources, 'project');
    stats.bytes = result.bytes;
    return instantiate(result.module, {
      push:(offset, n) => exchange.push(offset, n),
      pull(offset, n) {
        const size = exchange.pull(offset, n);
        if (!size) throw queryFailure;
        return size;
      }
    });
  }
  return {
    stats,
    get memory() { return guest.memory; },
    invoke(path, fs, pull, push) {
      const previous = exchange;
      exchange = {pull, push};
      try {
        guest ??= link(path, fs);
        guest.run();
        return 1;
      } catch (e) {
        if (e === queryFailure) return 0;
        throw e;
      } finally {
        exchange = previous;
      }
    }
  };
}
