import labels from "../../examples/ide/app/labels.json" with {type:"json"};
import qrcode from "qrcode-generator";

// Encode a single replacement against the site's source. Large edits travel
// as a file instead. Never substitute the catalog build for a different one.
async function transfer(original, source) {
  let start = 0, end = original.length, tail = source.length;
  while (start < end && original[start] === source[start]) start++;
  while (end > start && tail > start && original[end-1] === source[tail-1]) { end--; tail--; }
  const json = JSON.stringify([start, end, source.slice(start, tail)]);
  const stream = new Blob([json]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(stream).arrayBuffer());
  return bytes.length <= 900 ? bytes.toBase64({alphabet:"base64url", omitPadding:true}) : "file";
}

export async function showHost({input, source, binary}, draftDiffers, buildFailed) {
  const dialog = document.querySelector("#host-app");
  const message = document.querySelector("#transfer");
  const link = document.querySelector("#open-app");
  const save = document.querySelector("#save-app");
  const share = dialog.querySelector("#share-app");
  const shareFile = dialog.querySelector("#share-file");
  if (shareFile) shareFile.hidden = true;
  const steps = dialog.querySelector("#steps");
  steps.hidden = false;
  const copy = dialog.querySelector("#copy-app");
  const handoff = dialog.querySelector("#handoff");
  const standalone = navigator.standalone || matchMedia("(display-mode: standalone)").matches;
  share.hidden = copy.hidden = true;
  handoff.textContent = "";
  const qr = document.querySelector("#qr");
  const name = input.split("/").pop().slice(0, -2);
  const file = URL.createObjectURL(new Blob([binary], {type:"application/wasm"}));
  save.href = file;
  save.hidden = true;
  dialog.classList.remove("file");
  dialog.querySelector("#running strong").textContent = labels[name] ?? name;
  const build = dialog.querySelector("#running code");
  build.textContent = "";
  dialog.querySelector("#draft").textContent = buildFailed
    ? "The latest build failed. Install will use the running version."
    : draftDiffers ? "The running version excludes your latest edits." : "";
  dialog.onclose = () => URL.revokeObjectURL(file);
  qr.replaceChildren();
  link.removeAttribute("href");
  link.textContent = "";
  message.textContent = "Preparing the running build...";
  const local = location.protocol !== "https:" || ["localhost", "127.0.0.1", "[::1]"].includes(location.hostname);
  dialog.querySelector("figcaption").textContent = local ? "Local preview only" : "Scan with your iPhone camera";
  document.querySelector("#network").textContent = local
    ? "To scan from another device, reopen the IDE at an HTTPS address your iPhone can reach." : "";
  dialog.showModal();
  try {
    const url = new URL("../app/", location.href);
    const hash = await crypto.subtle.digest("SHA-256", binary);
    if (save.href !== file) return;
    const id = new Uint8Array(hash).toBase64({alphabet:"base64url", omitPadding:true});
    build.textContent = id.slice(0, 8);
    save.download = name + "-" + build.textContent + ".wasm";
    save.hidden = false;
    url.searchParams.set("app", name);
    url.searchParams.set("build", id);
    // Named programs have no published source to patch. Save their actual
    // binary even when the device cannot reach the installation page.
    const programs = JSON.parse(document.querySelector("#canvas").dataset.programs);
    const index = programs.indexOf(input);
    if (index < 0) url.hash = "file";
    else if (programs[index + 1] !== source) url.hash = await transfer(programs[index + 1], source);
    if (save.href !== file) return;
    const code = qrcode(0, "M");
    code.addData(url.href);
    code.make();
    qr.innerHTML = code.createSvgTag({cellSize:6, scalable:true});
    link.href = url.href;
    link.textContent = "Open app";
    const trial = shareFile && index < 0;
    if (standalone || trial) {
      handoff.textContent = "To install in Safari, copy the link and paste it into the address bar.";
      share.hidden = !navigator.share || trial;
      copy.hidden = false;
      share.onclick = async () => {
        try {
          await navigator.share({url:url.href});
        } catch (error) {
          if (save.href === file && error.name !== "AbortError")
            handoff.textContent = "Could not share. Copy the link and paste it into Safari.";
        }
      };
      copy.onclick = async () => {
        try {
          await navigator.clipboard.writeText(url.href);
          if (save.href === file) handoff.textContent = trial
            ? "Link copied. Paste it into the prepared Safari tab."
            : "Link copied. Paste it into Safari.";
        } catch {
          if (save.href === file) handoff.textContent = "Touch and hold Open app to copy the link.";
        }
      };
    }
    const needsFile = url.hash === "#file";
    dialog.classList.toggle("file", needsFile);
    dialog.querySelector("#actions").prepend(needsFile ? save : link);
    message.textContent = url.hash === "#file"
      ? "Save this build to Files on your iPhone first. While online, open the setup link and choose the saved file from the Home Screen app."
      : url.hash ? "The link contains your edits. Share only with people you trust. Choose Build and open from the Home Screen while online."
      : "Open the running catalog build on your iPhone.";
    if (trial) {
      const files = [new File([binary], save.download, {type:"application/wasm"})];
      message.textContent = "Save the build to Files under On My iPhone.";
      handoff.textContent = "For the airplane mode test, copy the link and paste it into the prepared Safari tab. For regular setup, open the app online.";
      steps.hidden = true;
      if (navigator.canShare?.({files})) {
        shareFile.hidden = false;
        shareFile.onclick = async () => {
          try {
            await navigator.share({files});
          } catch (error) {
            if (save.href === file && error.name !== "AbortError")
              handoff.textContent = "Could not share the file. Try Save build.";
          }
        };
      }
    }
  } catch (error) {
    if (save.href === file) message.textContent = "Could not prepare the link. " + error.message;
  }
}
