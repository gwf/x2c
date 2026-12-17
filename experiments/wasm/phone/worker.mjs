import {sample} from './memory.mjs';

// Each worker serves one request. Keep the editor workers unchanged.
self.onmessage = async event => {
  const send = self.postMessage.bind(self);
  self.postMessage = data => send({...data, memory:sample()});
  try {
    if (event.data.c !== undefined) await import('./try/execute.mjs');
    else await import('./try/translate.mjs');
    await self.onmessage(event);
  } catch (error) {
    self.postMessage({error:String(error)});
  }
};
