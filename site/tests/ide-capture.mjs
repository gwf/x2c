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

int main(void) {
  App app = auto App.open(title: "Capture", width: 400, height: 240);
  auto AppMenu menu = AppMenu.open(app, "Capture", "1", false);
  const AudioSpec spec = {.freq = 48000, .format = 0x8120, .channels = 1, .samples = 1024};
  if (SDL_InitSubSystem(0x10)) return 1;
  uint32_t mic = 0;
  while (menu.frame()) {
    menu.draw();
    Ui ui = app.ui();
    if (!mic && ui.button("Start")) mic = SDL_OpenAudioDevice(NULL, 1, &spec, NULL, 0);
    if (mic && ui.button("Stop")) {
      SDL_CloseAudioDevice(mic);
      mic = 0;
      ui.request_redraw();
    }
  }
  return 0;
}`;

await guest(source, async page => {
  await page.evaluate(() => {
    const audio = new AudioContext();
    window.grants = [];
    window.tracks = [];
    navigator.mediaDevices.getUserMedia = () => new Promise(resolve => {
      const {stream} = audio.createMediaStreamDestination();
      tracks.push(stream.getAudioTracks()[0]);
      grants.push(() => resolve(stream));
    });
  });
  async function press(label) {
    const button = await page.waitForFunction(label => window.inspectUI?.()?.nodes.find(
      n => n.role === 'button' && n.label === label), label);
    const result = await button.evaluate(({id}) => window.interactUI({id, action:'press'}, () => true));
    assert(result.delivered, result.error);
  }
  const grant = index => page.evaluate(i => grants[i](), index);
  const states = () => page.evaluate(() => tracks.map(track => track.readyState));
  await press('Start');
  await grant(0);
  await press('Stop');
  assert.deepEqual(await states(), ['ended']);
  await press('Start');
  await press('Stop');
  await grant(1);
  assert.deepEqual(await states(), ['ended','ended']);
  await press('Start');
  await press('Stop');
  await press('Start');
  await grant(3);
  await grant(2);
  assert.deepEqual(await states(), ['ended','ended','ended','live']);
  await press('Stop');
  assert.deepEqual(await states(), ['ended','ended','ended','ended']);
  console.log('PASS AppMenu, capture close, late grant and superseded grant');
});
