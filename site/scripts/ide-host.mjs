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

export async function showHost({input, source, binary}) {
  const dialog = document.querySelector("#host-app");
  const message = document.querySelector("#transfer");
  const link = document.querySelector("#open-app");
  const save = document.querySelector("#save-app");
  const qr = document.querySelector("#qr");
  const name = input.split("/").pop().slice(0, -2);
  const file = URL.createObjectURL(new Blob([binary], {type:"application/wasm"}));
  save.href = file;
  save.download = name + ".wasm";
  dialog.onclose = () => URL.revokeObjectURL(file);
  qr.replaceChildren();
  link.removeAttribute("href");
  link.textContent = "";
  message.textContent = "Preparing the running build...";
  document.querySelector("#network").textContent =
    location.protocol !== "https:" || location.hostname === "localhost"
      ? "For installation on another device, open the IDE at a reachable HTTPS address." : "";
  dialog.showModal();
  try {
    const url = new URL("./app/", location.href);
    const hash = await crypto.subtle.digest("SHA-256", binary);
    url.searchParams.set("app", name);
    url.searchParams.set("build", new Uint8Array(hash).toBase64({alphabet:"base64url", omitPadding:true}));
    const {source:original} = await (await fetch(new URL(name + ".json", url))).json();
    if (original !== source) url.hash = await transfer(original, source);
    const code = qrcode(0, "M");
    code.addData(url.href);
    code.make();
    qr.innerHTML = code.createSvgTag({cellSize:6, scalable:true});
    link.href = url.href;
    link.textContent = "Open " + name + " in a new tab";
    message.textContent = url.hash === "#file"
      ? "This edit needs a file. Save the running build, transfer it to Files on your iPhone, then choose it from the installed app."
      : url.hash ? "The link contains source edits. Only share it with people you trust. Tap Build and open or choose the saved build in Files."
      : "This links to the running catalog build.";
  } catch (error) { message.textContent = String(error); }
}
