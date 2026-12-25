// package.mjs appends each family once, including its helper functions
// and data. The same registry drives the offscreen suite and these apps.
export const scenes = Object.create(null);
export const families = Object.create(null);

export function componentProgram(name) {
  const scene = scenes[name];
  if (!scene) throw Error('Unknown x2cui scene: ' + name);
  return families[scene.family] + `
int main(void) {
  App app = auto App.open(title: "${name}", width: 720, height: 480);
  Family family = ${scene.family}_family();
  for (int i = 0; i < family.count; i++) {
    if (family.scenes[i].name != "${name}") continue;
    while (app.frame()) {
      Ui ui = app.ui();
      ui.column (width: fill, height: fill, pad: 28, gap: 16, bg: background)
        family.scenes[i].draw(ui);
    }
    return 0;
  }
  return 1;
}
`;
}
