import { apps } from "../../scripts/apps.mjs";

export const groups = {
  "Computation": ["stutter"],
  "Fractals": ["diffuse", "lsys", "mrcm", "ifs", "mandel", "julia", "spider"],
  "Chaos": ["gen1d", "phase1d", "bifur1d", "henon", "henbif", "henwarp", "hencon",
    "lorenz", "rossler", "predprey", "mg", "gsw", "lotka"],
  "Complex systems": ["ca", "life", "hp", "boids", "termites", "vants", "sipd",
    "eipd", "assoc", "hopfield"],
  "Adaptation": ["gastring", "gabump", "gasurf", "gatask", "gaipd", "zcs", "zcscup", "mlp"],
};
export const nature = Object.entries(groups).flatMap(([group, names]) =>
  names.map(name => ({ ...apps.find(app => app.name === name), group })));
export const singleApps = apps.filter(app => app.name === app.program &&
  app.name !== "gallery" && app.name !== "stress");
