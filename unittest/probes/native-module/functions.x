typedef struct PlainResource { long value; } *PlainResource;
void PlainResource.cleanup(PlainResource resource) { (void) resource; }
protocol Cleanup(PlainResource);

static long hidden(long value) => value - 4;
long version(void) => hidden(21);
