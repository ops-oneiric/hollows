// Scripted players for the balance simulation. Each bot follows one tunnel
// policy with simple rules for placing devices. Running every policy over
// many seeds shows whether one layout wins everywhere: a dominant strategy,
// which the content should be retuned to remove.

import { H, T, TPS, W, idx, inBounds, nb, oreOfTile, xOf, yOf } from './consts.ts';
import { NEST, World } from './world.ts';
import type { RunConfig } from './world.ts';

export const POLICIES = ['shaft', 'comb', 'spiral', 'loop'] as const;
export type Policy = (typeof POLICIES)[number];

interface Wish {
  x: number;
  y: number;
  dev: string;
}

interface Layout {
  /** Line segments to dig, in tile coordinates, as [x0, y0, x1, y1]. */
  lines: number[][];
  devices: Wish[];
}

function layout(policy: Policy, ex: number, ey: number): Layout {
  switch (policy) {
    case 'shaft':
      // One long straight road: a perfect sentry lane and nothing else.
      return {
        lines: [[ex, ey, ex, ey + 34]],
        devices: [{ x: ex, y: ey + 2, dev: 'sentry' }, { x: ex, y: ey + 13, dev: 'sentry' }, { x: ex, y: ey + 24, dev: 'sentry' }],
      };
    case 'comb': {
      // A shaft with side teeth: more rock reached, several junctions.
      const lines = [[ex, ey, ex, ey + 28]];
      for (let k = 0; k < 5; k++) {
        const y = ey + 5 + k * 5;
        const side = k % 2 ? 1 : -1;
        lines.push([ex, y, ex + side * 9, y]);
      }
      return {
        lines,
        devices: [{ x: ex, y: ey + 2, dev: 'sentry' }, { x: ex, y: ey + 5, dev: 'coil' }, { x: ex, y: ey + 10, dev: 'coil' }],
      };
    }
    case 'spiral': {
      // A winding road: long to walk, full of bends, no long lanes.
      const lines: number[][] = [[ex, ey, ex, ey + 14]];
      let x = ex;
      let y = ey + 14;
      const dirs = [[1, 0], [0, 1], [-1, 0], [0, -1]];
      for (let k = 0; k < 9; k++) {
        const len = 3 + ((k / 2) | 0) * 3;
        const [dx, dy] = dirs[k % 4];
        const nx = x + dx * len;
        const ny = Math.max(ey + 4, y + dy * len);
        lines.push([x, y, nx, ny]);
        x = nx;
        y = ny;
      }
      return {
        lines,
        devices: [{ x: ex, y: ey + 2, dev: 'sentry' }, { x: ex, y: ey + 14, dev: 'coil' }, { x: ex, y: ey + 8, dev: 'coil' }],
      };
    }
    default:
      // A ring: two routes to everything, long straights on each side.
      return {
        lines: [
          [ex, ey, ex, ey + 5],
          [ex - 9, ey + 5, ex + 9, ey + 5],
          [ex - 9, ey + 5, ex - 9, ey + 27],
          [ex + 9, ey + 5, ex + 9, ey + 27],
          [ex - 9, ey + 27, ex + 9, ey + 27],
        ],
        devices: [{ x: ex, y: ey + 2, dev: 'sentry' }, { x: ex, y: ey + 5, dev: 'coil' }, { x: ex - 9, y: ey + 5, dev: 'sentry' }],
      };
  }
}

/** Tiles a careful player leaves alone: sleeping nests and the rock around them. */
function keepOut(w: World): Uint8Array {
  const out = new Uint8Array(W * H);
  for (const nest of w.nests) {
    if (nest.state !== NEST.DORMANT) continue;
    for (const t of nest.tiles) {
      for (let dy = -2; dy <= 2; dy++) {
        for (let dx = -2; dx <= 2; dx++) {
          const x = xOf(t) + dx;
          const y = yOf(t) + dy;
          if (inBounds(x, y)) out[idx(x, y)] = 1;
        }
      }
    }
  }
  return out;
}

/**
 * After the base layout is dug, every bot mines the same way: a tunnel to the
 * nearest ore it has scanned, or toward unscanned rock when it knows of none.
 * The layouts differ; the appetite does not.
 */
function digToward(w: World, goal: (tile: number) => boolean): number[] {
  const avoid = keepOut(w);
  const size = W * H;
  // Walking distance from the drill across the open network.
  const walk = new Int32Array(size).fill(-1);
  const start = w.drill.alive ? w.drill.tile : w.entrance;
  const open = [start];
  walk[start] = 0;
  for (let q = 0; q < open.length; q++) {
    const t = open[q];
    for (let d = 0; d < 4; d++) {
      const n = nb(t, d);
      if (n >= 0 && walk[n] < 0 && w.tiles[n] === T.OPEN) {
        walk[n] = walk[t] + 1;
        open.push(n);
      }
    }
  }
  // Cheapest route: walking costs 1 a tile, digging 3. Bucketed Dijkstra.
  const DIG = 3;
  const dist = new Int32Array(size).fill(1 << 30);
  const parent = new Int32Array(size).fill(-1);
  const buckets: number[][] = [];
  const push = (t: number, c: number): void => {
    dist[t] = c;
    (buckets[c] ??= []).push(t);
  };
  for (const t of open) push(t, walk[t]);
  for (let c = 0; c < buckets.length; c++) {
    const bucket = buckets[c];
    if (!bucket) continue;
    for (let k = 0; k < bucket.length; k++) {
      const t = bucket[k];
      if (dist[t] !== c) continue;
      if (parent[t] >= 0 && goal(t)) {
        const path: number[] = [];
        for (let at = t; parent[at] >= 0; at = parent[at]) path.push(at);
        return path.reverse();
      }
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n < 0 || avoid[n] || dist[n] <= c + DIG) continue;
        const type = w.tiles[n];
        if (type === T.VOID || type === T.NEST || type === T.OPEN) continue;
        if (w.revealed[n] && type === T.GAS) continue;
        parent[n] = t;
        push(n, c + DIG);
      }
    }
  }
  return [];
}

