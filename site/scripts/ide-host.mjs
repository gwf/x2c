import labels from "../../examples/ide/app/labels.json" with {type:"json"};
import qrcode from "qrcode-generator";

// Named programs have no catalog base. Keep their source in the fragment,
// using the same compressed budget as a single catalog replacement.
async function transfer(original, source) {
  if (source === original) return "";
  const local = original === undefined;
  let payload = source;
  if (!local) {
    let start = 0, end = original.length, tail = source.length;
    while (start < end && original[start] === source[start]) start++;
    while (end > start && tail > start && original[end-1] === source[tail-1]) { end--; tail--; }
    payload = JSON.stringify([start, end, source.slice(start, tail)]);
  }
  const stream = new Blob([payload]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(stream).arrayBuffer());
  if (bytes.length > 900) return null;
  return (local ? "src." : "") + bytes.toBase64({alphabet:"base64url", omitPadding:true});
}

function mobile() {
  return navigator.standalone || matchMedia("(display-mode: standalone), (pointer: coarse)").matches;
}

async function installLink({input, source, binary}) {
  const name = input.split("/").pop().slice(0, -2);
  const programs = JSON.parse(document.querySelector("#canvas").dataset.programs);
  const index = programs.indexOf(input);
  const url = new URL("../app/", location.href);
  const [hash, fragment] = await Promise.all([
    crypto.subtle.digest("SHA-256", binary),
    transfer(index < 0 ? undefined : programs[index + 1], source)
  ]);
  if (fragment === null) return null;
  url.searchParams.set("app", name);
  url.searchParams.set("build", new Uint8Array(hash).toBase64({alphabet:"base64url", omitPadding:true}));
  url.hash = fragment;
  return url;
}

// Open the final URL during the tap. Waiting for compression here can lose
// user activation, and opening a blank window first stays inside the IDE.
const links = new WeakMap();
document.addEventListener("ide-running", ({detail:program}) => {
  if (!program.inspect && mobile()) installLink(program).then(url => links.set(program, url), () => {});
});

export async function showHost(program, draftDiffers, buildFailed) {
  const ready = links.get(program);
  if (ready && mobile() && navigator.onLine && !draftDiffers && !buildFailed) {
    const player = window.open(ready.href, "_blank");
    if (player) {
      player.opener = null;
      return;
    }
  }
  const dialog = document.querySelector("#host-app");
  const message = dialog.querySelector("#transfer");
  const link = dialog.querySelector("#open-app");
  const copy = dialog.querySelector("#copy-app");
  const steps = dialog.querySelector("#steps");
  const qr = dialog.querySelector("#qr");
  const name = program.input.split("/").pop().slice(0, -2);
  const local = program.input.startsWith("local/");
  dialog.querySelector("#running").textContent = local ? name : labels[name] ?? name;
  dialog.querySelector("#draft").textContent = buildFailed
    ? "The latest build failed. Install will use the running version."
    : draftDiffers ? "The running version excludes your latest edits." : "";
  qr.replaceChildren();
  link.removeAttribute("href");
  link.hidden = copy.hidden = steps.hidden = true;
  message.textContent = "Preparing the running app...";
  dialog.showModal();
  if (program.inspect) {
    message.textContent = "Run this app from the IDE toolbar before installing. Agent builds include inspection tools.";
    return;
  }
  // A later Install can replace this offer while compression is in progress.
  let closed = false;
  dialog.onclose = () => { closed = true; };
  try {
    const url = ready === undefined ? await installLink(program) : ready;
    if (closed) return;
    if (!url) {
      message.textContent = "This app is too large for an install link. You can still run it in the IDE.";
      return;
    }
    message.textContent = url.hash
      ? "Anyone with this link can read " + (local ? "your source code." : "your source edits.")
      : "";
    link.href = url.href;
    steps.hidden = false;
    if (mobile()) {
      link.hidden = !navigator.onLine;
      copy.hidden = false;
      copy.textContent = "Copy link";
      steps.textContent = navigator.onLine
        ? "If Open app does not open Safari, copy the link and paste it into Safari."
        : "Copy the link and open it in Safari when you are online.";
      copy.onclick = async () => {
        try {
          await navigator.clipboard.writeText(url.href);
          if (closed) return;
          copy.textContent = "Link copied";
          steps.textContent = "Open Safari and paste the link in the address bar.";
        } catch {
          if (closed) return;
          copy.hidden = true;
          link.hidden = false;
          steps.textContent = "Touch and hold Open app, choose Copy Link, then paste it into Safari.";
        }
      };
    } else {
      link.hidden = false;
      steps.textContent = "In Safari, choose Share, then Add to Home Screen. Open the new icon online once.";
      if (location.protocol === "https:" && !matchMedia("(pointer:coarse)").matches) {
        const code = qrcode(0, "M");
        code.addData(url.href);
        code.make();
        qr.innerHTML = code.createSvgTag({cellSize:6, scalable:true});
      }
    }
  } catch (error) {
    if (!closed) message.textContent = "Could not prepare the link. " + error.message;
  }
}
