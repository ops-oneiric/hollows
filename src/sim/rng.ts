/** Seeded 32-bit generator (mulberry32). One instance drives a whole run. */
export class Rng {
  s: number;

  constructor(seed: number) {
    this.s = seed >>> 0;
  }

  /** Next unsigned 32-bit integer. */
  next(): number {
    const a = (this.s = (this.s + 0x6d2b79f5) >>> 0);
    let t = Math.imul(a ^ (a >>> 15), a | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return (t ^ (t >>> 14)) >>> 0;
  }

  /** Integer in [0, n). */
  int(n: number): number {
    return n <= 1 ? 0 : this.next() % n;
  }

  /** Integer in [a, b], inclusive. */
  range(a: number, b: number): number {
    return a + this.int(b - a + 1);
  }

  /** True pct times out of 100. */
  chance(pct: number): boolean {
    return this.int(100) < pct;
  }
}

/** Mixes two integers into a new seed. */
export function mixSeed(a: number, b: number): number {
  let h = (a ^ 0x9e3779b9) >>> 0;
  h = Math.imul(h ^ (b + 0x7f4a7c15), 0x85ebca6b) >>> 0;
  h ^= h >>> 13;
  h = Math.imul(h, 0xc2b2ae35) >>> 0;
  return (h ^ (h >>> 16)) >>> 0;
}
