import {prepare, instantiate} from './engine.mjs';

// Restore only the manifest. x2c chooses the directory and checks the
// dependencies in _current. A rebuild writes a new sources file in _link.
export async function project(fs, headers, previous, saveHelper, needTools) {
  // toolchain.py writes toolchainStamp into this module when staging the SDK.
  const stamp = headers ? toolchainStamp + ':' + headers.stamp : toolchainStamp;
  const current = !headers || headers.stamp;
  if (!current || previous?.stamp !== stamp) previous = null;
  const packaged = needTools && !previous && current && headers?.packaged;
  if (packaged) previous = needTools.primed ?? await packaged(stamp);
  if (needTools?.warm && !previous) throw needTools;
  if (previous) {
    fs.mkdirTree(previous.dir);
    fs.writeFile(previous.dir + '/manifest', previous.manifest);
  }
  // When a UI helper is absent, prepare for a build on the first pass.
  // Ordinary source often needs no project helper at all.
  const defer = needTools && (previous || !headers);
  const build = defer ? null : await prepare(headers?.extend);
  let guest, exchange, helper;
  const stats = {queries:0, bytes:0};
  const queryFailure = {};
  function compile(dir, names) {
    if (!build) throw needTools;
    // A deferred parse failure can leave partial C. Link exactly the groups
    // the compiler selected for its dispatch table, retaining all headers.
    const sources = fs.readFile(dir + '/sources', {encoding:'utf8'}).split('\n');
    const files = {};
    for (const name of [...sources, ...names.filter(n => n.endsWith('.h'))])
      files[name] = fs.readFile(dir + '/' + name);
    const binary = build(files, sources, 'project');
    const manifest = fs.readFile(dir + '/manifest');
    saveHelper?.({dir, stamp, manifest, binary});
    return {dir, stamp, manifest, module:new WebAssembly.Module(binary), bytes:binary.length};
  }
  function link(path) {
    const dir = path.slice(0, path.lastIndexOf('/'));
    const names = fs.readdir(dir);
    stats.reused = previous?.dir === dir && !names.includes('sources');
    stats.packaged = stats.reused && !!packaged;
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
