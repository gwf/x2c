from pathlib import Path

HERE = Path(__file__).resolve().parent


def adapt(client):
    # Keep the native client and the reply loop, including its diagnostics.
    # A guest runs synchronously. It pulls the call, then each answer.
    source = client.read_text()
    for marker, replacement in [
        ("    if (!_start())", """    double start = _now();
    defer elapsed_call(start);
    if (!in_process() && !_start())"""),
        ("  if (!status) _stopped(call, _exit_reason());\n}",
         """  if (!status) _stopped(call, _exit_reason());
  if (in_process() && message.car() != <answer>) _run_guest(call);
}"""),
        ("  active.input.write_len(bytes, (size_t) n);",
         """  record_bytes(1, bytes, (size_t) n);
  active.input.write_len(bytes, (size_t) n);"""),
        ("  size_t done = 0, size = active.output.len();",
         """  size_t done = 0, size = active.output.len();
  record_bytes(0, bytes, size);
  if (in_process()) return 1;"""),
    ]:
        if source.count(marker) != 1:
            raise RuntimeError(f"unexpected client source at {marker}")
        source = source.replace(marker, replacement)
    client.write_text(source + "\n" + (HERE / "bridge.x").read_text())
