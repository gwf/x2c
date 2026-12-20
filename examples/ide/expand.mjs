// The containing page owns the size. Keep the control over the reserved
// corner of the app footer, including for cross-origin embeds.
export function sizeButton(container, toggle) {
  const button = container.ownerDocument.createElement("button");
  button.type = "button";
  const size = navigator.maxTouchPoints > 0 ? 44 : 36;
  button.style.cssText = `position:absolute;right:6px;bottom:4px;width:${size}px;height:${size}px;
    display:grid;place-items:center;padding:0;border:0;background:transparent;
    color:#eee;cursor:pointer;border-radius:10px;outline-offset:1px;transition:background 100ms`;
  function paint() {
    button.style.background = button.matches(":active") ? "#353535"
      : button.matches(":hover") ? "#272727" : "transparent";
    button.style.outline = button.matches(":focus-visible") ? "2px solid #79b9ff" : "none";
  }
  for (const event of ["pointerenter", "pointerleave", "pointerdown", "pointerup", "focus", "blur"])
    button.addEventListener(event, paint);
  button.onclick = toggle;
  container.append(button);
  let current;
  function key(command) {
    if (command === "focus") {
      button.focus({preventScroll:true});
      button.style.outline = "2px solid #79b9ff";
    }
    if (command === "restore" && current) toggle();
  }
  // Keep SDL's window key handlers away from the native button.
  for (const type of ["keydown", "keypress", "keyup"])
    button.addEventListener(type, event => event.stopPropagation());
  button.onkeydown = event => {
    if (event.key === "Escape" && current) {
      event.preventDefault();
      toggle();
    }
  };
  function show(expanded) {
    if (current === expanded) return;
    current = expanded;
    button.title = expanded ? "Restore size" : "Expand app";
    button.setAttribute("aria-label", button.title);
    button.setAttribute("aria-expanded", String(expanded));
    const corners = expanded ? "M10 4v6H4m10-6v6h6M4 14h6v6m10-6h-6v6"
                             : "M4 10V4h6m4 0h6v6M4 14v6h6m4 0h6v-6";
    button.innerHTML = `<svg width="${size / 2}" height="${size / 2}" viewBox="0 0 24 24"
      stroke="currentColor" stroke-width="1.8" fill="none" stroke-linecap="round"
      stroke-linejoin="round" aria-hidden="true"><path d="${corners}"/></svg>`;
  }
  return {show, key};
}

// The slot keeps its place in the article. The browser promotes the live
// wrapper to the top layer without reparenting or reloading its iframe.
export function embedApp(slot, url, title = "Application") {
  const panel = document.createElement("div");
  panel.style.cssText = "position:relative;width:100%;height:100%;border:0;padding:0;margin:0";
  const frame = document.createElement("iframe");
  frame.title = title;
  const player = new URL(url, document.baseURI);
  player.searchParams.set("embed", "1");
  frame.src = player.href;
  frame.style.cssText = "display:block;border:0;width:100%;height:100%";
  frame.onload = () => {
    const {port1, port2} = new MessageChannel();
    port1.onmessage = event => size.key(event.data);
    frame.contentWindow.postMessage("embed-keys", player.origin, [port2]);
  };
  panel.append(frame);
  const inline = panel.style.cssText;
  let restoreFocus = false;
  const size = sizeButton(panel, () => {
    if (panel.matches(":popover-open")) {
      restoreFocus = true;
      panel.hidePopover();
    } else {
      panel.popover = "auto";
      panel.style.cssText = inline + ";position:fixed;inset:0";
      panel.showPopover();
    }
  });
  size.show(false);
  panel.ontoggle = () => {
    const expanded = panel.matches(":popover-open");
    if (!expanded) {
      panel.removeAttribute("popover");
      panel.style.cssText = inline;
    }
    size.show(expanded);
    if (!expanded && restoreFocus) {
      restoreFocus = false;
      size.key("focus");
    }
  };
  slot.append(panel);
}

// Keep existing Hodgepodge embeds working.
export function embedHodgepodge(slot, url) {
  embedApp(slot, url, "Hodgepodge machine");
}
