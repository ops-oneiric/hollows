import { test } from 'node:test';
import assert from 'node:assert/strict';
import { INF, ORE_VALUE, T, TPS, W, nb, oreOfTile, xOf, yOf } from '../src/sim/consts.ts';
import { ASTEROIDS } from '../src/sim/content.ts';
import { generate } from '../src/sim/gen.ts';
import { NEST, World, replay } from '../src/sim/world.ts';
import { POLICIES, playBot } from '../src/sim/bots.ts';

const cfg = (seed: number) => ({ seed, asteroid: 'iron', rig: 'prospector' });
const run = (w: World, ticks: number): void => {
  for (let i = 0; i < ticks && w.phase !== 'over'; i++) {
    if (w.phase === 'pick') w.apply({ k: 'pick', i: 0 });
    w.tickOnce();
  }
};
/** A straight plan from the shaft: `n` tiles down. */
const shaft = (w: World, n: number): number[] => {
  const out: number[] = [];
  for (let k = 2; k < 2 + n; k++) out.push(w.entrance + k * W);
  return out;
};

test('generation: every seed gives a valid asteroid', () => {
  const def = ASTEROIDS[0];
  for (let seed = 1; seed <= 300; seed++) {
    const a = generate(seed, def);
    assert.equal(a.nests.length, def.nests + 1, 'three nests plus the core');
    assert.equal(a.nests.filter((n) => n.core).length, 1);
    assert.ok(a.oreValue >= def.oreValueRange[0] && a.oreValue <= def.oreValueRange[1], `ore in range (seed ${seed})`);
    let ore = 0;
    for (const t of a.tiles) ore += ORE_VALUE[oreOfTile(t)];
    assert.equal(ore, a.oreValue);
    for (const nest of a.nests) {
      const d = Math.abs(xOf(nest.center) - xOf(a.entrance)) + Math.abs(yOf(nest.center) - yOf(a.entrance));
      assert.ok(d >= 12, 'no nest within 12 tiles of the rig');
      for (const t of nest.tiles) assert.equal(a.tiles[t], T.NEST);
    }
    assert.equal(a.tiles[a.entrance], T.OPEN);
  }
});

test('generation: the same seed gives the same rock', () => {
  const a = generate(42, ASTEROIDS[0]);
  const b = generate(42, ASTEROIDS[0]);
  assert.deepEqual(Array.from(a.tiles), Array.from(b.tiles));
  assert.notDeepEqual(Array.from(a.tiles), Array.from(generate(43, ASTEROIDS[0]).tiles));
});

test('digging: the drill digs a plan in order and each tile adds tremor', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 6);
  w.apply({ k: 'plan', tiles: plan });
  run(w, 20 * TPS);
  for (const t of plan) assert.equal(w.tiles[t], T.OPEN);
  assert.equal(w.stats.dug, 6);
  assert.ok(w.tremor >= 600, 'at least one tremor per tile');
  assert.equal(w.plan.length, 0);
});

test('digging: a tile that touches no open tunnel is never dug', () => {
  const w = new World(cfg(11));
  const far = w.entrance + 10 * W;
  w.apply({ k: 'plan', tiles: [far] });
  run(w, 10 * TPS);
  assert.notEqual(w.tiles[far], T.OPEN);
  assert.equal(w.stats.dug, 0);
});

test('plans: tapping a planned tile cancels the rest of that stroke', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 8);
  w.apply({ k: 'plan', tiles: plan });
  w.apply({ k: 'cancel', tile: plan[3] });
  assert.deepEqual(w.plan, plan.slice(0, 3));
  run(w, 20 * TPS);
  assert.equal(w.stats.dug, 3);
});

