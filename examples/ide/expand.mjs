// The containing page owns the size. Keep the control over the reserved
// corner of the Hodgepodge footer, including for cross-origin embeds.
export function sizeButton(container, toggle) {
  const button = container.ownerDocument.createElement("button");
  button.type = "button";
  button.style.cssText = `position:absolute;right:0;bottom:0;width:44px;height:44px;
    display:grid;place-items:center;padding:0;border:0;background:#191919;
    color:#eee;cursor:pointer;border-radius:6px;outline-offset:-4px`;
  button.onmouseenter = () => button.style.background = "#353535";
  button.onmouseleave = () => button.style.background = "#191919";
  button.onclick = toggle;
  container.append(button);
  let current;
  return expanded => {
    if (current === expanded) return;
    current = expanded;
    button.title = expanded ? "Restore size" : "Expand app";
    button.setAttribute("aria-label", button.title);
    button.setAttribute("aria-expanded", String(expanded));
    const corners = expanded ? "M10 4v6H4m10-6v6h6M4 14h6v6m10-6h-6v6"
                             : "M4 10V4h6m4 0h6v6M4 14v6h6m4 0h6v-6";
    button.innerHTML = `<svg width="19" height="19" viewBox="0 0 24 24"
      stroke="currentColor" stroke-width="1.8" fill="none" stroke-linecap="round"
      stroke-linejoin="round" aria-hidden="true"><path d="${corners}"/></svg>`;
  };
}

// The slot keeps its place in the article. The browser promotes the live
// wrapper to the top layer without reparenting or reloading its iframe.
export function embedHodgepodge(slot, url) {
  const panel = document.createElement("div");
  panel.style.cssText = "position:relative;width:100%;height:100%;border:0;padding:0;margin:0";
  const frame = document.createElement("iframe");
  frame.title = "Hodgepodge machine";
  frame.src = url;
  frame.style.cssText = "display:block;border:0;width:100%;height:100%";
  panel.append(frame);
  slot.append(panel);
  const inline = panel.style.cssText;
  const show = sizeButton(panel, () => {
    if (panel.matches(":popover-open")) {
      panel.hidePopover();
    } else {
      panel.popover = "auto";
      panel.style.cssText = inline + ";position:fixed;inset:0";
      panel.showPopover();
    }
  });
  show(false);
  panel.ontoggle = () => {
    const expanded = panel.matches(":popover-open");
    if (!expanded) {
      panel.removeAttribute("popover");
      panel.style.cssText = inline;
    }
    show(expanded);
  };
}
