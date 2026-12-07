/* Search a native index. C's bsearch calls the comparator synchronously. */
#pragma x2c strict-regions
#include "ffi.x"
#include <stdlib.h>

static void release_ids(int *ids) { free(ids); }
$ffi.handle(Index, int *, release_ids);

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
  int *ids = malloc(count * sizeof(*ids));
  if (!ids) raise %(alloc-fail (operation "build index"));
  for (int i = 0; i < count; i++) ids[i] = 2 * i + 1;
  return Index.wrap(ids);
}

static int contains_id(Index index, int count, int id) {
  Query query = {.id = id, .boundary = FfiBoundary.begin()};
  void *match = bsearch(&query, index.native(), count, sizeof(int), compare_id);
  query.boundary.reraise();
  return match != NULL;
}

int main(void) {
  int count = 10;
  Index index = auto odd_ids(count);
  printf("id 7: %s\n", contains_id(index, count, 7) ? "found" : "absent");
  printf("id 8: %s\n", contains_id(index, count, 8) ? "found" : "absent");
  try contains_id(index, count, -1);
  catch %(bad-arg (operation "find id") (id ?id)): {
    printf("invalid id: %ld\n", id.integer());
    return 0;
  }
  return 1;
}
