// Asteroid generation. Integer math only: the same seed gives the same rock on
// every device, which is what makes the daily asteroid fair.
//
// Steps follow the design document:
//   1. Shape: an ellipse roughened with noise.
//   2. Hardness bands that increase with depth.
//   3. Caverns and gas pockets.
//   4. Ore veins laid as random walks, richer deeper down.
//   5. Nests, spaced apart and stronger with depth, plus one at the core.
//   6. Validation; a seed that fails is rerolled.

import { DX, DY, H, N, ORE_VALUE, T, W, idx, inBounds, nb, oreOfTile, xOf, yOf } from './consts.ts';
import type { AsteroidDef } from './content.ts';
import { Rng, mixSeed } from './rng.ts';

export interface NestSeed {
  tiles: number[];
  center: number;
  /** 1 is the shallowest band, 3 the deepest. */
  depth: number;
  core: boolean;
}

export interface Asteroid {
  tiles: Uint8Array;
  nests: NestSeed[];
  /** The open tile directly under the rig. Every tunnel connects back to it. */
  entrance: number;
  /** First and last rows that hold rock. */
  top: number;
  bottom: number;
  oreValue: number;
  /** How many rerolls the seed needed. */
  attempt: number;
}

const CX = W >> 1;
const TOP = 6;
const CY = 30;
const RX = 16;
const RY = 25;

const isPlainRock = (t: number): boolean => t === T.REGOLITH || t === T.ROCK || t === T.HARD;

export function generate(seed: number, def: AsteroidDef): Asteroid {
  for (let attempt = 0; attempt < 200; attempt++) {
    const a = tryGenerate(new Rng(mixSeed(seed, attempt)), def);
    if (a) {
      a.attempt = attempt;
      return a;
    }
  }
  throw new Error(`No valid asteroid for seed ${seed}`);
}

