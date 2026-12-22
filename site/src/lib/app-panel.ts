export function setupAppPanel(panel: HTMLElement) {
  const run = panel.querySelector<HTMLButtonElement>("[data-run]")!;
  const stop = panel.querySelector<HTMLButtonElement>("[data-stop]")!;
  const screen = panel.querySelector<HTMLElement>(".app-screen")!;
  const poster = screen.querySelector("img")!;
  const link = panel.querySelector<HTMLAnchorElement>(".reading-run a")!;
  run.addEventListener("click", () => {
    const frame = document.createElement("iframe");
    frame.title = poster.alt;
    frame.src = link.href;
    run.hidden = poster.hidden = true;
    stop.hidden = false;
    screen.append(frame);
  });
  stop.addEventListener("click", () => {
    screen.querySelector("iframe")?.remove();
    run.hidden = poster.hidden = false;
    stop.hidden = true;
    run.focus({ preventScroll: true });
  });
}