test('hauling: ore counts only once it is in the hold', () => {
  // Find a seed with ore on the shaft line, dig it, and watch it come home.
  for (let seed = 1; seed < 200; seed++) {
    const w = new World(cfg(seed));
    const plan = shaft(w, 8);
    if (!plan.some((t) => oreOfTile(w.tiles[t]))) continue;
    w.apply({ k: 'plan', tiles: plan });
    let sawLoose = false;
    for (let i = 0; i < 60 * TPS; i++) {
      w.tickOnce();
      if (w.looseCount > 0) {
        sawLoose = true;
        if (w.bots.every((b) => b.load.length === 0)) assert.ok(w.stats.oreDropped > w.holdValue());
      }
    }
    assert.ok(sawLoose);
    assert.ok(w.holdValue() > 0, 'the hauler banked the ore');
    assert.equal(w.looseCount, 0);
    return;
  }
  assert.fail('no seed with ore under the rig');
});

test('tremor: crossing a threshold wakes a nest, which digs its way to the tunnels', () => {
  const w = new World(cfg(5));
  w.tremor = w.thresholds()[0] * 100;
  w.tickOnce();
  const woken = w.nests.filter((n) => n.state !== NEST.DORMANT);
  assert.equal(woken.length, 1);
  assert.ok(!woken[0].core, 'the core sleeps until the others have woken');
  assert.equal(woken[0].state, NEST.STIRRING);
  run(w, 60 * TPS);
  assert.ok(w.rigAll[woken[0].center] < INF, 'the brood reached the network');
  assert.ok(w.stats.kills > 0 || w.enemies.length > 0 || w.hull < w.hullMax);
});

test('nests: digging next to a sleeping nest wakes it at once, and stronger', () => {
  const calm = new World(cfg(5));
  const nest = calm.nests[0];
  calm.tremor = calm.thresholds()[0] * 100;
  calm.tickOnce();
  const calmSize = calm.nests.find((n) => n.state !== NEST.DORMANT)?.queue.length ?? 0;

  // Carve a tunnel to the tile beside the chamber by hand, then dig that tile.
  const w = new World(cfg(5));
  const beside = nb(nest.tiles[1], 0);
  let t = w.entrance;
  const path: number[] = [];
  while (yOf(t) < yOf(beside)) path.push((t += W));
  while (xOf(t) !== xOf(beside)) path.push((t += Math.sign(xOf(beside) - xOf(t))));
  for (const p of path.slice(0, -1)) if (w.tiles[p] !== T.NEST) w.tiles[p] = T.OPEN;
  w.dirtyTiles = true;
  w.apply({ k: 'plan', tiles: [beside] });
  run(w, 20 * TPS);
  assert.notEqual(w.nests[0].state, NEST.DORMANT);
  assert.ok(w.nests[0].breached);
  assert.ok(calmSize > 0);
});

test('flow field: a blast door blocks sleepers but not the route through it', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 8);
  w.apply({ k: 'plan', tiles: plan });
  run(w, 20 * TPS);
  const deep = plan[7];
  assert.ok(w.rigDist[deep] < INF);
  w.apply({ k: 'place', tile: plan[2], dev: 'door' });
  run(w, 3 * TPS);
  assert.equal(w.rigDist[deep], INF, 'no door-free route');
  assert.ok(w.rigAll[deep] < INF, 'but a route exists through the door');
  assert.equal(w.powerUsed(), 1);
});

test('sentry: fires only along straight tunnels', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 8);
  const side = [plan[7] + 1, plan[7] + 2, plan[7] + 3];
  w.apply({ k: 'plan', tiles: [...plan, ...side] });
  run(w, 30 * TPS);
  w.apply({ k: 'place', tile: plan[1], dev: 'sentry' });
  run(w, 3 * TPS);
  const sentry = w.devices[0];
  assert.equal(sentry.lanes[2], 6, 'sees straight down the shaft');
  assert.equal(sentry.lanes[1], 0);
  assert.equal(sentry.lanes[3], 0);
});

