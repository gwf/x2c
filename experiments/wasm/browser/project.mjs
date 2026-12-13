import {prepare, instantiate, sysroot} from './engine.mjs';

// Restore only the manifest. x2c chooses the directory and checks the
// dependencies in _current. A rebuild writes a new sources file in _link.
export async function project(fs, headers, previous) {
  const sdk = await sysroot(headers?.extend);
  const stamp = headers ? sdk.stamp + ':' + headers.stamp : sdk.stamp;
  if (!sdk.stamp || (headers && !headers.stamp) || previous?.stamp !== stamp)
    previous = null;
  if (previous) {
    fs.mkdirTree(previous.dir);
    fs.writeFile(previous.dir + '/manifest', previous.manifest);
  }
  const build = await prepare(sdk);
  let guest, exchange, helper;
  const stats = {queries:0, bytes:0};
  const queryFailure = {};
  function compile(dir, names) {
    // A deferred parse failure can leave partial C. Link exactly the groups
    // the compiler selected for its dispatch table, retaining all headers.
    const sources = fs.readFile(dir + '/sources', {encoding:'utf8'}).split('\n');
    const files = {};
    for (const name of [...sources, ...names.filter(n => n.endsWith('.h'))])
      files[name] = fs.readFile(dir + '/' + name);
    const {module, bytes} = build(files, sources, 'project');
    return {dir, stamp, manifest:fs.readFile(dir + '/manifest'), module, bytes};
  }
  function link(path) {
    const dir = path.slice(0, path.lastIndexOf('/'));
    const names = fs.readdir(dir);
    stats.reused = previous?.dir === dir && !names.includes('sources');
    helper = stats.reused ? previous : compile(dir, names);
    stats.bytes = helper.bytes;
    // Each translation owns fresh globals, memory and compiler queries.
    return instantiate(helper.module, {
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
    get helper() { return helper; },
    get memory() { return guest.memory; },
    invoke(path, pull, push) {
      const outer = exchange;
      exchange = {pull, push};
      try {
        guest ??= link(path);
        guest.run();
        return 1;
      } catch (e) {
        if (e === queryFailure) return 0;
        throw e;
      } finally {
        exchange = outer;
      }
    }
  };
}
