#pragma x2c strict-regions
void observe(int *);
void ended_read(void) {
  int *value = xmalloc(sizeof(int));
  xfree(value);
  observe(value);
}
