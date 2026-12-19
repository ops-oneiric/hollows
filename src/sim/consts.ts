// Shared constants for the deterministic simulation.
// Everything in src/sim uses integer math only, so a replay of a seed plus its
// input log gives the same result on every device.

export const W = 36;
export const H = 56;
export const N = W * H;

/** Simulation ticks per second. Drawing runs separately. */
export const TPS = 30;

/** Sub-tile units in one tile. A speed of 1.00 tiles/s is 100 units per tick. */
export const UNIT = 3000;

export const INF = 32767;

export const T = {
  VOID: 0,
  REGOLITH: 1,
  ROCK: 2,
  HARD: 3,
  IRON: 4,
  COBALT: 5,
  LUMEN: 6,
  GAS: 7,
  OPEN: 8,
  NEST: 9,
  AMBER: 10,
} as const;

/** Ore kinds, also used for loose ore lying in tunnels. 0 means none. */
export const ORE = { NONE: 0, IRON: 1, COBALT: 2, LUMEN: 3 } as const;
export const ORE_VALUE = [0, 1, 3, 8];
export const ORE_NAME = ['', 'iron', 'cobalt', 'lumen'];

// Neighbor order is fixed (N, E, S, W) so searches are deterministic.
export const DX = [0, 1, 0, -1];
export const DY = [-1, 0, 1, 0];

export const idx = (x: number, y: number): number => y * W + x;
export const xOf = (i: number): number => i % W;
export const yOf = (i: number): number => (i / W) | 0;
export const inBounds = (x: number, y: number): boolean => x >= 0 && y >= 0 && x < W && y < H;

/** Neighbor of tile i in direction d, or -1 when it falls off the grid. */
export function nb(i: number, d: number): number {
  const x = (i % W) + DX[d];
  const y = ((i / W) | 0) + DY[d];
  return x < 0 || y < 0 || x >= W || y >= H ? -1 : y * W + x;
}

export const secs = (s: number): number => Math.round(s * TPS);

/** Base dig time in ticks for each solid tile type. */
export const DIG_TICKS: Record<number, number> = {
  [T.REGOLITH]: 9, // 0.3 s
  [T.ROCK]: 24, // 0.8 s
  [T.HARD]: 75, // 2.5 s
  [T.IRON]: 24,
  [T.COBALT]: 24,
  [T.LUMEN]: 24,
  [T.GAS]: 0,
  [T.AMBER]: 45,
};

export const isSolidDiggable = (t: number): boolean =>
  t === T.REGOLITH || t === T.ROCK || t === T.HARD || t === T.IRON || t === T.COBALT || t === T.LUMEN || t === T.GAS || t === T.AMBER;

export const oreOfTile = (t: number): number =>
  t === T.IRON ? ORE.IRON : t === T.COBALT ? ORE.COBALT : t === T.LUMEN ? ORE.LUMEN : ORE.NONE;