test('power: devices draw power and removing one refunds it', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 10);
  w.apply({ k: 'plan', tiles: plan });
  run(w, 25 * TPS);
  for (const [i, dev] of ['sentry', 'sentry', 'coil'].entries()) w.apply({ k: 'place', tile: plan[i * 2], dev });
  assert.equal(w.powerUsed(), 6);
  assert.equal(w.placeError(plan[7], 'door'), 'Not enough power');
  w.apply({ k: 'remove', tile: plan[0] });
  assert.equal(w.powerUsed(), 4);
  assert.equal(w.placeError(plan[7], 'door'), null);
});

test('seismic charge: collapses tunnel back into rock and burns its power', () => {
  const w = new World(cfg(11));
  const plan = shaft(w, 8);
  w.apply({ k: 'plan', tiles: plan });
  run(w, 20 * TPS);
  const before = w.powerTotal();
  w.apply({ k: 'place', tile: plan[5], dev: 'charge' });
  run(w, 4 * TPS);
  assert.equal(w.tiles[plan[5]], T.ROCK);
  assert.equal(w.tiles[plan[4]], T.ROCK);
  assert.equal(w.tiles[plan[6]], T.ROCK);
  assert.equal(w.tiles[plan[2]], T.OPEN);
  assert.equal(w.powerTotal(), before - 1);
  assert.equal(w.devices.length, 0);
});

test('lift-off: the hold is banked whole; ejecting keeps a quarter', () => {
  const w = new World(cfg(11));
  w.holdCenti = 4000;
  w.apply({ k: 'liftoff' });
  run(w, 16 * TPS);
  assert.equal(w.result, 'lifted');
  assert.equal(w.banked, 40);

  const e = new World(cfg(11));
  e.holdCenti = 4000;
  e.hull = 0;
  e.tickOnce();
  assert.equal(e.result, 'ejected');
  assert.equal(e.banked, 10);
});

test('window: the run ends when the asteroid drifts out of range', () => {
  const w = new World(cfg(11));
  run(w, 601 * TPS);
  assert.equal(w.phase, 'over');
  assert.equal(w.result, 'stranded');
  assert.equal(w.tick, 600 * TPS);
});

test('determinism: the same seed and inputs give the same run', () => {
  for (const policy of POLICIES) {
    const a = playBot(cfg(77), policy);
    const b = playBot(cfg(77), policy);
    assert.equal(a.tick, b.tick);
    assert.equal(a.hash(), b.hash(), policy);
    assert.equal(a.banked, b.banked);
  }
});

test('determinism: a run can be rebuilt from its seed and input log', () => {
  const a = playBot(cfg(123), 'comb');
  assert.ok(a.log.length > 5);
  const b = replay(a.cfg, a.log);
  assert.equal(b.tick, a.tick);
  assert.equal(b.hash(), a.hash());
  assert.equal(b.result, a.result);
  assert.equal(b.banked, a.banked);
});

test('save and resume: replaying to a saved tick restores the exact state', () => {
  const a = playBot(cfg(9), 'spiral', { maxTicks: 150 * TPS });
  assert.equal(a.phase, 'play');
  const saved = JSON.parse(JSON.stringify({ cfg: a.cfg, log: a.log, tick: a.tick }));
  const b = replay(saved.cfg, saved.log, saved.tick);
  assert.equal(b.tick, a.tick);
  assert.equal(b.hash(), a.hash());
  // Both continue identically.
  for (let i = 0; i < 300; i++) {
    a.tickOnce();
    b.tickOnce();
  }
  assert.equal(b.hash(), a.hash());
});

test('upgrades: a pick changes the run and is part of the log', () => {
  const w = new World(cfg(5));
  w.pendingOffers = 1;
  w.tickOnce();
  assert.equal(w.phase, 'pick');
  assert.equal(w.offer.length, 3);
  const tickBefore = w.tick;
  w.tickOnce();
  assert.equal(w.tick, tickBefore, 'time stops while a pick is open');
  const id = w.offer[1];
  w.apply({ k: 'pick', i: 1 });
  assert.equal(w.phase, 'play');
  assert.deepEqual(w.owned, [id]);
  assert.equal(w.log[w.log.length - 1].c.k, 'pick');
});
