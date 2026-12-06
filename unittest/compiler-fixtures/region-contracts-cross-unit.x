#include "region-contracts-provider.x"
void retain_inner(void) {
  auto {
    Array values = [];
    store_values(values);
  }
}
