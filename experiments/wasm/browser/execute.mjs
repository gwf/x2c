import {instantiate, prepare} from './engine.mjs';

let build;
self.onmessage = async ({data:{name, c, h, module}}) => {
  let stage = module ? 'Execution' : 'Loading Clang';
  try {
    if (module) return postMessage(instantiate(module));
    build ??= await prepare();
    const files = {[name + '.c']:c, [name + '.h']:h};
    postMessage(build(files, [name + '.c'], false, name => {
      stage = name;
      postMessage({stage});
    }));
  } catch (e) {
    postMessage({error:stage + ' failed\n' + (e.message || String(e))});
  }
};
