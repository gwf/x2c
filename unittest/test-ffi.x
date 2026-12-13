/*  test-ffi.x -- native ownership and callback return boundaries */

#include "ffi.x"
#include "test-support.x"
#include "test-macros.x"

static void _release(int *calls) { ++*calls; }

$ffi.handle(FfiTestHandle, int *, _release, 1);

static void ffi_handle_readers_check_the_tag(void) {
  $test.scoped();
  FfiTestHandle handle = FfiTestHandle.wrap(NULL);
  Var boxed = handle;
  FfiTestHandle copy = boxed;
  EXPECT_NOT_NULL(copy);
  EXPECT_PTR_EQ(copy, handle);
  EXPECT_PTR_EQ(boxed.ffitesthandle(), handle);
  EXPECT_NULL(copy.native());

  Var other = [];
  FfiTestHandle absent = other;
  EXPECT_NULL(absent);
  EXPECT_NULL(other.ffitesthandle_payload());
  Var missing = void;
  absent = missing;
  EXPECT_NULL(absent);
  int caught = 0;
  try other.ffitesthandle();
  catch %(no-convert (source array) (target "FfiTestHandle")): caught++;
  EXPECT_INT_EQ(caught, 1);
}

static void ffi_releases_each_native_handle_once(void) {
  int calls = 0;
  Scope.open();
  FfiTestHandle a = FfiTestHandle.wrap(&calls);
  FfiTestHandle b = FfiTestHandle.wrap(&calls);
  Var boxed = b;
  EXPECT_TRUE(boxed is FfiTestHandle);
  EXPECT_TRUE(boxed.ffitesthandle().native() == &calls);
  a.close();
  EXPECT_TRUE(a.native() == NULL);
  a.free();
  EXPECT_INT_EQ(calls, 1);
  Scope.close();
  EXPECT_INT_EQ(calls, 2);
}

static int _callback(FfiBoundary *boundary) {
  $ffi.callback(*boundary, -1, {
    auto Context local = Context.open_isolated_named("foreign callback");
    raise %(bad-state (reason $("owned".upper())));
  });
  return 0;
}

static int _driver(FfiBoundary *boundary, int *returned) {
  int status = _callback(boundary);
  *returned = 1;
  return status;
}

static void ffi_delivers_errors_after_the_native_call(void) {
  FfiBoundary boundary = FfiBoundary.begin();
  int returned = 0, caught = 0;
  EXPECT_INT_EQ(_driver(&boundary, &returned), -1);
  EXPECT_INT_EQ(returned, 1);
  try boundary.reraise();
  catch %(bad-state (reason "OWNED")): caught = 1;
  EXPECT_INT_EQ(caught, 1);
}

void ffi_suite(void) {
  $test.run(ffi_handle_readers_check_the_tag);
  $test.run(ffi_releases_each_native_handle_once);
  $test.run(ffi_delivers_errors_after_the_native_call);
}
