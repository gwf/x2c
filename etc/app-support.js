// Crash reports contain build metadata and Wasm frame offsets. Error messages,
// page URLs, and JavaScript stack frames can contain private document data.
function failureReason(cause) {
  if (typeof cause === 'number' && Number.isInteger(cause)) return 'Exit code ' + cause;
  const error = String(cause);
  for (const trap of ['unreachable', 'memory access out of bounds', 'divide by zero',
                      'integer overflow', 'table index is out of bounds', 'indirect call signature mismatch']) {
    if (error.includes('RuntimeError: ' + trap)) return 'WebAssembly trap: ' + trap;
  }
  if (error.includes('CompileError:')) return 'WebAssembly compilation failed';
  if (error.includes('LinkError:')) return 'WebAssembly linking failed';
  if (error.includes('RuntimeError:')) return 'WebAssembly runtime failure';
  return 'Application failure';
}

export function formatAppFailure(identity, cause) {
  const lines = [identity.name + ' ' + identity.version, 'Build ' + identity.build, identity.id];
  if (identity.commit) lines.push('Revision ' + identity.commit);
  lines.push('Platform: WebAssembly (browser)', failureReason(cause));
  const stack = typeof cause?.stack === 'string' ? cause.stack.split('\n').slice(1) : [];
  for (const frame of stack.slice(0, 50)) {
    const location = /wasm-function\[\d+\]:0x[0-9a-f]+/i.exec(frame);
    if (location) lines.push(location[0]);
  }
  return lines.join('\n');
}

export function showAppFailure(notice, identity, message, cause) {
  showAppReport(notice, identity, message, formatAppFailure(identity, cause));
}

// A worker can send its formatted report without transmitting the original stack.
export function showAppReport(notice, identity, message, report) {
  const details = document.createElement('details');
  const summary = document.createElement('summary');
  summary.textContent = 'View report';
  const preview = document.createElement('textarea');
  preview.readOnly = true;
  preview.setAttribute('aria-label', 'Failure report');
  preview.rows = Math.min(report.split('\n').length, 10);
  preview.value = report;
  const copy = document.createElement('button');
  copy.type = 'button';
  copy.textContent = 'Copy Report';
  copy.onclick = async () => {
    try {
      await navigator.clipboard.writeText(report);
      copy.textContent = 'Report copied';
    } catch {
      preview.focus();
      preview.select();
      copy.textContent = 'Report selected for copying';
    }
  };
  details.append(summary, preview, document.createElement('br'), copy);
  if (identity.support && identity.support.startsWith('https://')) {
    const link = document.createElement('a');
    link.href = identity.support;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.textContent = 'Open Support Page';
    details.append(' ', link);
  }
  notice.replaceChildren(document.createTextNode(message), details);
  notice.hidden = false;
}

// Traps from event callbacks can escape after the module has finished starting.
export function watchWasmFailures(notice, identity) {
  function observe(cause) {
    if (typeof WebAssembly === 'object' && cause instanceof WebAssembly.RuntimeError)
      showAppFailure(notice, identity, identity.name + ' stopped.', cause);
  }
  window.addEventListener('error', event => observe(event.error));
  window.addEventListener('unhandledrejection', event => observe(event.reason));
}
