// The run simulation: a deterministic state machine on a 36 x 56 grid.
//
// Rules of this file:
//   - Integer math only. No Math.random, no clocks, no floating point state.
//   - All change comes from tick() or from a logged command passed to apply().
//   - A run can be rebuilt exactly from its config and its command log.
//
// Nothing in here touches the DOM, so the same code runs in the browser and
// headless in Node for tests and the balance simulation.

import {
  DIG_TICKS, DX, DY, INF, N, ORE_VALUE, T, TPS, UNIT, W,
  isSolidDiggable, nb, oreOfTile, secs, xOf, yOf,
} from './consts.ts';
import {
  ENEMIES, UPGRADES, asteroidDef, deviceDef, enemyDef, rigDef, upgradeDef,
} from './content.ts';
import type { AsteroidDef, DeviceDef, EnemyDef, RigDef, UpgradeDef } from './content.ts';
import { generate } from './gen.ts';
import { Rng, mixSeed } from './rng.ts';

export interface RunConfig {
  seed: number;
  asteroid: string;
  rig: string;
}

export type Cmd =
  | { k: 'plan'; tiles: number[] }
  | { k: 'cancel'; tile: number }
  | { k: 'place'; tile: number; dev: string }
  | { k: 'remove'; tile: number }
  | { k: 'scan' }
  | { k: 'recall' }
  | { k: 'liftoff' }
  | { k: 'pick'; i: number; again?: boolean }
  | { k: 'reroll' }
  | { k: 'skip' };

export interface LogEntry {
  t: number;
  c: Cmd;
}

export type SimEvent =
  | { e: 'dig'; tile: number; was: number }
  | { e: 'breach'; tile: number }
  | { e: 'ore'; tile: number; kind: number }
  | { e: 'pickup'; tile: number; kind: number }
  | { e: 'bank'; kind: number }
  | { e: 'eat'; tile: number }
  | { e: 'amber'; tile: number; amount: number }
  | { e: 'wake'; nest: number; breached: boolean }
  | { e: 'connect'; nest: number }
  | { e: 'cleared'; nest: number }
  | { e: 'spawn'; tile: number; def: string }
  | { e: 'shot'; from: number; x: number; y: number; gun: boolean }
  | { e: 'zap'; tile: number; range: number }
  | { e: 'spit'; x: number; y: number; to: number }
  | { e: 'die'; x: number; y: number; def: string }
  | { e: 'hull'; amount: number }
  | { e: 'gas'; tile: number }
  | { e: 'collapse'; tiles: number[] }
  | { e: 'built'; tile: number; def: string }
  | { e: 'devlost'; tile: number }
  | { e: 'botlost'; tile: number; drill: boolean }
  | { e: 'scan'; tile: number; radius: number }
  | { e: 'offer' }
  | { e: 'upgrade'; id: string }
  | { e: 'liftoff' }
  | { e: 'over'; result: string };

export const NEST = { DORMANT: 0, STIRRING: 1, AWAKE: 2, CLEARED: 3 } as const;

export interface Mover {
  tile: number;
  /** Tile being moved into, or -1 when standing. */
  next: number;
  /** Progress toward next, 0..UNIT. */
  prog: number;
  /** Last direction moved (index into DX/DY). */
  dir: number;
}

export interface Enemy extends Mover {
  id: number;
  def: EnemyDef;
  hp: number;
  cd: number;
  nest: number;
  spawnCd: number;
  slowed: boolean;
  /** Tick of the last attack, for drawing. */
  acted: number;
}

export interface Device {
  id: number;
  def: DeviceDef;
  tile: number;
  hp: number;
  hpMax: number;
  /** Ticks of construction left. A device does nothing until this is zero. */
  build: number;
  cd: number;
  /** Open tiles visible in each direction (sentries only). */
  lanes: number[];
  aimX: number;
  aimY: number;
  fired: number;
}

export interface Bot extends Mover {
  id: number;
  drill: boolean;
  hp: number;
  hpMax: number;
  alive: boolean;
  respawn: number;
  path: number[];
  wait: number;
  // Drill only.
  dig: number;
  digProg: number;
  digNeed: number;
  // Hauler only.
  load: number[];
  home: boolean;
}

export interface Nest {
  id: number;
  tiles: number[];
  center: number;
  depth: number;
  core: boolean;
  state: number;
  breached: boolean;
  queue: string[];
  spawnCd: number;
  alive: number;
}

export interface Breach {
  path: number[];
  at: number;
  prog: number;
  nest: number;
}

function defaultMods() {
  return {
    digPct: 100,
    hardTicks: DIG_TICKS[T.HARD],
    tremorPct: 100,
    drillHpPct: 100,
    respawnTicks: secs(10),
    scanRadiusPct: 100,
    scanCdPct: 100,
    haulers: 0,
    haulCapPct: 100,
    haulSpeedPct: 100,
    haulHpPct: 100,
    rarePct: 0,
    damagePct: 100,
    sentryRange: 0,
    power: 0,
    doorHpPct: 100,
    coilRange: 0,
    foamSlowPct: 0,
    buildPct: 100,
    hullPct: 100,
    gunCdPct: 100,
    repairPct: 0,
    liftTicks: secs(15),
    ejectKeepPct: 25,
    windowTicks: secs(600),
    amberPct: 100,
  };
}
export type Mods = ReturnType<typeof defaultMods>;

// Wave strength budget. Each enemy has a cost; a nest spends its budget on
// enemies its depth allows. These are the main difficulty dials.
const WAVE_BASE = 10;
const WAVE_PER_DEPTH = 8;
const WAVE_PER_WAVE = 5;
const WAVE_CORE_BONUS = 10;

const SCAN_RADIUS = 9;
const SCAN_TICKS = secs(20);
const GAS_DAMAGE = 40;
const BREACH_TICKS: Record<number, number> = { [T.REGOLITH]: 6, [T.ROCK]: 12, [T.HARD]: 24 };
const BREACH_COST: Record<number, number> = {
  [T.OPEN]: 1, [T.REGOLITH]: 2, [T.ROCK]: 4, [T.HARD]: 8,
  [T.IRON]: 4, [T.COBALT]: 4, [T.LUMEN]: 4, [T.GAS]: 12, [T.AMBER]: 6,
};

/** Breadth-first distances from a set of source tiles across passable tiles. */
function bfs(dist: Int16Array, pass: Uint8Array, sources: number[], queue: Int16Array): void {
  dist.fill(INF);
  let head = 0;
  let tail = 0;
  for (const s of sources) {
    if (dist[s] !== 0) {
      dist[s] = 0;
      queue[tail++] = s;
    }
  }
  while (head < tail) {
    const i = queue[head++];
    const d = dist[i] + 1;
    const x = i % W;
    let n = i - W;
    if (n >= 0 && pass[n] && dist[n] > d) { dist[n] = d; queue[tail++] = n; }
    n = i + 1;
    if (x < W - 1 && pass[n] && dist[n] > d) { dist[n] = d; queue[tail++] = n; }
    n = i + W;
    if (n < N && pass[n] && dist[n] > d) { dist[n] = d; queue[tail++] = n; }
    n = i - 1;
    if (x > 0 && pass[n] && dist[n] > d) { dist[n] = d; queue[tail++] = n; }
  }
}