function tryGenerate(rng: Rng, def: AsteroidDef): Asteroid | null {
  const tiles = new Uint8Array(N);

  // 1. Shape. Each row gets a half-width from the ellipse plus smooth noise on
  // the left and right edges.
  const edgeNoise = (): number[] => {
    const ctrl: number[] = [];
    for (let k = 0; k <= H / 6 + 1; k++) ctrl.push(rng.range(-2, 2));
    const out: number[] = [];
    for (let y = 0; y < H; y++) {
      const k = (y / 6) | 0;
      const f = y % 6;
      out.push(ctrl[k] + (((ctrl[k + 1] - ctrl[k]) * f) / 6 | 0));
    }
    return out;
  };
  const nl = edgeNoise();
  const nr = edgeNoise();
  let bottom = TOP;
  for (let y = TOP; y < H; y++) {
    const t = y - CY;
    const s = RY * RY - t * t;
    if (s <= 0) continue;
    const hw = ((RX * Math.floor(Math.sqrt(s))) / RY) | 0;
    if (hw <= 0) continue;
    let left = CX - hw + nl[y];
    let right = CX + hw - 1 + nr[y];
    if (y <= TOP + 2) {
      // Keep a landing pad under the rig.
      left = Math.min(left, CX - 2);
      right = Math.max(right, CX + 2);
    }
    left = Math.max(1, left);
    right = Math.min(W - 2, right);
    for (let x = left; x <= right; x++) tiles[idx(x, y)] = T.ROCK;
    if (right >= left) bottom = y;
  }

  // Distance from each rock tile to open space, for the regolith shell and for
  // keeping caverns and nests away from the surface.
  const edge = new Int16Array(N).fill(-1);
  const queue: number[] = [];
  for (let i = 0; i < N; i++) {
    if (tiles[i] === T.VOID) continue;
    let exposed = false;
    for (let d = 0; d < 4; d++) {
      const n = nb(i, d);
      if (n < 0 || tiles[n] === T.VOID) exposed = true;
    }
    if (exposed) {
      edge[i] = 1;
      queue.push(i);
    }
  }
  for (let q = 0; q < queue.length; q++) {
    const i = queue[q];
    for (let d = 0; d < 4; d++) {
      const n = nb(i, d);
      if (n >= 0 && tiles[n] !== T.VOID && edge[n] < 0) {
        edge[n] = edge[i] + 1;
        queue.push(n);
      }
    }
  }

  const depthPct = (y: number): number => (((y - TOP) * 100) / (bottom - TOP)) | 0;

  // 2. Hardness. Blobby value noise on a coarse lattice, with a threshold that
  // rises with depth.
  const CELL = 5;
  const lw = ((W / CELL) | 0) + 2;
  const lh = ((H / CELL) | 0) + 2;
  const lattice: number[] = [];
  for (let i = 0; i < lw * lh; i++) lattice.push(rng.int(256));
  for (let y = 0; y < H; y++) {
    for (let x = 0; x < W; x++) {
      const i = idx(x, y);
      if (tiles[i] === T.VOID) continue;
      if (edge[i] <= 2) {
        tiles[i] = T.REGOLITH;
        continue;
      }
      const gx = (x / CELL) | 0;
      const gy = (y / CELL) | 0;
      const fx = x % CELL;
      const fy = y % CELL;
      const a = lattice[gy * lw + gx];
      const b = lattice[gy * lw + gx + 1];
      const c = lattice[(gy + 1) * lw + gx];
      const d = lattice[(gy + 1) * lw + gx + 1];
      const v = (((a * (CELL - fx) + b * fx) * (CELL - fy) + (c * (CELL - fx) + d * fx) * fy) / (CELL * CELL)) | 0;
      const threshold = 45 + ((depthPct(y) * 60) / 100 | 0) + def.hardBias;
      if (v < threshold) tiles[i] = T.HARD;
    }
  }

  const entrance = idx(CX, TOP);
  const manhattan = (a: number, b: number): number => Math.abs(xOf(a) - xOf(b)) + Math.abs(yOf(a) - yOf(b));

  /** A random rock tile within a depth band, at least `minEdge` from the surface. */
  const pickTile = (pctLo: number, pctHi: number, minEdge: number): number => {
    for (let tries = 0; tries < 60; tries++) {
      const y = TOP + (((bottom - TOP) * rng.range(pctLo, pctHi)) / 100 | 0);
      const x = rng.range(2, W - 3);
      const i = idx(x, y);
      if (isPlainRock(tiles[i]) && edge[i] >= minEdge) return i;
    }
    return -1;
  };

  // 3. Caverns and gas pockets.
  for (let c = 0; c < def.caverns; c++) {
    let at = pickTile(20, 90, 4);
    if (at < 0 || manhattan(at, entrance) < 8) continue;
    const steps = rng.range(10, 16);
    for (let s = 0; s < steps; s++) {
      tiles[at] = T.OPEN;
      const n = nb(at, rng.int(4));
      if (n >= 0 && tiles[n] !== T.VOID && edge[n] >= 3) at = n;
    }
  }
  for (let g = 0; g < def.gasPockets; g++) {
    const at = pickTile(12, 98, 2);
    if (at < 0 || manhattan(at, entrance) < 6) continue;
    tiles[at] = T.GAS;
    if (rng.chance(50)) {
      const n = nb(at, rng.int(4));
      if (n >= 0 && isPlainRock(tiles[n]) && manhattan(n, entrance) >= 6) tiles[n] = T.GAS;
    }
  }

  // 4. Ore veins.
  const vein = (type: number, count: number, pctLo: number, pctHi: number): void => {
    for (let v = 0; v < count; v++) {
      let at = pickTile(pctLo, pctHi, 1);
      if (at < 0) continue;
      const steps = rng.range(4, 8);
      for (let s = 0; s < steps; s++) {
        if (isPlainRock(tiles[at]) && manhattan(at, entrance) > 1) tiles[at] = type;
        const n = nb(at, rng.int(4));
        if (n >= 0 && tiles[n] !== T.VOID) at = n;
      }
    }
  };
  vein(T.IRON, def.veins.iron, 4, 60);
  vein(T.COBALT, def.veins.cobalt, 28, 85);
  vein(T.LUMEN, def.veins.lumen, 55, 98);

  // 5. Nests. Each is a 3x3 chamber. The core nest sits deep on the center line.
  const nests: NestSeed[] = [];
  const placeNest = (cx: number, cy: number, depth: number, core: boolean): boolean => {
    const center = idx(cx, cy);
    const cells: number[] = [];
    for (let dy = -1; dy <= 1; dy++) {
      for (let dx = -1; dx <= 1; dx++) {
        const x = cx + dx;
        const y = cy + dy;
        if (!inBounds(x, y)) return false;
        const i = idx(x, y);
        if (tiles[i] === T.VOID || edge[i] < 3) return false;
        cells.push(i);
      }
    }
    if (manhattan(center, entrance) < 12) return false;
    for (const other of nests) if (manhattan(center, other.center) < 9) return false;
    for (const i of cells) tiles[i] = T.NEST;
    // Nothing open or explosive may touch a sleeping nest.
    for (let dy = -2; dy <= 2; dy++) {
      for (let dx = -2; dx <= 2; dx++) {
        const x = cx + dx;
        const y = cy + dy;
        if (!inBounds(x, y)) continue;
        const i = idx(x, y);
        if (tiles[i] === T.OPEN || tiles[i] === T.GAS) tiles[i] = T.ROCK;
      }
    }
    nests.push({ tiles: cells, center, depth, core });
    return true;
  };

  const coreY = TOP + (((bottom - TOP) * 68) / 100 | 0);
  let placedCore = false;
  for (let tries = 0; tries < 20 && !placedCore; tries++) {
    placedCore = placeNest(CX + rng.range(-2, 2), coreY + rng.range(-2, 2), 3, true);
  }
  if (!placedCore) return null;

  const bands = [
    [22, 40],
    [42, 60],
    [70, 88],
  ];
  let side = rng.chance(50) ? 1 : -1;
  for (let n = 0; n < def.nests; n++) {
    const depth = 1 + (((n * 3) / def.nests) | 0);
    const [lo, hi] = bands[depth - 1];
    let ok = false;
    for (let tries = 0; tries < 40 && !ok; tries++) {
      const y = TOP + (((bottom - TOP) * rng.range(lo, hi)) / 100 | 0);
      const x = CX + side * rng.range(5, 12);
      ok = placeNest(x, y, depth, false);
    }
    if (!ok) return null;
    side = -side;
  }
  // Wake order should run shallow to deep; keep the core last.
  nests.sort((a, b) => (a.core === b.core ? yOf(a.center) - yOf(b.center) : a.core ? 1 : -1));

  // The richest ore rings the core nest. That is the reason to stay late.
  const core = nests[nests.length - 1];
  for (let tries = 0; tries < 16; tries++) {
    const dx = rng.range(-3, 3);
    const dy = rng.range(-3, 3);
    if (Math.max(Math.abs(dx), Math.abs(dy)) < 2) continue;
    const x = xOf(core.center) + dx;
    const y = yOf(core.center) + dy;
    if (!inBounds(x, y)) continue;
    const i = idx(x, y);
    if (isPlainRock(tiles[i])) tiles[i] = rng.chance(60) ? T.LUMEN : T.COBALT;
  }

  // The rig's starting shaft.
  tiles[entrance] = T.OPEN;
  tiles[idx(CX, TOP + 1)] = T.OPEN;

  // 6. Validation.
  let oreValue = 0;
  for (let i = 0; i < N; i++) oreValue += ORE_VALUE[oreOfTile(tiles[i])];
  if (oreValue < def.oreValueRange[0] || oreValue > def.oreValueRange[1]) return null;

  // Every nest must be reachable by digging from the rig.
  const seen = new Uint8Array(N);
  const reach = [entrance];
  seen[entrance] = 1;
  for (let q = 0; q < reach.length; q++) {
    const i = reach[q];
    for (let d = 0; d < 4; d++) {
      const x = xOf(i) + DX[d];
      const y = yOf(i) + DY[d];
      if (!inBounds(x, y)) continue;
      const n = idx(x, y);
      if (seen[n] || tiles[n] === T.VOID) continue;
      seen[n] = 1;
      if (tiles[n] !== T.NEST) reach.push(n);
    }
  }
  for (const nest of nests) if (!nest.tiles.some((i) => seen[i])) return null;

  return { tiles, nests, entrance, top: TOP, bottom, oreValue, attempt: 0 };
}
