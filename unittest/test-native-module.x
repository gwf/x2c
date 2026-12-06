/*  test-native-module.x -- compiler stamps and native module views */

#include "native-module.x"
#include "test-support.x"
#include "test-macros.x"

static void native_module_checks_stamp_before_loading(void) {
  $test.scoped();
  Path dir = Path.temp_dir();
  defer dir.remove_tree();
  Path file = dir.join("image");
  String stamp = "x2c-module-stamp:0123456789abcdef";
  int descriptors = 0;
  file.write_text("no stamp");
  EXPECT_INT_EQ(x2c_image_stamp(file, stamp, descriptors), -1);
  File image = fopen(file, "wb");
  image.write_all(stamp, stamp.len() + 1);
  image.close();
  EXPECT_INT_EQ(x2c_image_stamp(file, stamp, descriptors), 1);
  EXPECT_INT_EQ(x2c_image_stamp(file, "x2c-module-stamp:other", descriptors), 0);
  EXPECT_FALSE(descriptors);
  EXPECT_NULL(NativeModule.getindex(NULL, "missing"));
  EXPECT_NULL(NativeModule.names(NULL));
}

void native_module_suite(void) {
  $test.run(native_module_checks_stamp_before_loading);
}