export class World {
  cfg: RunConfig;
  asteroid: AsteroidDef;
  rig: RigDef;
  rng: Rng;
  tick = 0;

  tiles: Uint8Array;
  /** Nest id per tile, or -1. Kept after a chamber opens, for drawing. */
  nestAt: Int8Array;
  revealed: Uint8Array;
  /** Loose ore lying on an open tile (an ORE kind), or 0. */
  loose: Uint8Array;
  looseCount = 0;
  /** Stroke id of a planned tile, or 0. */
  planned: Uint16Array;
  plan: number[] = [];
  strokeSeq = 0;

  entrance: number;
  top: number;
  bottom: number;

  /** Passable for everyone / passable for enemies (built doors block them). */
  passAll = new Uint8Array(N);
  passE = new Uint8Array(N);
  /** Flow fields: steps to the rig, to loose ore, to a device, to a bot. */
  rigDist = new Int16Array(N);
  rigAll = new Int16Array(N);
  oreDist = new Int16Array(N);
  devDist = new Int16Array(N);
  botDist = new Int16Array(N);
  private tmpDist = new Int16Array(N);
  private queue = new Int16Array(N);
  dirtyTiles = true;
  dirtyOre = true;
  dirtyDev = true;
  dirtyBots = true;

  hull: number;
  hullMax: number;
  /** Hold value in hundredths of an ore unit. */
  holdCenti = 0;
  holdCount = [0, 0, 0, 0];
  amber = 0;
  /** Tremor in hundredths. */
  tremor = 0;
  thresholdIdx = 0;
  powerSpent = 0;
  windowLeft: number;
  liftoff = -1;
  recalled = false;
  scanCd = 0;
  gunCd = 0;

  phase: 'play' | 'pick' | 'over' = 'play';
  result: '' | 'lifted' | 'ejected' | 'stranded' = '';
  banked = 0;
  offer: string[] = [];
  pendingOffers = 0;
  owned: string[] = [];
  mods: Mods = defaultMods();

  enemies: Enemy[] = [];
  devices: Device[] = [];
  deviceAt = new Int16Array(N).fill(-1);
  bots: Bot[] = [];
  nests: Nest[];
  breaches: Breach[] = [];
  wavesWoken = 0;
  nextId = 1;

  /** Things that happened, for drawing and sound. Drained by the client. */
  events: SimEvent[] = [];
  emit = true;
  log: LogEntry[] = [];
  /** Bumps whenever the terrain needs redrawing. */
  gfx = 0;
  stats = { dug: 0, kills: 0, waves: 0, oreDropped: 0 };

  constructor(cfg: RunConfig) {
    this.cfg = cfg;
    this.asteroid = asteroidDef(cfg.asteroid);
    this.rig = rigDef(cfg.rig);
    const rock = generate(cfg.seed, this.asteroid);
    this.rng = new Rng(mixSeed(cfg.seed, 0x5eed));
    this.tiles = rock.tiles;
    this.entrance = rock.entrance;
    this.top = rock.top;
    this.bottom = rock.bottom;
    this.nestAt = new Int8Array(N).fill(-1);
    this.revealed = new Uint8Array(N);
    this.loose = new Uint8Array(N);
    this.planned = new Uint16Array(N);
    this.nests = rock.nests.map((n, id) => {
      for (const t of n.tiles) this.nestAt[t] = id;
      return { id, tiles: n.tiles, center: n.center, depth: n.depth, core: n.core, state: NEST.DORMANT, breached: false, queue: [], spawnCd: 0, alive: 0 };
    });
    this.hull = this.hullMax = this.rig.hull;
    this.windowLeft = this.mods.windowTicks;
    for (let i = 0; i < this.rig.drillBots; i++) this.bots.push(this.makeBot(true));
    for (let i = 0; i < this.rig.haulers; i++) this.bots.push(this.makeBot(false));
    this.reveal(this.entrance, 6);
    this.rebuild();
  }

  // ---------------------------------------------------------------- queries

  get drill(): Bot {
    return this.bots[0];
  }

  powerTotal(): number {
    return this.rig.power + this.mods.power - this.powerSpent;
  }

  powerUsed(): number {
    let p = 0;
    for (const d of this.devices) p += d.def.power;
    return p;
  }

  holdValue(): number {
    return (this.holdCenti / 100) | 0;
  }

  /** True while any nest is awake or digging its way out. */
  waveActive(): boolean {
    for (const n of this.nests) if (n.state === NEST.STIRRING || n.state === NEST.AWAKE) return true;
    return false;
  }

  thresholds(): number[] {
    return this.asteroid.thresholds;
  }

  isConnected(tile: number): boolean {
    return this.rigAll[tile] < INF;
  }

  /** Whole-tile position of a mover in sub-tile units. */
  posX(m: Mover): number {
    return xOf(m.tile) * UNIT + (m.next >= 0 ? (xOf(m.next) - xOf(m.tile)) * m.prog : 0);
  }

  posY(m: Mover): number {
    return yOf(m.tile) * UNIT + (m.next >= 0 ? (yOf(m.next) - yOf(m.tile)) * m.prog : 0);
  }

  /** Why a device cannot be placed on a tile, or null if it can. */
  placeError(tile: number, devId: string): string | null {
    const def = deviceDef(devId);
    if (this.phase !== 'play') return 'Not now';
    if (tile < 0 || tile >= N || this.tiles[tile] !== T.OPEN) return 'Needs an open tunnel';
    if (!this.isConnected(tile)) return 'Not connected to the rig';
    if (this.deviceAt[tile] >= 0) return 'Tile already has a device';
    if (this.nestAt[tile] >= 0) return 'Not inside a nest';
    const fromRig = Math.abs(xOf(tile) - xOf(this.entrance)) + Math.abs(yOf(tile) - yOf(this.entrance));
    if (fromRig === 0 || ((def.kind === 'door' || def.kind === 'charge') && fromRig < 2)) return 'Too close to the rig';
    if (this.powerUsed() + def.power > this.powerTotal()) return 'Not enough power';
    return null;
  }

  // --------------------------------------------------------------- commands

  /** Logs a command at the current tick and executes it. */
  apply(c: Cmd): void {
    if (this.phase === 'over') return;
    this.log.push({ t: this.tick, c });
    this.exec(c);
  }

