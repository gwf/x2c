// Compile coverage of the package interface. Never opens a device.
import "x2cui" with Ui, App, DeviceImage, LocationFix, MotionSample;

void hardware_api(Ui ui, DeviceImage &image, LocationFix &fix, MotionSample &sample, cui_texture texture) {
  App.camera_start(true);
  App.camera_status();
  App.camera_facing();
  if (App.camera_frame(image))
    ui.image_update(texture, 0, 0, image.width, image.height, image.rgba, image.width*4);
  App.camera_stop();
  App.photo_start();
  App.photo_status();
  App.photo_read(image);
  App.photo_stop();
  App.location_start(false);
  App.location_read(fix);
  App.location_stop();
  App.motion_start();
  App.motion_read(sample);
  App.motion_stop();
}

// Native builds report unsupported without modifying caller-owned images.
int main(void) {
  static DeviceImage image;
  LocationFix fix;
  MotionSample sample;
  if (sizeof fix != 8*sizeof(double) || sizeof sample != 12*sizeof(double)) return 1;
  if (App.camera_start(false) != <unavail> || App.camera_status() != <unavail>) return 2;
  if (App.camera_facing() != <unknown> || App.camera_frame(image)) return 3;
  if (App.photo_start() != <unavail> || App.photo_status() != <unavail> || App.photo_read(image)) return 4;
  if (App.location_start(false) != <unavail> || App.location_read(fix) != <unavail>) return 5;
  if (App.motion_start() != <unavail> || App.motion_read(sample) != <unavail>) return 6;
  App.camera_stop();
  App.photo_stop();
  App.motion_stop();
  App.location_stop();
  return 0;
}
