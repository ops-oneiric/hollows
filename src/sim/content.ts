// Content is data. Each enemy, device, upgrade, asteroid type and rig is an
// entry in a JSON file under /data. This module loads them and converts the
// human-friendly numbers (seconds, tiles per second) to integer sim units once.

import enemiesJson from '../../data/enemies.json' with { type: 'json' };
import devicesJson from '../../data/devices.json' with { type: 'json' };
import upgradesJson from '../../data/upgrades.json' with { type: 'json' };
import asteroidsJson from '../../data/asteroids.json' with { type: 'json' };
import rigsJson from '../../data/rigs.json' with { type: 'json' };
import { secs } from './consts.ts';

export type TargetKind = 'rig' | 'ore' | 'device' | 'bots';

export interface EnemyLook {
  body: string;
  accent: string;
  segments: number;
  size: number;
}

export interface EnemyDef {
  id: string;
  name: string;
  health: number;
  /** Sub-tile units per tick. */
  speedU: number;
  damage: number;
  attackTicks: number;
  target: TargetKind;
  range: number;
  healPerOre: number;
  frontArmor: number;
  /** Percent of sentry shots a fast enemy slips past. */
  evadeLane: number;
  tremorPerSecond: number;
  onDeath: { spawn: string; count: number } | null;
  spawner: { spawn: string; everyTicks: number } | null;
  boss: boolean;
  firstDepth: number;
  cost: number;
  group: number;
  look: EnemyLook;
}

export type DeviceKind = 'lane' | 'area' | 'door' | 'slow' | 'charge';

export interface DeviceDef {
  id: string;
  name: string;
  power: number;
  health: number;
  buildTicks: number;
  kind: DeviceKind;
  range: number;
  damage: number;
  fireTicks: number;
  slowPercent: number;
  collapse: number;
  singleUse: boolean;
  hint: string;
}

export interface UpgradeDef {
  id: string;
  family: 'drill' | 'haul' | 'defense' | 'rig' | 'relic';
  name: string;
  text: string;
  needs?: string;
  add?: Record<string, number>;
  set?: Record<string, number>;
}

export interface Palette {
  rock: string;
  rockAlt: string;
  hard: string;
  regolith: string;
  rim: string;
  tunnel: string;
  glow: string;
}

export interface AsteroidDef {
  id: string;
  name: string;
  nests: number;
  thresholds: number[];
  veins: { iron: number; cobalt: number; lumen: number };
  caverns: number;
  gasPockets: number;
  hardBias: number;
  oreValueRange: [number, number];
  palette: Palette;
}

export interface RigDef {
  id: string;
  name: string;
  hull: number;
  power: number;
  drillBots: number;
  haulers: number;
  gun: { range: number; damage: number; fireTicks: number };
  drill: { health: number; speedU: number };
  hauler: { health: number; speedU: number; capacity: number };
}

const speedU = (tilesPerSecond: number): number => Math.round(tilesPerSecond * 100);

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Raw = any;

export const ENEMIES: EnemyDef[] = (enemiesJson as Raw[]).map((e) => ({
  id: e.id,
  name: e.name,
  health: e.health,
  speedU: speedU(e.speed),
  damage: e.damage,
  attackTicks: secs(e.attackSeconds),
  target: e.target,
  range: e.range ?? 0,
  healPerOre: e.healPerOre ?? 0,
  frontArmor: e.frontArmor ?? 0,
  evadeLane: e.evadeLane ?? 0,
  tremorPerSecond: e.tremorPerSecond ?? 0,
  onDeath: e.onDeath ?? null,
  spawner: e.spawner ? { spawn: e.spawner.spawn, everyTicks: secs(e.spawner.everySeconds) } : null,
  boss: !!e.boss,
  firstDepth: e.firstDepth,
  cost: e.cost,
  group: e.group ?? 1,
  look: e.look,
}));

export const DEVICES: DeviceDef[] = (devicesJson as Raw[]).map((d) => ({
  id: d.id,
  name: d.name,
  power: d.power,
  health: d.health,
  buildTicks: secs(d.buildSeconds ?? 0),
  kind: d.kind,
  range: d.range ?? 0,
  damage: d.damage ?? 0,
  fireTicks: secs(d.fireSeconds ?? 0),
  slowPercent: d.slowPercent ?? 0,
  collapse: d.collapse ?? 0,
  singleUse: !!d.singleUse,
  hint: d.hint ?? '',
}));

export const UPGRADES: UpgradeDef[] = upgradesJson as Raw[] as UpgradeDef[];
export const ASTEROIDS: AsteroidDef[] = asteroidsJson as Raw[] as AsteroidDef[];

export const RIGS: RigDef[] = (rigsJson as Raw[]).map((r) => ({
  id: r.id,
  name: r.name,
  hull: r.hull,
  power: r.power,
  drillBots: r.drillBots,
  haulers: r.haulers,
  gun: { range: r.gun.range, damage: r.gun.damage, fireTicks: secs(r.gun.fireSeconds) },
  drill: { health: r.drill.health, speedU: speedU(r.drill.speed) },
  hauler: { health: r.hauler.health, speedU: speedU(r.hauler.speed), capacity: r.hauler.capacity },
}));

function byId<D extends { id: string }>(list: D[], what: string): (id: string) => D {
  const map = new Map(list.map((d) => [d.id, d]));
  return (id) => {
    const d = map.get(id);
    if (!d) throw new Error(`Unknown ${what}: ${id}`);
    return d;
  };
}

export const enemyDef = byId(ENEMIES, 'enemy');
export const deviceDef = byId(DEVICES, 'device');
export const upgradeDef = byId(UPGRADES, 'upgrade');
export const asteroidDef = byId(ASTEROIDS, 'asteroid type');
export const rigDef = byId(RIGS, 'rig');