  private exec(c: Cmd): void {
    if (this.phase === 'pick') {
      if (c.k === 'pick') this.pick(c.i, !!c.again);
      else if (c.k === 'reroll') {
        if (this.amber >= 1) {
          this.amber -= 1;
          this.offer = this.rollOffer();
        }
      } else if (c.k === 'skip') this.closeOffer();
      return;
    }
    if (this.phase !== 'play') return;
    switch (c.k) {
      case 'plan': {
        const stroke = (this.strokeSeq = (this.strokeSeq % 65000) + 1);
        for (const tile of c.tiles) {
          if (!Number.isInteger(tile) || tile < 0 || tile >= N) continue;
          if (this.planned[tile] || !isSolidDiggable(this.tiles[tile])) continue;
          this.planned[tile] = stroke;
          this.plan.push(tile);
        }
        this.recalled = false;
        break;
      }
      case 'cancel': {
        const stroke = this.planned[c.tile];
        if (!stroke) break;
        const from = this.plan.indexOf(c.tile);
        const keep: number[] = [];
        for (let i = 0; i < this.plan.length; i++) {
          const t = this.plan[i];
          if (i >= from && this.planned[t] === stroke) this.planned[t] = 0;
          else keep.push(t);
        }
        this.plan = keep;
        break;
      }
      case 'place': {
        if (this.placeError(c.tile, c.dev)) break;
        const def = deviceDef(c.dev);
        const hpMax = def.kind === 'door' ? ((def.health * this.mods.doorHpPct) / 100) | 0 : def.health;
        let build = ((def.buildTicks * this.mods.buildPct) / 100) | 0;
        if (def.kind === 'charge') build = Math.max(1, build);
        this.devices.push({
          id: this.nextId++, def, tile: c.tile, hp: hpMax, hpMax, build, cd: 0,
          lanes: [0, 0, 0, 0], aimX: 0, aimY: 0, fired: -99,
        });
        this.devicesChanged();
        break;
      }
      case 'remove': {
        const at = this.deviceAt[c.tile];
        if (at < 0) break;
        this.devices.splice(at, 1);
        this.devicesChanged();
        break;
      }
      case 'scan': {
        if (this.scanCd > 0) break;
        const center = this.drill.alive ? this.drill.tile : this.entrance;
        const radius = ((SCAN_RADIUS * this.mods.scanRadiusPct) / 100) | 0;
        this.reveal(center, radius);
        this.scanCd = ((SCAN_TICKS * this.mods.scanCdPct) / 100) | 0;
        this.ev({ e: 'scan', tile: center, radius });
        break;
      }
      case 'recall': {
        this.recalled = !this.recalled;
        const d = this.drill;
        d.dig = -1;
        d.path = [];
        break;
      }
      case 'liftoff': {
        if (this.liftoff < 0) {
          this.liftoff = this.mods.liftTicks;
          this.ev({ e: 'liftoff' });
        }
        break;
      }
      default:
        break;
    }
  }

  // ------------------------------------------------------------------- tick

  tickOnce(): void {
    if (this.phase !== 'play') return;
    if (!this.emit) this.events.length = 0;
    this.rebuild();

    if (this.scanCd > 0) this.scanCd--;
    this.updateBreaches();
    this.updateNests();
    for (const b of this.bots) this.updateBot(b);
    for (const e of this.enemies) this.updateEnemy(e);
    this.updateDevices();
    this.updateGun();
    this.sweepDead();
    if (this.tick % TPS === 0) this.rescueStranded();
    this.checkThresholds();

    this.tick++;
    if (this.hull <= 0) return this.end('ejected');
    if (this.liftoff >= 0 && --this.liftoff <= 0) return this.end('lifted');
    if (--this.windowLeft <= 0 && this.liftoff < 0) return this.end('stranded');
    if (this.pendingOffers > 0 && this.phase === 'play') this.openOffer();
  }

  private end(result: 'lifted' | 'ejected' | 'stranded'): void {
    this.phase = 'over';
    this.result = result;
    const value = this.holdValue();
    this.banked = result === 'lifted' ? value : ((value * this.mods.ejectKeepPct) / 100) | 0;
    this.ev({ e: 'over', result });
  }

  private ev(e: SimEvent): void {
    if (this.emit) this.events.push(e);
  }

  // ------------------------------------------------------------ flow fields

  private rebuild(): void {
    if (this.dirtyTiles) {
      for (let i = 0; i < N; i++) {
        const open = this.tiles[i] === T.OPEN ? 1 : 0;
        this.passAll[i] = open;
        this.passE[i] = open && !this.doorBlocks(i) ? 1 : 0;
      }
      bfs(this.rigDist, this.passE, [this.entrance], this.queue);
      bfs(this.rigAll, this.passAll, [this.entrance], this.queue);
      // Anything joined to the network is visible, such as a cavern just reached.
      for (let i = 0; i < N; i++) {
        if (this.rigAll[i] < INF && !this.revealed[i]) {
          this.revealed[i] = 1;
          this.gfx++;
        }
      }
      this.computeLanes();
      this.dirtyTiles = false;
      this.dirtyOre = this.dirtyDev = this.dirtyBots = true;
    }
    if (this.dirtyOre) {
      const src: number[] = [];
      if (this.looseCount > 0) for (let i = 0; i < N; i++) if (this.loose[i] && this.passE[i]) src.push(i);
      bfs(this.oreDist, this.passE, src, this.queue);
      this.dirtyOre = false;
    }
    if (this.dirtyDev) {
      const src: number[] = [];
      for (const d of this.devices) if (d.build === 0) src.push(d.tile);
      bfs(this.devDist, this.passE, src, this.queue);
      this.dirtyDev = false;
    }
    if (this.dirtyBots) {
      const src: number[] = [];
      for (const b of this.bots) if (b.alive && this.passE[b.tile]) src.push(b.tile);
      bfs(this.botDist, this.passE, src, this.queue);
      this.dirtyBots = false;
    }
  }

  private doorBlocks(tile: number): boolean {
    const at = this.deviceAt[tile];
    return at >= 0 && this.devices[at].def.kind === 'door' && this.devices[at].build === 0;
  }

  private devicesChanged(): void {
    this.deviceAt.fill(-1);
    for (let i = 0; i < this.devices.length; i++) this.deviceAt[this.devices[i].tile] = i;
    this.dirtyTiles = true;
  }

  /** Each sentry stores the straight runs it can see. */
  private computeLanes(): void {
    for (const dev of this.devices) {
      if (dev.def.kind !== 'lane') continue;
      const range = dev.def.range + this.mods.sentryRange;
      for (let d = 0; d < 4; d++) {
        let count = 0;
        let at = dev.tile;
        while (count < range) {
          at = nb(at, d);
          if (at < 0 || !this.passE[at]) break;
          count++;
        }
        dev.lanes[d] = count;
      }
    }
  }

  /** The neighbor one step closer in a field, or -1. `salt` varies tie-breaks. */
  private downhill(dist: Int16Array, tile: number, salt: number): number {
    let best = -1;
    let bd = dist[tile];
    for (let k = 0; k < 4; k++) {
      const n = nb(tile, (k + salt) & 3);
      if (n >= 0 && dist[n] < bd && this.tiles[n] === T.OPEN) {
        bd = dist[n];
        best = n;
      }
    }
    return best;
  }

