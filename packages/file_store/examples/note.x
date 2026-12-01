/* Build a named file, retain its version, and conditionally save an edit. */
#include "path.x"
import "file_store" with FileStore, FileStoreOptions, FileOp, FileResult, FileVersion;

static void require_ok(FileOp operation) {
  const FileResult *result = operation.result();
  if (result.status != <ok>)
    raise %(io-fail (status $(result.status)) (reason $(String.new(result.diagnostic))));
}

int main(void) {
  Path directory = Path.temp_dir();
  defer directory.remove_tree();
  FileOp opening = auto FileStore.open((FileStoreOptions){<directory>, directory});
  require_ok(opening);
  FileStore store = auto opening.take_store();
  String initial = "# Notes\n", edited = "# Notes\n\nA saved edit.\n";
  FileOp created = auto store.create("notes.md", initial, initial.len());
  require_ok(created);
  FileVersion saved = auto created.result().version.copy();
  FileOp changed = auto store.replace("notes.md", saved, edited, edited.len());
  require_ok(changed);
  FileOp reading = auto store.read("notes.md", 4096);
  require_ok(reading);
  const FileResult *result = reading.result();
  fwrite(result.bytes, 1, result.length, stdout);
  FileOp stale = auto store.replace("notes.md", saved, "stale", 5);
  printf("Old version: %s\n", stale.result().status.str());
  return 0;
}
