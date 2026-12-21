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

export async function showHost({input, source, binary}, draftDiffers, buildFailed) {
  const dialog = document.querySelector("#host-app");
  const message = dialog.querySelector("#transfer");
  const link = dialog.querySelector("#open-app");
  const copy = dialog.querySelector("#copy-app");
  const steps = dialog.querySelector("#steps");
  const qr = dialog.querySelector("#qr");
  const standalone = navigator.standalone || matchMedia("(display-mode: standalone)").matches;
  const name = input.split("/").pop().slice(0, -2);
  const programs = JSON.parse(document.querySelector("#canvas").dataset.programs);
  const index = programs.indexOf(input);
  dialog.querySelector("#running").textContent = index < 0 ? name : labels[name] ?? name;
  dialog.querySelector("#draft").textContent = buildFailed
    ? "The latest build failed. Install will use the running version."
    : draftDiffers ? "The running version excludes your latest edits." : "";
  qr.replaceChildren();
  link.removeAttribute("href");
  link.hidden = copy.hidden = steps.hidden = true;
  message.textContent = "Preparing the running app...";
  dialog.showModal();
  const url = new URL("../app/", location.href);
  // A later Install can replace this offer while compression is in progress.
  let closed = false;
  dialog.onclose = () => { closed = true; };
  try {
    const [hash, fragment] = await Promise.all([
      crypto.subtle.digest("SHA-256", binary),
      transfer(index < 0 ? undefined : programs[index + 1], source)
    ]);
    if (closed) return;
    if (fragment === null) {
      message.textContent = "This app is too large for an install link. You can still run it in the IDE.";
      return;
    }
    url.searchParams.set("app", name);
    url.searchParams.set("build", new Uint8Array(hash).toBase64({alphabet:"base64url", omitPadding:true}));
    url.hash = fragment;
    message.textContent = fragment
      ? "Anyone with this link can read " + (index < 0 ? "your source code." : "your source edits.")
      : "";
    link.href = url.href;
    steps.hidden = false;
    if (standalone) {
      copy.hidden = false;
      copy.textContent = "Copy link";
      steps.textContent = "Paste the link into Safari to add this app to your Home Screen.";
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
