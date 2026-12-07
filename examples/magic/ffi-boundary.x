/* Search a native index. C's bsearch calls the comparator synchronously. */
#pragma x2c strict-regions
#include "ffi.x"
#include <stdlib.h>

typedef struct IdTable {
  int count;
  int ids[];
} IdTable;

static void release_ids(IdTable *ids) { free(ids); }
$ffi.handle(Index, IdTable *, release_ids);

typedef struct Query {
  int id;
  FfiBoundary boundary;
} Query;

/* Zero ends the search. The caller checks the boundary before using the match. */
static int compare_id(const void *key, const void *entry) {
  Query *query = (Query *) key;
  $ffi.callback(query.boundary, 0, {
    if (query.id < 0) raise %(bad-arg (operation "find id") (id $(query.id)));
    int id = *(const int *) entry;
    return (query.id > id) - (query.id < id);
  });
  return 0;
}

static Index odd_ids(int count) {
  IdTable *table = malloc(sizeof(*table) + count * sizeof(int));
  if (!table) raise %(alloc-fail (operation "build index"));
  table.count = count;
  for (int i = 0; i < count; i++) table.ids[i] = 2 * i + 1;
  return Index.wrap(table);
}

static int contains_id(Index index, int id) {
  Query query = {.id = id, .boundary = FfiBoundary.begin()};
  IdTable *table = index.native();
  void *match = bsearch(&query, table.ids, table.count, sizeof(int), compare_id);
  query.boundary.reraise();
  return match != NULL;
}

int main(void) {
  Index index = auto odd_ids(10);
  printf("id 7: %s\n", contains_id(index, 7) ? "found" : "absent");
  printf("id 8: %s\n", contains_id(index, 8) ? "found" : "absent");
  try contains_id(index, -1);
  catch %(bad-arg (operation "find id") (id ?id)): {
    printf("invalid id: %ld\n", id.integer());
    return 0;
  }
  return 1;
}
