/* Exercise the browser SDK's two imports through the public picker. */
import "x2cui" with DeviceFile, DevicePicker;
#include "test-support.x"
#include "../../../unittest/test-macros.x"

static int requested, response, step, terminal;

int x2c_device_pick(int mode) {
  requested = mode;
  step = 0;
  return response;
}

int x2c_device_metadata(void *buffer, uint32_t capacity) {
  // Length, logical size, path. The second record starts unaligned.
  static unsigned char first[] = {
    5, 0, 0, 0,    1, 0, 0, 0, 2, 0, 0, 0, 'd', '/', 'a', 0xc3, 0xa9,
    1, 0, 0, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 'b'
  };
  static unsigned char last[] = {
    3, 0, 0, 0,    8, 0, 0, 0, 0, 0, 0, 0, 'd', '/', 'c'
  };
  EXPECT_TRUE(capacity >= 4096 && capacity <= 65536);
  switch (step++) {
    case 0: return 0;
    case 1: memcpy(buffer, first, sizeof first); return sizeof first;
    case 2: memcpy(buffer, last, sizeof last); return sizeof last;
    default: return terminal;
  }
}

static void paths_and_sizes_survive_a_second_batch(void) {
  DevicePicker picker = DevicePicker.new();
  response = 1;
  terminal = -1;
  EXPECT_TRUE(picker.poll() == <idle>);
  EXPECT_TRUE(picker.pick_folder() == <pending>);
  EXPECT_INT_EQ(requested, 1);
  EXPECT_TRUE(picker.pick_files() == <busy>);
  EXPECT_TRUE(picker.poll() == <pending>);
  EXPECT_TRUE(picker.poll() == <batch>);
  int count = 0;
  String saved = NULL;
  foreach (DeviceFile file in picker) {
    if (!count) {
      saved = file.path;
      EXPECT_FALSE(file.name_only);
      EXPECT_TRUE(file.size == 8589934593ULL);
    } else {
      EXPECT_STR_EQ(file.path, "b");
      EXPECT_TRUE(file.name_only);
      EXPECT_TRUE(file.size == 0);
    }
    count++;
  }
  EXPECT_INT_EQ(count, 2);
  EXPECT_TRUE(picker.poll() == <batch>);
  foreach (DeviceFile file in picker) {
    EXPECT_STR_EQ(file.path, "d/c");
    EXPECT_TRUE(file.size == 8);
    count++;
  }
  EXPECT_TRUE(picker.poll() == <done>);
  foreach (DeviceFile file in picker) count++;
  EXPECT_INT_EQ(count, 3);
  EXPECT_STR_EQ(saved, "d/a\xc3\xa9");
}

static void files_are_available_after_cancel_or_rejection(void) {
  DevicePicker picker = DevicePicker.new();
  response = -4;
  EXPECT_TRUE(picker.pick_folder() == <no-folder>);
  response = 1;
  EXPECT_TRUE(picker.pick_files() == <pending>);
  EXPECT_INT_EQ(requested, 2);
  step = 3;
  terminal = -2;
  EXPECT_TRUE(picker.poll() == <cancelled>);
  EXPECT_TRUE(picker.pick_files() == <pending>);
  step = 3;
  terminal = -3;
  EXPECT_TRUE(picker.poll() == <rejected>);
  EXPECT_TRUE(picker.poll() == <idle>);
}

int main(void) {
  TestHarness_begin();
  $test.run(paths_and_sizes_survive_a_second_batch);
  $test.run(files_are_available_after_cancel_or_rejection);
  return TestHarness_finish();
}