  private reveal(center: number, radius: number): void {
    const cx = xOf(center);
    const cy = yOf(center);
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        if (dx * dx + dy * dy > radius * radius + radius) continue;
        const x = cx + dx;
        const y = cy + dy;
        if (x < 0 || y < 0 || x >= W || y * W >= N) continue;
        this.revealed[y * W + x] = 1;
      }
    }
    this.gfx++;
  }

  // ----------------------------------------------------------------- tiles

  private openTile(i: number, byDrill: boolean): void {
    const was = this.tiles[i];
    this.tiles[i] = T.OPEN;
    if (this.planned[i]) {
      this.planned[i] = 0;
      this.plan.splice(this.plan.indexOf(i), 1);
    }
    this.dirtyTiles = true;
    const ore = oreOfTile(was);
    if (ore) {
      this.loose[i] = ore;
      this.looseCount++;
      this.dirtyOre = true;
      this.stats.oreDropped += ORE_VALUE[ore];
      this.ev({ e: 'ore', tile: i, kind: ore });
    }
    this.reveal(i, 1);
    if (byDrill) {
      this.stats.dug++;
      this.tremor += ((was === T.HARD ? 200 : 100) * this.mods.tremorPct) / 100 | 0;
      if (was === T.AMBER) {
        const nest = this.nests[this.nestAt[i]];
        const amount = (((2 + nest.depth) * this.mods.amberPct) / 100) | 0;
        this.amber += amount;
        this.ev({ e: 'amber', tile: i, amount });
      }
      this.ev({ e: 'dig', tile: i, was });
      // Touching a sleeping nest wakes it at once, and angrier.
      for (let d = 0; d < 4; d++) {
        const n = nb(i, d);
        if (n >= 0 && this.tiles[n] === T.NEST) {
          const nest = this.nests[this.nestAt[n]];
          if (nest.state === NEST.DORMANT) this.wake(nest, true);
        }
      }
    } else {
      this.ev({ e: 'breach', tile: i });
    }
    if (was === T.GAS) this.burst(i);
  }

  private burst(tile: number): void {
    const x = xOf(tile);
    const y = yOf(tile);
    const near = (t: number): boolean => {
      const dx = xOf(t) - x;
      const dy = yOf(t) - y;
      return dx * dx + dy * dy <= 5;
    };
    for (const e of this.enemies) if (near(e.tile)) e.hp -= GAS_DAMAGE;
    for (const b of this.bots) if (b.alive && near(b.tile)) b.hp -= GAS_DAMAGE;
    for (const d of this.devices) if (near(d.tile)) d.hp -= GAS_DAMAGE;
    this.ev({ e: 'gas', tile });
  }

  /** A seismic charge turns open tunnel back into rock. */
  private collapse(dev: Device): void {
    const out: number[] = [];
    const seen = new Set<number>([dev.tile]);
    const frontier = [dev.tile];
    const safe = (t: number): boolean =>
      this.nestAt[t] < 0 && Math.abs(xOf(t) - xOf(this.entrance)) + Math.abs(yOf(t) - yOf(this.entrance)) >= 2;
    for (let q = 0; q < frontier.length && out.length < dev.def.collapse; q++) {
      const t = frontier[q];
      if (safe(t)) out.push(t);
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n >= 0 && this.tiles[n] === T.OPEN && !seen.has(n)) {
          seen.add(n);
          frontier.push(n);
        }
      }
    }
    const gone = new Set(out);
    for (const t of out) {
      this.tiles[t] = T.ROCK;
      if (this.loose[t]) {
        this.loose[t] = 0;
        this.looseCount--;
        this.dirtyOre = true;
      }
    }
    this.devices = this.devices.filter((d) => d === dev || !gone.has(d.tile));
    // Anything caught in the collapse is shoved to the nearest open tile.
    const shove = (m: Mover): void => {
      if (!gone.has(m.tile) && !(m.next >= 0 && gone.has(m.next))) return;
      m.next = -1;
      m.prog = 0;
      if (gone.has(m.tile)) m.tile = this.nearestOpen(m.tile);
    };
    for (const e of this.enemies) shove(e);
    for (const b of this.bots) {
      shove(b);
      b.path = [];
      b.dig = -1;
    }
    this.tremor += out.length * 100;
    this.powerSpent += dev.def.power;
    this.gfx++;
    this.ev({ e: 'collapse', tiles: out });
  }

  private nearestOpen(from: number): number {
    const seen = new Uint8Array(N);
    const q = [from];
    seen[from] = 1;
    for (let h = 0; h < q.length; h++) {
      const t = q[h];
      if (this.tiles[t] === T.OPEN) return t;
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n >= 0 && !seen[n]) {
          seen[n] = 1;
          q.push(n);
        }
      }
    }
    return this.entrance;
  }

  // ----------------------------------------------------------------- nests

  private addTremorCheck(): void {
    const marks = this.thresholds();
    while (this.thresholdIdx < marks.length && this.tremor >= marks[this.thresholdIdx] * 100) {
      this.thresholdIdx++;
      this.wakeNearest();
    }
  }

  private checkThresholds(): void {
    this.addTremorCheck();
  }

  /** The dormant nest that the next threshold will wake, or null. */
  nextToWake(): Nest | null {
    const from = this.drill.alive ? this.drill.tile : this.entrance;
    let best: Nest | null = null;
    let bestD = 1 << 30;
    for (const n of this.nests) {
      if (n.state !== NEST.DORMANT) continue;
      // The core sleeps until every other nest has woken.
      const d = Math.abs(xOf(n.center) - xOf(from)) + Math.abs(yOf(n.center) - yOf(from)) + (n.core ? 10000 : 0);
      if (d < bestD) {
        bestD = d;
        best = n;
      }
    }
    return best;
  }

  private wakeNearest(): void {
    const nest = this.nextToWake();
    if (nest) this.wake(nest, false);
  }

  private wake(nest: Nest, breached: boolean): void {
    nest.state = NEST.STIRRING;
    nest.breached = breached;
    for (const t of nest.tiles) this.tiles[t] = T.OPEN;
    this.reveal(nest.center, 2);
    nest.queue = this.composeWave(nest);
    this.wavesWoken++;
    this.dirtyTiles = true;
    this.ev({ e: 'wake', nest: nest.id, breached });
  }

  /** Spends a strength budget on enemies the nest's depth allows. */
  private composeWave(nest: Nest): string[] {
    let budget = WAVE_BASE + nest.depth * WAVE_PER_DEPTH + this.wavesWoken * WAVE_PER_WAVE;
    if (nest.core) budget += WAVE_CORE_BONUS;
    if (nest.breached) budget = ((budget * 150) / 100) | 0;
    const pool = ENEMIES.filter((e) => !e.boss && e.cost > 0 && e.firstDepth <= nest.depth);
    const out: string[] = [];
    if (nest.core) out.push('matriarch');
    let misses = 0;
    while (budget > 0 && misses < 8) {
      const def = pool[this.rng.int(pool.length)];
      if (def.cost > budget + 1) {
        misses++;
        continue;
      }
      budget -= def.cost;
      for (let g = 0; g < def.group; g++) out.push(def.id);
    }
    if (!out.length) out.push('crawler');
    return out;
  }

  private updateNests(): void {
    for (const nest of this.nests) {
      if (nest.state === NEST.STIRRING) {
        if (this.dirtyTiles) continue;
        if (this.rigAll[nest.center] < INF) {
          nest.state = NEST.AWAKE;
          nest.spawnCd = secs(1);
          this.ev({ e: 'connect', nest: nest.id });
        } else if (!this.breaches.some((b) => b.nest === nest.id)) {
          this.startBreach(nest.center, nest.id);
        }
      } else if (nest.state === NEST.AWAKE) {
        if (nest.queue.length) {
          if (--nest.spawnCd <= 0) {
            const id = nest.queue.shift() as string;
            const def = enemyDef(id);
            this.spawn(def, nest.tiles[this.rng.int(nest.tiles.length)], nest.id);
            nest.spawnCd = def.group > 1 ? 5 : 15;
          }
        } else if (nest.alive <= 0) {
          this.clearNest(nest);
        }
      }
    }
  }

  private clearNest(nest: Nest): void {
    nest.state = NEST.CLEARED;
    // The chamber can now be mined for amber.
    this.tiles[nest.center] = T.AMBER;
    for (const b of this.bots) if (b.tile === nest.center) b.tile = this.nearestOpen(b.tile);
    for (const e of this.enemies) if (e.tile === nest.center) e.tile = this.nearestOpen(e.tile);
    this.dirtyTiles = true;
    this.gfx++;
    this.stats.waves++;
    this.pendingOffers++;
    if (this.mods.repairPct) this.hull = Math.min(this.hullMax, this.hull + (((this.hullMax * this.mods.repairPct) / 100) | 0));
    this.ev({ e: 'cleared', nest: nest.id });
  }

  private spawn(def: EnemyDef, tile: number, nest: number): void {
    this.enemies.push({
      id: this.nextId++, def, hp: def.health, tile, next: -1, prog: 0, dir: 0,
      cd: def.attackTicks, nest, spawnCd: def.spawner ? def.spawner.everyTicks : 0, slowed: false, acted: -99,
    });
    if (nest >= 0) this.nests[nest].alive++;
    this.ev({ e: 'spawn', tile, def: def.id });
  }

  // --------------------------------------------------------------- breaches

  /**
   * Sleepers move only through open tiles. A nest woken by tremor has no
   * tunnel yet, so the brood digs one: the cheapest route from the chamber to
   * the player's network. Where it comes out depends on where the player dug.
   */
  private startBreach(from: number, nest: number): void {
    const path = this.breachPath(from);
    if (path.length) this.breaches.push({ path, at: 0, prog: 0, nest });
  }

  /** The planned route of a breach, for drawing. */
  private breachPath(from: number): number[] {
    const dist = new Int32Array(N).fill(1 << 30);
    const parent = new Int16Array(N).fill(-1);
    const q = [from];
    dist[from] = 0;
    for (let h = 0; h < q.length; h++) {
      const t = q[h];
      if (this.rigAll[t] < INF) continue; // Reached the network; no need to go on.
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n < 0) continue;
        const cost = BREACH_COST[this.tiles[n]];
        if (!cost) continue;
        if (dist[t] + cost < dist[n]) {
          dist[n] = dist[t] + cost;
          parent[n] = t;
          q.push(n);
        }
      }
    }
    let goal = -1;
    for (let i = 0; i < N; i++) {
      if (this.rigAll[i] < INF && dist[i] < (goal < 0 ? 1 << 30 : dist[goal])) goal = i;
    }
    if (goal < 0) return [];
    const path: number[] = [];
    for (let t = parent[goal]; t >= 0 && t !== from; t = parent[t]) path.push(t);
    return path.reverse();
  }

  private updateBreaches(): void {
    if (!this.breaches.length) return;
    for (const b of this.breaches) {
      while (b.at < b.path.length && this.tiles[b.path[b.at]] === T.OPEN) b.at++;
      if (b.at >= b.path.length) continue;
      const tile = b.path[b.at];
      const need = BREACH_TICKS[this.tiles[tile]] ?? 12;
      if (++b.prog >= need) {
        b.prog = 0;
        b.at++;
        if (this.tiles[tile] !== T.VOID && this.tiles[tile] !== T.NEST) this.openTile(tile, false);
      }
    }
    this.breaches = this.breaches.filter((b) => b.at < b.path.length);
  }

  /** If a collapse cut sleepers off from the rig, they dig a way back. */
  private rescueStranded(): void {
    if (this.dirtyTiles || this.breaches.some((b) => b.nest < 0)) return;
    for (const e of this.enemies) {
      if (this.rigAll[e.tile] >= INF) {
        this.startBreach(e.tile, -1);
        return;
      }
    }
  }

  // ------------------------------------------------------------------- bots

  private makeBot(drill: boolean): Bot {
    const base = drill ? this.rig.drill.health : this.rig.hauler.health;
    const pct = drill ? this.mods.drillHpPct : this.mods.haulHpPct;
    const hpMax = ((base * pct) / 100) | 0;
    return {
      id: this.nextId++, drill, tile: this.entrance, next: -1, prog: 0, dir: 2,
      hp: hpMax, hpMax, alive: true, respawn: 0, path: [], wait: 0,
      dig: -1, digProg: 0, digNeed: 0, load: [], home: false,
    };
  }

  private loseBot(b: Bot): void {
    b.alive = false;
    b.respawn = this.mods.respawnTicks;
    b.load = [];
    b.path = [];
    b.dig = -1;
    b.next = -1;
    b.prog = 0;
    this.dirtyBots = true;
    this.ev({ e: 'botlost', tile: b.tile, drill: b.drill });
  }

  /** Advances a mover along its current step. Returns true on arrival. */
  private step(m: Mover, speed: number): boolean {
    if (m.next < 0) return false;
    if (this.tiles[m.next] !== T.OPEN) {
      m.next = -1;
      m.prog = 0;
      return false;
    }
    m.prog += speed;
    if (m.prog < UNIT) return false;
    m.prog -= UNIT;
    m.tile = m.next;
    m.next = -1;
    return true;
  }

  private setNext(m: Mover, n: number): void {
    m.next = n;
    const dx = xOf(n) - xOf(m.tile);
    const dy = yOf(n) - yOf(m.tile);
    m.dir = dy < 0 ? 0 : dx > 0 ? 1 : dy > 0 ? 2 : 3;
  }

  private updateBot(b: Bot): void {
    if (!b.alive) {
      if (--b.respawn <= 0) {
        b.alive = true;
        b.hp = b.hpMax;
        b.tile = this.entrance;
        b.home = false;
        this.dirtyBots = true;
      }
      return;
    }
    if (b.hp <= 0) return this.loseBot(b);
    // Cut off from the rig by a collapse: written off and replaced.
    if (!this.dirtyTiles && b.next < 0 && this.rigAll[b.tile] >= INF) return this.loseBot(b);
    if (b.wait > 0) b.wait--;
    const before = b.tile;
    if (b.drill) this.updateDrill(b);
    else this.updateHauler(b);
    if (b.tile !== before) this.dirtyBots = true;
  }

  private updateDrill(b: Bot): void {
    const speed = this.rig.drill.speedU;
    if (this.recalled) {
      if (b.next < 0 && b.tile !== this.entrance) {
        const n = this.downhill(this.rigAll, b.tile, 0);
        if (n >= 0) this.setNext(b, n);
      }
      if (b.next < 0) b.prog = 0;
      this.step(b, speed);
      return;
    }
    if (b.dig >= 0) {
      const adjacent = Math.abs(xOf(b.dig) - xOf(b.tile)) + Math.abs(yOf(b.dig) - yOf(b.tile)) === 1;
      if (!this.planned[b.dig] || !isSolidDiggable(this.tiles[b.dig]) || !adjacent) {
        b.dig = -1;
      } else {
        b.digProg += this.mods.digPct;
        if (b.digProg >= b.digNeed) {
          const tile = b.dig;
          b.dig = -1;
          this.openTile(tile, true);
        }
        return;
      }
    }
    if (b.next >= 0) {
      if (!this.step(b, speed)) return;
    }
    if (b.path.length) {
      const n = b.path.shift() as number;
      const adjacent = Math.abs(xOf(n) - xOf(b.tile)) + Math.abs(yOf(n) - yOf(b.tile)) === 1;
      if (adjacent && this.tiles[n] === T.OPEN) {
        this.setNext(b, n);
        return;
      }
      b.path = [];
    }
    b.prog = 0;
    if (this.plan.length && b.wait === 0) this.assignDig(b);
  }

  /** Picks the first planned tile the drill can reach and heads for it. */
  private assignDig(b: Bot): void {
    bfs(this.tmpDist, this.passAll, [b.tile], this.queue);
    for (let p = 0; p < this.plan.length; p++) {
      const tile = this.plan[p];
      if (!isSolidDiggable(this.tiles[tile])) {
        // Opened by something else, or no longer diggable.
        this.planned[tile] = 0;
        this.plan.splice(p--, 1);
        continue;
      }
      let stand = -1;
      for (let d = 0; d < 4; d++) {
        const n = nb(tile, d);
        if (n >= 0 && this.tmpDist[n] < INF && (stand < 0 || this.tmpDist[n] < this.tmpDist[stand])) stand = n;
      }
      if (stand < 0) continue;
      if (stand === b.tile) {
        b.dig = tile;
        b.digProg = 0;
        const t = this.tiles[tile];
        b.digNeed = (t === T.HARD ? this.mods.hardTicks : DIG_TICKS[t]) * 100;
        this.setNext(b, tile);
        b.next = -1;
      } else {
        b.path = this.pathBack(stand, b.tile);
      }
      return;
    }
    b.wait = 10;
  }

  /** Walks tmpDist from `to` back to `from` and returns the forward path. */
  private pathBack(to: number, from: number): number[] {
    const path: number[] = [];
    let t = to;
    while (t !== from && path.length < N) {
      path.push(t);
      const n = this.downhill(this.tmpDist, t, 0);
      if (n < 0) return [];
      t = n;
    }
    return path.reverse();
  }

  private updateHauler(b: Bot): void {
    const speed = ((this.rig.hauler.speedU * this.mods.haulSpeedPct) / 100) | 0;
    if (b.next >= 0) {
      if (!this.step(b, speed)) return;
    }
    const cap = ((this.rig.hauler.capacity * this.mods.haulCapPct) / 100) | 0;
    if (this.loose[b.tile] && b.load.length < cap) {
      const kind = this.loose[b.tile];
      b.load.push(kind);
      this.loose[b.tile] = 0;
      this.looseCount--;
      this.dirtyOre = true;
      this.ev({ e: 'pickup', tile: b.tile, kind });
    }
    if (b.tile === this.entrance) {
      for (const kind of b.load) {
        this.holdCount[kind]++;
        this.holdCenti += ORE_VALUE[kind] * (kind > 1 ? 100 + this.mods.rarePct : 100);
        this.ev({ e: 'bank', kind });
      }
      b.load = [];
      b.home = false;
    }
    if (b.load.length >= cap) b.home = true;
    if (!b.home && b.path.length) {
      const n = b.path.shift() as number;
      const adjacent = Math.abs(xOf(n) - xOf(b.tile)) + Math.abs(yOf(n) - yOf(b.tile)) === 1;
      const target = b.path.length ? b.path[b.path.length - 1] : n;
      if (adjacent && this.tiles[n] === T.OPEN && this.loose[target]) {
        this.setNext(b, n);
        return;
      }
      b.path = [];
    }
    if (!b.home && b.wait === 0) {
      b.path = this.findOre(b);
      if (b.path.length) {
        this.setNext(b, b.path.shift() as number);
        return;
      }
      b.home = true;
      b.wait = 15;
    }
    if (b.home) {
      if (b.tile === this.entrance) {
        b.home = false;
        b.prog = 0;
        return;
      }
      const n = this.downhill(this.rigAll, b.tile, 0);
      if (n >= 0) {
        this.setNext(b, n);
        return;
      }
    }
    b.prog = 0;
  }

  /** Path to the nearest loose ore no other hauler is already fetching. */
  private findOre(b: Bot): number[] {
    if (this.looseCount <= 0) return [];
    bfs(this.tmpDist, this.passAll, [b.tile], this.queue);
    let best = -1;
    for (let i = 0; i < N; i++) {
      if (!this.loose[i] || this.tmpDist[i] >= INF) continue;
      if (best >= 0 && this.tmpDist[i] >= this.tmpDist[best]) continue;
      let claimed = false;
      for (const o of this.bots) if (o !== b && !o.drill && o.alive && o.path.length && o.path[o.path.length - 1] === i) claimed = true;
      if (!claimed) best = i;
    }
    return best < 0 || best === b.tile ? [] : this.pathBack(best, b.tile);
  }

  // ---------------------------------------------------------------- enemies

  private damageEnemy(e: Enemy, amount: number, fromTile: number): void {
    if (e.def.frontArmor) {
      const sx = xOf(fromTile) - xOf(e.tile);
      const sy = yOf(fromTile) - yOf(e.tile);
      if (DX[e.dir] * sx + DY[e.dir] * sy > 0) amount = Math.max(1, ((amount * (100 - e.def.frontArmor)) / 100) | 0);
    }
    e.hp -= amount;
  }

  private updateEnemy(e: Enemy): void {
    if (e.hp <= 0) return;
    const def = e.def;
    if (def.spawner && --e.spawnCd <= 0) {
      e.spawnCd = def.spawner.everyTicks;
      this.spawn(enemyDef(def.spawner.spawn), e.tile, e.nest);
    }
    if (def.tremorPerSecond && this.tick % TPS === 0) this.tremor += def.tremorPerSecond * 100;
    if (e.cd > 0) e.cd--;

    let speed = def.speedU;
    e.slowed = false;
    for (const d of this.devices) {
      if (d.def.kind !== 'slow' || d.build > 0) continue;
      const dx = xOf(d.tile) - xOf(e.tile);
      const dy = yOf(d.tile) - yOf(e.tile);
      if (dx * dx + dy * dy <= d.def.range * d.def.range + d.def.range) {
        const pct = this.mods.foamSlowPct || d.def.slowPercent;
        speed = ((speed * (100 - pct)) / 100) | 0;
        e.slowed = true;
        break;
      }
    }

    if (e.next >= 0) {
      if (this.doorBlocks(e.next)) {
        e.next = -1;
        e.prog = 0;
      } else if (!this.step(e, speed)) return;
    }

    // Standing on a tile: act on the target if it is in reach, else move on.
    const t = e.tile;
    let field = this.rigDist;
    if (def.target === 'ore' && this.oreDist[t] < INF) field = this.oreDist;
    else if (def.target === 'device' && this.devDist[t] < INF) field = this.devDist;
    else if (def.target === 'bots' && this.botDist[t] < INF) field = this.botDist;
    else if (this.rigDist[t] >= INF) field = this.rigAll; // Only a door stands in the way.

    const d = field[t];
    if (field === this.oreDist && d === 0) {
      if (e.cd === 0 && this.loose[t]) {
        this.loose[t] = 0;
        this.looseCount--;
        this.dirtyOre = true;
        e.hp = Math.min(def.health, e.hp + def.healPerOre);
        e.cd = def.attackTicks;
        e.acted = this.tick;
        this.ev({ e: 'eat', tile: t });
      }
      e.prog = 0;
      return;
    }
    if (field === this.devDist && d <= Math.max(1, def.range)) {
      if (e.cd === 0) this.hitDevice(e, this.sourceOf(this.devDist, t));
      e.prog = 0;
      return;
    }
    if (field === this.botDist && d <= 1) {
      if (e.cd === 0) {
        const at = d === 0 ? t : this.downhill(this.botDist, t, 0);
        for (const b of this.bots) {
          if (b.alive && b.tile === at) {
            b.hp -= def.damage;
            e.cd = def.attackTicks;
            e.acted = this.tick;
            break;
          }
        }
      }
      e.prog = 0;
      return;
    }
    if ((field === this.rigDist || field === this.rigAll) && d === 0) {
      if (e.cd === 0) {
        this.hull -= def.damage;
        e.cd = def.attackTicks;
        e.acted = this.tick;
        this.ev({ e: 'hull', amount: def.damage });
      }
      e.prog = 0;
      return;
    }
    const n = this.downhill(field, t, e.id);
    if (n < 0) {
      e.prog = 0;
      return;
    }
    if (this.doorBlocks(n)) {
      if (e.cd === 0) this.hitDevice(e, n);
      e.prog = 0;
      return;
    }
    this.setNext(e, n);
  }

  /** Follows a field downhill to the source tile it leads to. */
  private sourceOf(dist: Int16Array, tile: number): number {
    let t = tile;
    while (dist[t] > 0) {
      let best = -1;
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n >= 0 && dist[n] < dist[t] && (best < 0 || dist[n] < dist[best])) best = n;
      }
      if (best < 0) break;
      t = best;
    }
    return t;
  }

  private hitDevice(e: Enemy, tile: number): void {
    const at = this.deviceAt[tile];
    e.cd = e.def.attackTicks;
    if (at < 0) return;
    e.acted = this.tick;
    this.devices[at].hp -= e.def.damage;
    if (e.def.range > 1) this.ev({ e: 'spit', x: this.posX(e), y: this.posY(e), to: tile });
  }

  private sweepDead(): void {
    let died = false;
    for (let i = 0; i < this.enemies.length; i++) {
      const e = this.enemies[i];
      if (e.hp > 0) continue;
      died = true;
      this.stats.kills++;
      if (e.nest >= 0) this.nests[e.nest].alive--;
      this.ev({ e: 'die', x: this.posX(e), y: this.posY(e), def: e.def.id });
      if (e.def.onDeath) {
        const child = enemyDef(e.def.onDeath.spawn);
        for (let c = 0; c < e.def.onDeath.count; c++) this.spawn(child, e.tile, e.nest);
      }
    }
    if (died) this.enemies = this.enemies.filter((e) => e.hp > 0);

    let lost = false;
    for (const d of this.devices) {
      if (d.hp <= 0) {
        lost = true;
        this.ev({ e: 'devlost', tile: d.tile });
      }
    }
    if (lost) {
      this.devices = this.devices.filter((d) => d.hp > 0);
      this.devicesChanged();
    }
  }

  // ---------------------------------------------------------------- devices

  private updateDevices(): void {
    let changed = false;
    for (const dev of this.devices) {
      const def = dev.def;
      if (dev.build > 0) {
        if (--dev.build === 0) {
          changed = true;
          this.ev({ e: 'built', tile: dev.tile, def: def.id });
          if (def.kind === 'charge') {
            this.collapse(dev);
            dev.hp = -999; // Spent.
          }
        }
        continue;
      }
      if (dev.cd > 0) {
        dev.cd--;
        continue;
      }
      if (def.kind === 'lane') {
        const target = this.laneTarget(dev);
        if (target) {
          // Fast sleepers outrun a sentry lane: some shots land behind them.
          const miss = target.def.evadeLane > 0 && this.rng.chance(target.def.evadeLane);
          if (!miss) this.damageEnemy(target, ((def.damage * this.mods.damagePct) / 100) | 0, dev.tile);
          dev.cd = def.fireTicks;
          dev.aimX = this.posX(target);
          dev.aimY = this.posY(target);
          dev.fired = this.tick;
          this.ev({ e: 'shot', from: dev.tile, x: dev.aimX, y: dev.aimY, gun: false });
        }
      } else if (def.kind === 'area') {
        const r = def.range + this.mods.coilRange;
        let hit = false;
        for (const e of this.enemies) {
          if (e.hp <= 0) continue;
          const t = this.nearTile(e);
          const dx = xOf(t) - xOf(dev.tile);
          const dy = yOf(t) - yOf(dev.tile);
          if (dx * dx + dy * dy <= r * r + r) {
            this.damageEnemy(e, ((def.damage * this.mods.damagePct) / 100) | 0, dev.tile);
            hit = true;
          }
        }
        if (hit) {
          dev.cd = def.fireTicks;
          dev.fired = this.tick;
          this.ev({ e: 'zap', tile: dev.tile, range: r });
        }
      }
    }
    if (this.devices.some((d) => d.hp === -999)) {
      this.devices = this.devices.filter((d) => d.hp !== -999);
      changed = true;
    }
    if (changed) this.devicesChanged();
  }

  /** The tile a mover is closest to. */
  private nearTile(m: Mover): number {
    return m.next >= 0 && m.prog * 2 >= UNIT ? m.next : m.tile;
  }

  /** The closest enemy standing in one of a sentry's straight lanes. */
  private laneTarget(dev: Device): Enemy | null {
    const sx = xOf(dev.tile);
    const sy = yOf(dev.tile);
    let best: Enemy | null = null;
    let bestD = 1 << 30;
    for (const e of this.enemies) {
      if (e.hp <= 0) continue;
      const t = this.nearTile(e);
      const dx = xOf(t) - sx;
      const dy = yOf(t) - sy;
      let ok = false;
      if (dx === 0) ok = dy <= 0 ? -dy <= dev.lanes[0] : dy <= dev.lanes[2];
      else if (dy === 0) ok = dx > 0 ? dx <= dev.lanes[1] : -dx <= dev.lanes[3];
      const d = Math.abs(dx) + Math.abs(dy);
      if (ok && d < bestD) {
        bestD = d;
        best = e;
      }
    }
    return best;
  }

  /** The rig's short-range gun covers its own entrance. */
  gunAimX = 0;
  gunAimY = 0;
  gunFired = -99;
  private updateGun(): void {
    const gun = this.rig.gun;
    if (gun.range <= 0) return;
    if (this.gunCd > 0) {
      this.gunCd--;
      return;
    }
    const ex = xOf(this.entrance);
    const ey = yOf(this.entrance);
    let best: Enemy | null = null;
    for (const e of this.enemies) {
      if (e.hp <= 0) continue;
      const dx = xOf(e.tile) - ex;
      const dy = yOf(e.tile) - ey;
      if (dx * dx + dy * dy > gun.range * gun.range + gun.range) continue;
      if (!best || this.rigAll[e.tile] < this.rigAll[best.tile]) best = e;
    }
    if (!best) return;
    this.damageEnemy(best, gun.damage, this.entrance);
    this.gunCd = ((gun.fireTicks * this.mods.gunCdPct) / 100) | 0;
    this.gunAimX = this.posX(best);
    this.gunAimY = this.posY(best);
    this.gunFired = this.tick;
    this.ev({ e: 'shot', from: this.entrance - W, x: this.gunAimX, y: this.gunAimY, gun: true });
  }

  // --------------------------------------------------------------- upgrades

  private rollOffer(): string[] {
    const pool: UpgradeDef[] = UPGRADES.filter(
      (u) => !this.owned.includes(u.id) && (!u.needs || this.owned.includes(u.needs)),
    );
    const out: string[] = [];
    while (out.length < 3 && pool.length) out.push(pool.splice(this.rng.int(pool.length), 1)[0].id);
    return out;
  }

  private openOffer(): void {
    this.pendingOffers--;
    this.offer = this.rollOffer();
    if (!this.offer.length) return;
    this.phase = 'pick';
    this.ev({ e: 'offer' });
  }

  private closeOffer(): void {
    this.offer = [];
    this.phase = 'play';
    if (this.pendingOffers > 0) this.openOffer();
  }

  private pick(i: number, again: boolean): void {
    const id = this.offer[i];
    if (!id) return;
    this.applyUpgrade(upgradeDef(id));
    // Amber buys a second pick from the same hand.
    if (again && this.amber >= 2 && this.offer.length > 1) {
      this.amber -= 2;
      this.offer.splice(i, 1);
      return;
    }
    this.closeOffer();
  }

  private applyUpgrade(u: UpgradeDef): void {
    const before = { ...this.mods };
    const mods = this.mods as Record<string, number>;
    for (const [k, v] of Object.entries(u.add ?? {})) mods[k] += v;
    for (const [k, v] of Object.entries(u.set ?? {})) mods[k] = v;
    this.owned.push(u.id);
    const m = this.mods;

    if (m.hullPct !== before.hullPct) {
      const max = ((this.rig.hull * m.hullPct) / 100) | 0;
      this.hull += max - this.hullMax;
      this.hullMax = max;
    }
    this.windowLeft += m.windowTicks - before.windowTicks;
    while (this.bots.length < this.rig.drillBots + this.rig.haulers + m.haulers) this.bots.push(this.makeBot(false));
    for (const b of this.bots) {
      const base = b.drill ? this.rig.drill.health : this.rig.hauler.health;
      const max = ((base * (b.drill ? m.drillHpPct : m.haulHpPct)) / 100) | 0;
      if (max !== b.hpMax) {
        b.hp += max - b.hpMax;
        b.hpMax = max;
      }
    }
    if (m.doorHpPct !== before.doorHpPct) {
      for (const d of this.devices) {
        if (d.def.kind !== 'door') continue;
        const max = ((d.def.health * m.doorHpPct) / 100) | 0;
        d.hp += max - d.hpMax;
        d.hpMax = max;
      }
    }
    this.dirtyTiles = true; // Sentry lanes may have grown.
    this.ev({ e: 'upgrade', id: u.id });
  }

  // ------------------------------------------------------------------- misc

  /** A hash of the run state. Two runs with the same log must agree on it. */
  hash(): number {
    let h = 0x811c9dc5;
    const mix = (v: number): void => {
      h = Math.imul(h ^ (v & 0xffff), 0x01000193);
      h = Math.imul(h ^ (v >>> 16), 0x01000193);
    };
    mix(this.tick); mix(this.hull); mix(this.holdCenti); mix(this.amber); mix(this.tremor);
    mix(this.rng.s); mix(this.windowLeft); mix(this.powerSpent); mix(this.plan.length);
    for (let i = 0; i < N; i++) mix(this.tiles[i] | (this.loose[i] << 4) | (this.revealed[i] << 8));
    for (const e of this.enemies) { mix(e.id); mix(e.tile); mix(e.next); mix(e.prog); mix(e.hp); }
    for (const b of this.bots) { mix(b.tile); mix(b.next); mix(b.prog); mix(b.hp); mix(b.load.length); }
    for (const d of this.devices) { mix(d.tile); mix(d.hp); mix(d.build); mix(d.cd); }
    for (const n of this.nests) { mix(n.state); mix(n.alive); mix(n.queue.length); }
    return h >>> 0;
  }
}

/**
 * Rebuilds a run from its config and command log. With no tick given the run
 * plays to its end; with one, it stops there (used to resume a saved run).
 */
export function replay(cfg: RunConfig, log: LogEntry[], untilTick = Infinity): World {
  const w = new World(cfg);
  w.emit = false;
  let i = 0;
  for (;;) {
    while (i < log.length && log[i].t === w.tick) w.apply(log[i++].c);
    if (w.phase === 'over' || w.tick >= untilTick) break;
    if (w.phase === 'pick') break; // Waiting for a pick that the log does not hold.
    w.tickOnce();
  }
  w.emit = true;
  return w;
}
