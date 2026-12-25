// Optional. Run with node site/tests/ide-capture.mjs SDK_DIR.
import assert from 'node:assert/strict';
import {guest} from './ide-guest.mjs';

const source = `
import "x2cui" with App, AppMenu, Ui;
#include <stdint.h>

// SDL2 capture ABI. The browser SDK does not ship SDL_audio.h.
typedef struct {
  int freq;
  uint16_t format;
  uint8_t channels, silence;
  uint16_t samples, padding;
  uint32_t size;
  void (*callback)(void *, uint8_t *, int);
  void *userdata;
} AudioSpec;
extern int SDL_InitSubSystem(uint32_t);
extern uint32_t SDL_OpenAudioDevice(const char *, int, const AudioSpec *, AudioSpec *, int);
extern void SDL_CloseAudioDevice(uint32_t);
extern void x2c_mic_refresh(void);
extern int x2c_mic_count(void);
extern int x2c_mic_label(int, char *, int);
extern int x2c_mic_configure(int, int, int);
extern int x2c_mic_status(void);
extern int x2c_mic_setting(int);

int main(void) {
  App app = auto App.open(title: "Capture", width: 400, height: 240);
  auto AppMenu menu = AppMenu.open(app, "Capture", "1", false);
  AudioSpec spec = {.freq = 48000, .format = 0x8120, .channels = 1, .samples = 1024};
  if (SDL_InitSubSystem(0x10)) return 1;
  uint32_t mic = 0;
  while (menu.frame()) {
    Pool.open();
    defer Pool.close();
    menu.draw();
    Ui ui = app.ui();
    char label[128];
    if (!mic && ui.button("Refresh")) x2c_mic_refresh();
    if (!mic && x2c_mic_count() == 2 && x2c_mic_label(1, label, sizeof label) > 0 &&
        ui.button(String.new(label))) {
      if (!x2c_mic_configure(1, 1, 1)) return 2;
      spec.channels = 2;
      mic = SDL_OpenAudioDevice(NULL, 1, &spec, NULL, 0);
    }
    if (!mic && ui.button("Start")) mic = SDL_OpenAudioDevice(NULL, 1, &spec, NULL, 0);
    if (mic && ui.button("Stop")) {
      SDL_CloseAudioDevice(mic);
      mic = 0;
      ui.request_redraw();
    }
    ui.label(App.microphone_status().str());
    if (x2c_mic_count() == -1 || mic) ui.request_wakeup(0.02);
    if (x2c_mic_status() == -1 && x2c_mic_label(-1, label, sizeof label) > 0)
      ui.text(String.new(label));
    if (x2c_mic_status() == 2)
      ui.text(String.format("Granted %d %d %d %d %d", x2c_mic_setting(0),
        x2c_mic_setting(1), x2c_mic_setting(2), x2c_mic_setting(3), x2c_mic_setting(4)));
  }
  return 0;
}`;

await guest(source, async page => {
  await page.evaluate(() => {
    const audio = new AudioContext();
    window.requests = [];
    navigator.mediaDevices.enumerateDevices = async () => [
      {kind:'audioinput', deviceId:'a', label:'Built-in'},
      {kind:'audiooutput', deviceId:'b', label:'Speaker'},
      {kind:'audioinput', deviceId:'c', label:'USB'}
    ];
    navigator.mediaDevices.getUserMedia = constraints => new Promise((resolve, reject) => {
      requests.push({
        constraints, reject,
        grant() {
          // The stream is live and silent.
          const {stream} = audio.createMediaStreamDestination();
          this.track = stream.getAudioTracks()[0];
          this.track.getSettings = () => ({deviceId:'c', channelCount:2, sampleRate:44100,
            echoCancellation:false, autoGainControl:true});
          resolve(stream);
        }
      });
    });
  });
  async function press(label) {
    const button = await page.waitForFunction(label => window.inspectUI?.()?.nodes.find(
      n => n.role === 'button' && n.label === label), label);
    const result = await button.evaluate(({id}) => window.interactUI({id, action:'press'}, () => true));
    assert(result.delivered, result.error);
  }
  const grant = (index = -1) => page.evaluate(i => requests.at(i).grant(), index);
  const fail = (name, constraint) => page.evaluate(error => requests.at(-1).reject(error), {name, constraint});
  const states = () => page.evaluate(() => requests.map(r => r.track?.readyState));
  const visible = label => page.waitForFunction(label => window.inspectUI?.()?.nodes.some(
    n => n.label === label), label);
  await visible('stopped');
  await press('Start');
  await visible('pending');
  assert.deepEqual(await page.evaluate(() => requests[0].constraints), {audio:true, video:false});
  await grant(0);
  await visible('active');
  await press('Stop');
  await visible('stopped');
  assert.deepEqual(await states(), ['ended']);
  await press('Start');
  await visible('pending');
  await press('Stop');
  await grant(1);
  await visible('stopped');
  assert.deepEqual(await states(), ['ended','ended']);
  await press('Start');
  await press('Stop');
  await press('Start');
  await grant(3);
  await grant(2);
  await visible('active');
  assert.deepEqual(await states(), ['ended','ended','ended','live']);
  await press('Stop');
  assert.deepEqual(await states(), ['ended','ended','ended','ended']);
  console.log('PASS AppMenu, capture close, late grant and superseded grant');

  for (const [error, state] of [['NotAllowedError','denied'], ['NotFoundError','unavail']]) {
    await press('Start');
    await fail(error);
    await visible(state);
    await visible(error);
    await press('Stop');
  }

  // A denial arriving after a retry cannot change the replacement stream.
  await press('Start');
  await press('Stop');
  await press('Start');
  await grant();
  await visible('active');
  const frame = await page.evaluate(() => {
    requests.at(-2).reject({name:'NotAllowedError'});
    return window.inspectUI().frame;
  });
  await page.waitForFunction(f => window.inspectUI().frame > f, frame);
  await visible('active');
  for (const muted of [true, false]) {
    await page.evaluate(muted => {
      const {track} = requests.at(-1);
      Object.defineProperty(track, 'muted', {value:muted, configurable:true});
      track.dispatchEvent(new Event(muted ? 'mute' : 'unmute'));
    }, muted);
    await visible(muted ? 'interrupt' : 'active');
  }
  await page.evaluate(() => {
    const {track} = requests.at(-1);
    track.stop();
    track.dispatchEvent(new Event('ended'));
  });
  await visible('interrupt');
  await visible('Microphone disconnected');
  await press('Stop');
  await visible('stopped');
  console.log('PASS denial, unavailable input, retry, mute and disconnection');

  await press('Refresh');
  await press('USB');
  assert.deepEqual(await page.evaluate(() => requests.at(-1).constraints), {video:false, audio:{
    deviceId:{exact:'c'}, channelCount:{exact:2}, echoCancellation:false,
    noiseSuppression:false, autoGainControl:false
  }});
  await grant();
  await visible('Granted 2 44100 0 -1 1');
  await press('Stop');
  assert.equal((await states()).at(-1), 'ended');
  await press('USB');
  await fail('OverconstrainedError', 'channelCount');
  await visible('OverconstrainedError (channelCount)');
  await visible('unavail');
  await press('Stop');
  console.log('PASS microphone selection, exact channels, track settings and rejection');
});
