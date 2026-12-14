// The page and the workers load one copy of the compiled renderer.
// Only a worker should start a job loop and install a message handler.
export {default} from 'viewer/render.js';
if (typeof document === 'undefined') await import('viewer/shared-worker.js');
