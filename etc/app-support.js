// Display an app-supplied failure and let the user copy a local report.
export function showAppFailure(notice, identity, message, cause) {
  const detail = cause?.stack || String(cause ?? message);
  const report = [identity.name + ' ' + identity.version, 'Build ' + identity.build,
    identity.id, message, detail === message ? '' : detail].filter(Boolean).join('\n');
  const copy = document.createElement('button');
  copy.type = 'button';
  copy.textContent = 'Copy report';
  copy.onclick = async () => {
    try {
      await navigator.clipboard.writeText(report);
      copy.textContent = 'Report copied';
    } catch {
      const field = document.createElement('textarea');
      field.readOnly = true;
      field.setAttribute('aria-label', 'Failure report');
      field.value = report;
      copy.replaceWith(field);
      field.focus();
      field.select();
    }
  };
  notice.replaceChildren(document.createTextNode(message + ' '), copy);
  notice.hidden = false;
}
