// Переводит data.js из браузерной версии в data/world.json, который читает Godot.
// node tools/convert_map.mjs <путь к data.js>
import { readFileSync, writeFileSync } from 'node:fs';
const src = readFileSync(process.argv[2], 'utf8');
const m = await import('data:text/javascript;base64,' + Buffer.from(src).toString('base64'));
const say = l => l.map(([who, text]) => ({ who, text }));
const spot = (x, y) => ({ x: x * m.W, z: y * m.D });
const out = {
  width: m.W, depth: m.D,
  zones: m.ZONES.map(([to, name], i) => ({ to: to * m.W, name, growth: m.GROWTH[i].map(([model, chance]) => ({ model, chance })) })),
  sizes: m.SIZE,
  wrecks: m.WRECKS.map(([model, length, x, y, radius, name, lines]) => ({ model, length, ...spot(x, y), radius, name, lines: say(lines) })),
  probe: { model: 'zond', length: 9, ...spot(m.PROBE[0], m.PROBE[1]), radius: m.PROBE[2], name: m.PROBE[3], lines: say(m.PROBE[4]) },
  pockets: m.POCKETS.map(([id, x, y, name, lines]) => ({ id, ...spot(x, y), name, lines: say(lines) })),
  nest: spot(...m.NEST), vent: spot(...m.VENT),
  goals: m.GOALS.map(([kind, target, text]) => ({ kind, target, text })),
  beasts: m.BEASTS,
  life: m.LIFE.map(([id, count, x, y, spread, height]) => ({ id, count, ...spot(x, y), spread, height })),
  intro: say(m.INTRO), jokes: say(m.JOKES), grumble: say(m.GRUMBLE),
  say: Object.fromEntries(Object.entries(m.SAY).map(([k, [who, text]]) => [k, { who, text }])),
  who: Object.fromEntries(Object.entries(m.WHO).map(([k, [name, color]]) => [k, { name, color }])),
  endings: m.ENDINGS,
};
writeFileSync(new URL('../data/world.json', import.meta.url), JSON.stringify(out, null, 1) + '\n');
