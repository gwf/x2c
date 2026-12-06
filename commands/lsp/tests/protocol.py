"""Paced source and dependency changes against the resident language server."""
from pathlib import Path
import sys
import subprocess
import tempfile

from client import Client, position


root = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="x2c-lsp-protocol-") as temporary:
    directory = Path(temporary).resolve()
    source = directory / "main.x"
    disk = "int value(void);\nint main(void) { return value(); }\n"
    source.write_text(disk)
    client = Client(root, directory, ["translate", str(source)])
    try:
        for separator in ("\n", "\r", "\r\n"):
            line = "int main(void) { /*\U0001f642*/ return value(); }"
            text = "int value(void);" + separator + line + separator
            client.opened(source, text)
            assert client.compiler_diagnostics() == []
            column = len(line[:line.index("value")].encode("utf-16-le")) // 2
            hover = client.hover(source, 1, column)
            assert "int value(void);" in hover["contents"]["value"], hover
            assert hover["range"]["start"] == {"line": 1, "character": column}, hover
        client.opened(source, "int broken(void) { return ; + }\n")
        diagnostics = client.compiler_diagnostics()
        assert any(row["code"] == "parse" for row in diagnostics), diagnostics
    finally:
        client.close()

    client = Client(root, directory, ["translate", "--live-symbols", str(source)])
    try:
        client.opened(source, disk)
        assert client.compiler_diagnostics() == []
        assert "int value(void);" in client.hover(source, 1, 25)["contents"]["value"]
        client.opened(source, disk + "/* unsaved */\n")
        assert client.compiler_diagnostics() == []
        assert client.hover(source, 1, 25) is None
        client.send("textDocument/didSave", {
            "textDocument": {"uri": source.as_uri()}, "text": disk})
        assert client.compiler_diagnostics() == []
        assert "int value(void);" in client.hover(source, 1, 25)["contents"]["value"]
    finally:
        client.close()

    client = Client(root, directory, ["translate", str(source)])
    try:
        client.opened(source, disk.replace("int value", "double value"))
        assert client.compiler_diagnostics() == []
        assert "double value(void);" in client.hover(source, 1, 25)["contents"]["value"]
        client.send("textDocument/didClose", {"textDocument": {"uri": source.as_uri()}})
        assert client.compiler_diagnostics() == []
        assert "int value(void);" in client.hover(source, 1, 25)["contents"]["value"]
    finally:
        client.close()

    header = directory / "decl.xh"
    header.write_text("int value(void);\n")
    source.write_text('#include "decl.xh"\nint main(void) { return value(); }\n')
    client = Client(root, directory, ["translate", str(source)])
    try:
        client.opened(source, source.read_text())
        assert client.compiler_diagnostics() == []
        header_text = "/*\U0001f642*/double value(void);\r\nint spare(void);\r\n"
        client.opened(header, header_text, "c")
        assert client.compiler_diagnostics() == []
        assert "double value(void);" in client.hover(source, 1, 25)["contents"]["value"]

        def change_header(version, changes):
            client.send("textDocument/didChange", {"textDocument": {
                "uri": header.as_uri(), "version": version}, "contentChanges": changes})
            return client.compiler_diagnostics()

        def edit(start, end, text):
            return {"range": {"start": start, "end": end}, "text": text}

        # The second range starts in the first replacement and crosses CRLF.
        inserted = "/*\U0001f642*/int spare(void);\r\n"
        modified = inserted + header_text
        assert change_header(2, [
            edit(position(header_text, "/*"), position(header_text, "/*"), inserted),
            edit(position(modified, "int spare"), position(modified, " value"), "long")
        ]) == []
        assert "long value(void);" in client.hover(source, 1, 25)["contents"]["value"]

        replacement = "/*\U0001f642*/int value(void);\n"
        assert change_header(3, [
            {"text": replacement},
            edit(position(replacement, "int"), position(replacement, " value"), "float")
        ]) == []
        assert "float value(void);" in client.hover(source, 1, 25)["contents"]["value"]
        assert header.read_text() == "int value(void);\n"
        assert client.capabilities["textDocumentSync"]["change"] == 2
        diagnostics = change_header(4, [{"text": "int broken(;\n"}])
        assert any(row["code"] == "parse" and row.get("relatedInformation", [{}])[0]
                   .get("location", {}).get("uri") == header.as_uri() for row in diagnostics), diagnostics
    finally:
        client.close()

    source.write_text("int disk_only(void);\n")
    (directory / "helper.x").write_text("meta int twice(int x) => x * 2;\n")
    client = Client(root, directory, ["translate", str(source)])
    try:
        client.opened(source, '#include "helper.x"\n'
            'int value(void) { return $twice(1); }\n')
        assert client.compiler_diagnostics() == []
        assert "int value(void);" in client.hover(source, 1, 4)["contents"]["value"]
    finally:
        client.close()
    helpers = subprocess.run(
        ["pgrep", "-f", str(directory / "cache/meta/project-")],
        capture_output=True, text=True)
    assert helpers.returncode == 1, ("helper survives shutdown", helpers.stdout)
print("language server positions, clean CPP, and dependency overlays passed")
