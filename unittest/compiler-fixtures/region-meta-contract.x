#include "region-contracts-provider.x"
meta void retain_inner(void) {
  auto {
    Array values = [];
    store_values(values);
  }
}