/** Turns a layout into an ordered dig plan that keeps clear of nests. */
function planTiles(w: World, lay: Layout): number[] {
  const want = new Uint8Array(W * H);
  for (const [x0, y0, x1, y1] of lay.lines) {
    const steps = Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0));
    for (let s = 0; s <= steps; s++) {
      const x = x0 + Math.sign(x1 - x0) * s;
      const y = y0 + Math.sign(y1 - y0) * s;
      if (inBounds(x, y) && w.tiles[idx(x, y)] !== T.VOID) want[idx(x, y)] = 1;
    }
  }
  // An experienced player scans first and does not dig into a sleeping nest.
  const avoid = keepOut(w);
  for (let i = 0; i < W * H; i++) if (avoid[i]) want[i] = 0;
  // Depth-first from the rig, so the drill finishes one branch before the next.
  const order: number[] = [];
  const seen = new Uint8Array(W * H);
  const stack = [w.entrance];
  seen[w.entrance] = 1;
  while (stack.length) {
    const t = stack.pop() as number;
    order.push(t);
    for (let d = 3; d >= 0; d--) {
      const n = nb(t, d);
      if (n >= 0 && want[n] && !seen[n]) {
        seen[n] = 1;
        stack.push(n);
      }
    }
  }
  return order;
}

export interface BotResult {
  policy: Policy;
  seed: number;
  result: string;
  banked: number;
  seconds: number;
  waves: number;
  hull: number;
  dug: number;
  hash: number;
}

export interface BotOptions {
  /** Leave when the hull drops to this percentage. */
  bailHullPct?: number;
  /** Stop after this many ticks even if the run is not over (for tests). */
  maxTicks?: number;
}

/** Plays one whole run with a policy and returns the world for inspection. */
export function playBot(cfg: RunConfig, policy: Policy, opts: BotOptions = {}): World {
  const w = new World(cfg);
  w.emit = false;
  const lay = layout(policy, xOf(w.entrance), yOf(w.entrance));
  w.apply({ k: 'scan' });
  w.apply({ k: 'plan', tiles: planTiles(w, lay) });
  const wishes = lay.devices.slice();
  const bail = opts.bailHullPct ?? 40;
  const maxTicks = opts.maxTicks ?? Infinity;

  // Scans in a row that turned up nothing new to mine.
  let dry = 0;
  let scans = 0;
  while (w.phase !== 'over' && w.tick < maxTicks) {
    if (w.phase === 'pick') {
      w.apply({ k: 'pick', i: 0 });
      continue;
    }
    if (w.tick % 5 === 0) {
      for (let i = 0; i < wishes.length; i++) {
        const tile = idx(wishes[i].x, wishes[i].y);
        if (!w.placeError(tile, wishes[i].dev)) {
          w.apply({ k: 'place', tile, dev: wishes[i].dev });
          wishes.splice(i--, 1);
        }
      }
      if (w.scanCd === 0) {
        w.apply({ k: 'scan' });
        scans++;
      }
      if (w.liftoff < 0) {
        if (w.plan.length === 0) {
          let path = digToward(w, (t) => w.revealed[t] > 0 && oreOfTile(w.tiles[t]) > 0);
          if (!path.length) path = digToward(w, (t) => !w.revealed[t]).slice(0, 8);
          if (path.length) {
            w.apply({ k: 'plan', tiles: path });
            dry = 0;
            scans = 0;
          } else if (scans > 0) {
            dry += scans;
            scans = 0;
          }
        }
        const idle = dry >= 2 && w.plan.length === 0 && !w.waveActive() && w.looseCount === 0;
        if (idle || w.hull * 100 <= w.hullMax * bail || w.windowLeft <= 45 * TPS) w.apply({ k: 'liftoff' });
      }
    }
    w.tickOnce();
  }
  return w;
}

export function runBot(seed: number, policy: Policy, opts: BotOptions = {}): BotResult {
  const w = playBot({ seed, asteroid: 'iron', rig: 'prospector' }, policy, opts);
  return {
    policy, seed, result: w.result, banked: w.banked, seconds: (w.tick / TPS) | 0,
    waves: w.stats.waves, hull: Math.max(0, w.hull), dug: w.stats.dug, hash: w.hash(),
  };
}
