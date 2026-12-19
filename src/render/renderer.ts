// Draws a run: the whole asteroid in cross-section, like an ant farm.
// Terrain is painted into a cached canvas and repainted only when the
// simulation says it changed; everything that moves is drawn each frame.

import { DX, DY, H, INF, N, ORE_VALUE, T, TPS, UNIT, W, nb, oreOfTile, xOf, yOf } from '../sim/consts.ts';
import type { Device, Mover, SimEvent, World } from '../sim/world.ts';
import { NEST } from '../sim/world.ts';
import { deviceDef, enemyDef } from '../sim/content.ts';
import { Fx } from './fx.ts';
import * as S from './sprites.ts';

/** What the interface wants drawn on top of the world. */
export interface UiView {
  /** A tunnel being drawn and not yet committed. */
  stroke: number[];
  /**
   * A magnifier shown above the finger while drawing, because a fingertip
   * covers about three tiles. (tx, ty) is the tile point to magnify; (px, py)
   * is the finger, in CSS pixels on the canvas.
   */
  loupe: { tx: number; ty: number; px: number; py: number } | null;
  selected: number;
  armed: string | null;
  /** 0..1 as the rig lifts away after a successful run. */
  lift: number;
}

const FONT = 'ui-rounded, "SF Pro Rounded", "Nunito", system-ui, sans-serif';
/** Rows above this hold only empty space, so the view starts here. */
const VIEW_TOP = 1.4;
const VIEW_ROWS = H - VIEW_TOP + 0.6;

const hash2 = (x: number, y: number): number => {
  let h = Math.imul(x, 374761393) ^ Math.imul(y, 668265263);
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return (h ^ (h >>> 16)) >>> 0;
};

interface Trail {
  pts: { x: number; y: number }[];
  hp: number;
  hurt: number;
}

export class Renderer {
  canvas: HTMLCanvasElement;
  private ctx: CanvasRenderingContext2D;
  private terrain = document.createElement('canvas');
  private tctx = this.terrain.getContext('2d') as CanvasRenderingContext2D;
  private bg = document.createElement('canvas');

  /** Device pixels per tile, and the device-pixel origin of tile (0, 0). */
  s = 10;
  ox = 0;
  oy = 0;
  dpr = 1;
  private gfxSeen = -1;
  private worldSeen: World | null = null;
  private trails = new Map<number, Trail>();
  private routeUntil = new Map<number, number>();
  fx = new Fx();
  time = 0;
  /** Keeps the wake route visible instead of flashing it (accessibility). */
  stickyRoutes = false;

  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d') as CanvasRenderingContext2D;
  }

  resize(cssW: number, cssH: number): void {
    this.dpr = Math.min(3, window.devicePixelRatio || 1);
    const w = Math.max(1, Math.round(cssW * this.dpr));
    const h = Math.max(1, Math.round(cssH * this.dpr));
    for (const cv of [this.canvas, this.terrain, this.bg]) {
      cv.width = w;
      cv.height = h;
    }
    this.canvas.style.width = `${cssW}px`;
    this.canvas.style.height = `${cssH}px`;
    this.s = Math.min(w / W, h / VIEW_ROWS);
    this.ox = (w - W * this.s) / 2;
    this.oy = (h - VIEW_ROWS * this.s) / 2 - VIEW_TOP * this.s;
    this.paintBackground();
    this.gfxSeen = -1;
  }

  /** Tile coordinates (fractional) under a point given in CSS pixels on the canvas. */
  toTile(cssX: number, cssY: number): { x: number; y: number } {
    return { x: (cssX * this.dpr - this.ox) / this.s, y: (cssY * this.dpr - this.oy) / this.s };
  }

  private paintBackground(): void {
    const c = this.bg.getContext('2d') as CanvasRenderingContext2D;
    const { width: w, height: h } = this.bg;
    const g = c.createLinearGradient(0, 0, 0, h);
    g.addColorStop(0, '#0c0e22');
    g.addColorStop(0.6, '#141230');
    g.addColorStop(1, '#1c1430');
    c.fillStyle = g;
    c.fillRect(0, 0, w, h);
    // A far-off planet and a field of stars.
    c.fillStyle = '#231a44';
    c.beginPath();
    c.arc(w * 0.92, h * 0.07, w * 0.2, 0, Math.PI * 2);
    c.fill();
    c.fillStyle = '#2c2152';
    c.beginPath();
    c.arc(w * 0.95, h * 0.05, w * 0.17, 0, Math.PI * 2);
    c.fill();
    for (let i = 0; i < 140; i++) {
      const r = hash2(i, 77);
      const x = (r % 1000) / 1000 * w;
      const y = ((r >>> 10) % 1000) / 1000 * h;
      const big = i % 17 === 0;
      c.globalAlpha = 0.25 + ((r >>> 20) % 60) / 100;
      c.fillStyle = i % 5 === 0 ? '#ffe9c4' : '#cfd6ff';
      c.beginPath();
      c.arc(x, y, (big ? 1.6 : 0.8) * this.dpr, 0, Math.PI * 2);
      c.fill();
    }
    c.globalAlpha = 1;
  }

  // ---------------------------------------------------------------- terrain

  private paintTerrain(w: World): void {
    const c = this.tctx;
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.clearRect(0, 0, this.terrain.width, this.terrain.height);
    c.setTransform(this.s, 0, 0, this.s, this.ox, this.oy);
    const pal = w.asteroid.palette;

    // What the player can see: hidden ore, gas, caverns and nests look like rock.
    const seen = new Uint8Array(N);
    for (let i = 0; i < N; i++) {
      const t = w.tiles[i];
      seen[i] = t === T.VOID || w.revealed[i] || t === T.REGOLITH || t === T.ROCK || t === T.HARD ? t : T.ROCK;
    }

    // Silhouette: a chunky dark outline and a lit rim, built from circles so
    // the edge reads as lumpy rock and not as squares.
    for (const [r, color] of [[1.08, S.OUTLINE], [0.86, pal.rim]] as const) {
      c.fillStyle = color;
      c.beginPath();
      for (let i = 0; i < N; i++) {
        if (seen[i] === T.VOID) continue;
        const x = xOf(i) + 0.5;
        const y = yOf(i) + 0.5;
        c.moveTo(x + r, y);
        c.arc(x, y, r, 0, Math.PI * 2);
      }
      c.fill();
    }

    for (let i = 0; i < N; i++) {
      const t = seen[i];
      if (t === T.VOID || t === T.OPEN) continue;
      const x = xOf(i);
      const y = yOf(i);
      const h = hash2(x, y);
      c.fillStyle = t === T.REGOLITH ? pal.regolith : t === T.HARD ? pal.hard : h & 1 ? pal.rock : pal.rockAlt;
      if (t === T.NEST) c.fillStyle = '#17322f';
      c.fillRect(x - 0.01, y - 0.01, 1.02, 1.02);
      if (t === T.HARD) {
        // Hard rock: a beveled block, clearly not the same stuff as its neighbors.
        c.fillStyle = 'rgba(150,140,190,0.2)';
        c.beginPath();
        c.roundRect(x + 0.14, y + 0.14, 0.72, 0.72, 0.16);
        c.fill();
        c.fillStyle = 'rgba(210,200,240,0.22)';
        c.beginPath();
        c.roundRect(x + 0.2, y + 0.2, 0.34, 0.16, 0.08);
        c.fill();
      } else if (h % 7 === 0) {
        // The odd pebble.
        c.fillStyle = t === T.REGOLITH ? 'rgba(255,220,190,0.14)' : 'rgba(0,0,0,0.16)';
        c.beginPath();
        c.arc(x + 0.3 + ((h >> 4) % 5) * 0.1, y + 0.3 + ((h >> 8) % 5) * 0.1, 0.16 + ((h >> 12) % 3) * 0.06, 0, Math.PI * 2);
        c.fill();
      }
    }

    // Unscanned rock sits a little darker, so the edge of a scan is visible.
    c.fillStyle = 'rgba(8,5,16,0.42)';
    for (let i = 0; i < N; i++) {
      if (w.tiles[i] !== T.VOID && !w.revealed[i]) c.fillRect(xOf(i) - 0.01, yOf(i) - 0.01, 1.02, 1.02);
    }

    // Tunnels: a warm halo, a floor with rounded bends, and a lit rim.
    const open = (i: number): boolean => i >= 0 && seen[i] === T.OPEN;
    for (const [grow, alpha] of [[0.5, 0.12], [0.2, 0.2]] as const) {
      c.fillStyle = pal.glow;
      c.globalAlpha = alpha;
      c.beginPath();
      for (let i = 0; i < N; i++) {
        if (open(i)) c.roundRect(xOf(i) - grow, yOf(i) - grow, 1 + grow * 2, 1 + grow * 2, grow);
      }
      c.fill();
    }
    c.globalAlpha = 1;
    for (let i = 0; i < N; i++) {
      if (!open(i)) continue;
      const x = xOf(i);
      const y = yOf(i);
      const n = open(nb(i, 0));
      const e = open(nb(i, 1));
      const s = open(nb(i, 2));
      const wv = open(nb(i, 3));
      const R = 0.4;
      c.fillStyle = w.nestAt[i] >= 0 ? '#1f4d47' : pal.tunnel;
      c.beginPath();
      c.roundRect(x - 0.01, y - 0.01, 1.02, 1.02, [!n && !wv ? R : 0, !n && !e ? R : 0, !s && !e ? R : 0, !s && !wv ? R : 0]);
      c.fill();
    }
    c.strokeStyle = pal.glow;
    c.globalAlpha = 0.95;
    c.lineWidth = 0.1;
    c.lineCap = 'round';
    c.beginPath();
    for (let i = 0; i < N; i++) {
      if (!open(i)) continue;
      const x = xOf(i);
      const y = yOf(i);
      const m = 0.05;
      const n = !open(nb(i, 0));
      const e = !open(nb(i, 1));
      const s = !open(nb(i, 2));
      const wv = !open(nb(i, 3));
      // Each wall line stops short where it meets a rounded corner.
      const k = 0.34;
      if (n) { c.moveTo(x + (wv ? k : 0), y + m); c.lineTo(x + 1 - (e ? k : 0), y + m); }
      if (s) { c.moveTo(x + (wv ? k : 0), y + 1 - m); c.lineTo(x + 1 - (e ? k : 0), y + 1 - m); }
      if (wv) { c.moveTo(x + m, y + (n ? k : 0)); c.lineTo(x + m, y + 1 - (s ? k : 0)); }
      if (e) { c.moveTo(x + 1 - m, y + (n ? k : 0)); c.lineTo(x + 1 - m, y + 1 - (s ? k : 0)); }
      // And the corner itself is a lit arc.
      const R = 0.4 - m;
      if (n && wv) { c.moveTo(x + m, y + k); c.arc(x + 0.4, y + 0.4, R, Math.PI, Math.PI * 1.5); }
      if (n && e) { c.moveTo(x + 1 - k, y + m); c.arc(x + 0.6, y + 0.4, R, Math.PI * 1.5, Math.PI * 2); }
      if (s && e) { c.moveTo(x + 1 - m, y + 1 - k); c.arc(x + 0.6, y + 0.6, R, 0, Math.PI * 0.5); }
      if (s && wv) { c.moveTo(x + k, y + 1 - m); c.arc(x + 0.4, y + 0.6, R, Math.PI * 0.5, Math.PI); }
    }
    c.stroke();
    c.globalAlpha = 1;

    // Things embedded in the rock.
    for (let i = 0; i < N; i++) {
      const t = seen[i];
      const x = xOf(i) + 0.5;
      const y = yOf(i) + 0.5;
      const ore = oreOfTile(t);
      if (ore) {
        c.fillStyle = 'rgba(10,6,14,0.45)';
        c.beginPath();
        c.arc(x, y, 0.46, 0, Math.PI * 2);
        c.fill();
        S.oreGem(c, x, y, ore, 0.27);
      } else if (t === T.GAS) {
        c.globalAlpha = 0.85;
        S.blob(c, x - 0.12, y + 0.05, 0.25, S.GAS, 0.06);
        S.blob(c, x + 0.16, y - 0.08, 0.2, '#d8c2ff', 0.06);
        c.globalAlpha = 1;
      } else if (t === T.AMBER) {
        S.amberGem(c, x, y, 0.36);
      }
    }
  }

  // ---------------------------------------------------------------- effects

  /** Turns a simulation event into particles, rings and labels. */
  handle(ev: SimEvent, w: World): void {
    const fx = this.fx;
    const cx = (tile: number): number => xOf(tile) + 0.5;
    const cy = (tile: number): number => yOf(tile) + 0.5;
    const pal = w.asteroid.palette;
    switch (ev.e) {
      case 'dig':
        fx.burst(cx(ev.tile), cy(ev.tile), ev.was === T.HARD ? 9 : 6, ev.was === T.HARD ? '#8d7f9c' : pal.rim, 2.2, 0.13);
        if (ev.was === T.HARD) fx.shake = Math.max(fx.shake, 0.12);
        break;
      case 'breach':
        fx.burst(cx(ev.tile), cy(ev.tile), 6, '#5ff0c0', 2.4, 0.12);
        fx.shake = Math.max(fx.shake, 0.1);
        break;
      case 'ore':
        fx.ring(cx(ev.tile), cy(ev.tile), 0.2, 0.8, S.ORE_COLORS[ev.kind], 0.35, 0.08);
        break;
      case 'bank': {
        const x = cx(w.entrance) + (Math.random() - 0.5) * 2.5;
        fx.label(x, cy(w.entrance) - 3.6, `+${ORE_VALUE[ev.kind]}`, S.ORE_COLORS[ev.kind], 0.85 + ev.kind * 0.15);
        break;
      }
      case 'eat':
        fx.burst(cx(ev.tile), cy(ev.tile), 5, '#dccbbd', 1.5, 0.08);
        break;
      case 'amber':
        fx.label(cx(ev.tile), cy(ev.tile) - 0.6, `+${ev.amount} amber`, S.AMBER, 1);
        fx.burst(cx(ev.tile), cy(ev.tile), 10, S.AMBER, 3, 0.12);
        break;
      case 'wake': {
        const n = w.nests[ev.nest];
        fx.shake = Math.max(fx.shake, ev.breached ? 0.8 : 0.5);
        fx.ring(cx(n.center), cy(n.center), 1, 6, '#5ff0c0', 0.8, 0.2);
        fx.ring(cx(n.center), cy(n.center), 0.5, 4, '#bfffe4', 0.6, 0.12);
        fx.label(cx(n.center), cy(n.center) - 2, ev.breached ? 'BREACHED!' : 'AWAKE!', '#7dffd0', 1.25, 1.6);
        break;
      }
      case 'connect':
        this.routeUntil.set(ev.nest, this.time + 4);
        break;
      case 'cleared': {
        const n = w.nests[ev.nest];
        fx.ring(cx(n.center), cy(n.center), 0.5, 3.5, S.AMBER, 0.7, 0.16);
        fx.label(cx(n.center), cy(n.center) - 1.6, 'Nest cleared', S.AMBER, 1.05, 1.6);
        break;
      }
      case 'shot': {
        const tx = ev.x / UNIT + 0.5;
        const ty = ev.y / UNIT + 0.5;
        const fy = ev.gun ? cy(ev.from) + 0.5 : cy(ev.from);
        fx.tracer(cx(ev.from), fy, tx, ty, '#fff1b0', ev.gun ? 0.11 : 0.13, 0.09);
        fx.burst(tx, ty, 2, '#fff6c9', 1.6, 0.07, 0.2);
        break;
      }
      case 'zap':
        fx.ring(cx(ev.tile), cy(ev.tile), 0.3, ev.range + 0.5, '#ffe66b', 0.25, 0.1);
        for (let k = 0; k < 4; k++) {
          const a = Math.random() * Math.PI * 2;
          fx.bolt(cx(ev.tile), cy(ev.tile), cx(ev.tile) + Math.cos(a) * ev.range, cy(ev.tile) + Math.sin(a) * ev.range, '#fff8c4');
        }
        break;
      case 'spit':
        fx.tracer(ev.x / UNIT + 0.5, ev.y / UNIT + 0.5, cx(ev.to), cy(ev.to), '#b6ff7a', 0.14, 0.18);
        fx.burst(cx(ev.to), cy(ev.to), 4, '#b6ff7a', 1.5, 0.08, 0.3);
        break;
      case 'die': {
        const look = enemyDef(ev.def).look;
        const x = ev.x / UNIT + 0.5;
        const y = ev.y / UNIT + 0.5;
        fx.burst(x, y, Math.round(4 + look.size * 8), look.body, 3, look.size * 0.16);
        fx.ring(x, y, look.size * 0.3, look.size * 1.2, look.accent, 0.25, 0.08);
        break;
      }
      case 'hull':
        fx.shake = Math.max(fx.shake, 0.3);
        fx.burst(cx(w.entrance), cy(w.entrance) - 0.6, 4, S.ORANGE, 3, 0.1);
        break;
      case 'gas':
        fx.shake = Math.max(fx.shake, 0.7);
        fx.ring(cx(ev.tile), cy(ev.tile), 0.4, 2.6, S.GAS, 0.5, 0.25);
        fx.burst(cx(ev.tile), cy(ev.tile), 22, S.GAS, 5, 0.18, 0.7);
        fx.label(cx(ev.tile), cy(ev.tile) - 1.2, 'GAS!', '#d8c2ff', 1.1);
        break;
      case 'collapse':
        fx.shake = Math.max(fx.shake, 0.9);
        for (const t of ev.tiles) {
          fx.burst(cx(t), cy(t), 10, pal.rim, 4, 0.16, 0.6);
          fx.ring(cx(t), cy(t), 0.2, 1.4, '#ffd9a8', 0.4, 0.14);
        }
        break;
      case 'built':
        fx.ring(cx(ev.tile), cy(ev.tile), 0.2, 0.9, S.YELLOW, 0.3, 0.08);
        break;
      case 'devlost':
      case 'botlost':
        fx.burst(cx(ev.tile), cy(ev.tile), 12, S.ORANGE, 3.5, 0.13);
        fx.ring(cx(ev.tile), cy(ev.tile), 0.3, 1.5, S.YELLOW, 0.4, 0.12);
        break;
      case 'scan':
        fx.ring(cx(ev.tile), cy(ev.tile), 0.5, ev.radius + 0.5, '#9fe7ff', 0.7, 0.14);
        fx.ring(cx(ev.tile), cy(ev.tile), 0.2, ev.radius * 0.6, '#d6f6ff', 0.5, 0.08);
        break;
      default:
        break;
    }
  }

  // ------------------------------------------------------------------ frame

  private mx(m: Mover): number {
    return xOf(m.tile) + 0.5 + (m.next >= 0 ? ((xOf(m.next) - xOf(m.tile)) * m.prog) / UNIT : 0);
  }

  private my(m: Mover): number {
    return yOf(m.tile) + 0.5 + (m.next >= 0 ? ((yOf(m.next) - yOf(m.tile)) * m.prog) / UNIT : 0);
  }

  /** Follows the rig field downhill from a tile, for the wake-route line. */
  private route(w: World, from: number): number[] {
    const out = [from];
    let t = from;
    while (w.rigAll[t] > 0 && w.rigAll[t] < INF && out.length < N) {
      let best = -1;
      for (let d = 0; d < 4; d++) {
        const n = nb(t, d);
        if (n >= 0 && w.rigAll[n] < w.rigAll[t] && (best < 0 || w.rigAll[n] < w.rigAll[best])) best = n;
      }
      if (best < 0) break;
      out.push(best);
      t = best;
    }
    return out;
  }

  private polyline(c: CanvasRenderingContext2D, tiles: number[]): void {
    c.beginPath();
    for (let i = 0; i < tiles.length; i++) {
      const x = xOf(tiles[i]) + 0.5;
      const y = yOf(tiles[i]) + 0.5;
      const adjacent = i > 0 && Math.abs(xOf(tiles[i]) - xOf(tiles[i - 1])) + Math.abs(yOf(tiles[i]) - yOf(tiles[i - 1])) === 1;
      if (adjacent) c.lineTo(x, y);
      else c.moveTo(x, y);
    }
    c.stroke();
  }

  draw(w: World, ui: UiView, dt: number): void {
    this.time += dt;
    const t = this.time;
    this.fx.update(dt);
    if (w !== this.worldSeen || w.gfx !== this.gfxSeen) {
      if (w !== this.worldSeen) {
        this.trails.clear();
        this.routeUntil.clear();
      }
      this.paintTerrain(w);
      this.worldSeen = w;
      this.gfxSeen = w.gfx;
    }

    const c = this.ctx;
    const shake = this.fx.shake * this.s * 0.35;
    const sx = shake ? (Math.random() - 0.5) * shake : 0;
    const sy = shake ? (Math.random() - 0.5) * shake : 0;
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.drawImage(this.bg, 0, 0);
    c.drawImage(this.terrain, sx, sy);
    c.setTransform(this.s, 0, 0, this.s, this.ox + sx, this.oy + sy);
    c.lineCap = 'round';
    c.lineJoin = 'round';

    // Sleeper routes: where a waking nest is digging, and the road it will take.
    for (const nest of w.nests) {
      const active = nest.state === NEST.STIRRING || (nest.state === NEST.AWAKE && (this.stickyRoutes || (this.routeUntil.get(nest.id) ?? 0) > t));
      if (!active) continue;
      const breach = w.breaches.find((b) => b.nest === nest.id);
      const dig = breach ? breach.path.slice(breach.at) : [];
      const from = dig.length ? dig[dig.length - 1] : nest.center;
      let exit = -1;
      for (let d = 0; d < 4 && exit < 0; d++) {
        const n = nb(from, d);
        if (n >= 0 && w.rigAll[n] < INF) exit = n;
      }
      const road = w.rigAll[from] < INF ? this.route(w, from) : exit >= 0 ? this.route(w, exit) : [];
      c.strokeStyle = '#5ff0c0';
      c.lineWidth = 0.22;
      c.setLineDash([0.3, 0.45]);
      c.lineDashOffset = -t * 3;
      c.globalAlpha = 0.5 + 0.3 * Math.sin(t * 8);
      this.polyline(c, [nest.center, ...dig, ...road]);
      c.setLineDash([]);
      c.globalAlpha = 1;
    }
    for (const b of w.breaches) {
      if (b.nest >= 0 || b.at >= b.path.length) continue;
      c.strokeStyle = '#5ff0c0';
      c.lineWidth = 0.2;
      c.setLineDash([0.3, 0.45]);
      c.lineDashOffset = -t * 3;
      this.polyline(c, b.path.slice(b.at));
      c.setLineDash([]);
    }

    // The plan: a dotted path the drill will dig in order.
    if (w.plan.length) {
      c.strokeStyle = S.YELLOW;
      c.globalAlpha = 0.55;
      c.lineWidth = 0.12;
      c.setLineDash([0.02, 0.32]);
      this.polyline(c, w.plan);
      c.setLineDash([]);
      c.fillStyle = S.YELLOW;
      for (const tile of w.plan) {
        c.beginPath();
        c.arc(xOf(tile) + 0.5, yOf(tile) + 0.5, 0.13, 0, Math.PI * 2);
        c.fill();
      }
      c.globalAlpha = 1;
    }
    if (ui.stroke.length) {
      c.strokeStyle = '#fff3ae';
      c.lineWidth = 0.2;
      c.setLineDash([0.02, 0.36]);
      c.lineDashOffset = -t * 2;
      this.polyline(c, ui.stroke);
      c.setLineDash([]);
      const head = ui.stroke[ui.stroke.length - 1];
      c.beginPath();
      c.arc(xOf(head) + 0.5, yOf(head) + 0.5, 0.3 + Math.sin(t * 10) * 0.05, 0, Math.PI * 2);
      c.fillStyle = '#fff3ae';
      c.fill();
    }

    // Loose ore waiting for a hauler.
    if (w.looseCount > 0) {
      for (let i = 0; i < N; i++) {
        if (w.loose[i]) S.oreGem(c, xOf(i) + 0.5, yOf(i) + 0.55 + Math.sin(t * 3 + i) * 0.05, w.loose[i], 0.24, t);
      }
    }

    // Sleeping and stirring nests.
    for (const nest of w.nests) {
      if (nest.state === NEST.DORMANT && !w.revealed[nest.center]) continue;
      if (nest.state === NEST.DORMANT || nest.state === NEST.STIRRING) {
        S.nestPod(c, xOf(nest.center) + 0.5, yOf(nest.center) + 0.5, t, nest.core, nest.state === NEST.STIRRING);
        if (nest.state === NEST.DORMANT) this.zzz(c, xOf(nest.center) + 1.4, yOf(nest.center) - 0.9, t);
      }
    }

    // Foam fields under everything that walks.
    for (const d of w.devices) {
      if (d.def.kind !== 'slow' || d.build > 0) continue;
      c.fillStyle = 'rgba(255,247,230,0.08)';
      c.beginPath();
      c.arc(xOf(d.tile) + 0.5, yOf(d.tile) + 0.5, d.def.range + 0.5, 0, Math.PI * 2);
      c.fill();
    }

    for (const d of w.devices) this.drawDevice(c, w, d, t);

    // The tile being dug.
    const drill = w.drill;
    if (drill.alive && drill.dig >= 0 && drill.digNeed > 0) {
      c.strokeStyle = S.YELLOW;
      c.lineWidth = 0.14;
      c.beginPath();
      c.arc(xOf(drill.dig) + 0.5, yOf(drill.dig) + 0.5, 0.36, -Math.PI / 2, -Math.PI / 2 + (drill.digProg / drill.digNeed) * Math.PI * 2);
      c.stroke();
      if (Math.random() < 0.5) this.fx.burst(xOf(drill.dig) + 0.5 - DX[drill.dir] * 0.4, yOf(drill.dig) + 0.5 - DY[drill.dir] * 0.4, 1, w.asteroid.palette.rim, 1.8, 0.07, 0.3);
    }

    for (const b of w.bots) {
      if (!b.alive) continue;
      const x = this.mx(b);
      const y = this.my(b);
      if (b.drill) S.drillBot(c, x, y, DX[b.dir], DY[b.dir], b.dig >= 0, t);
      else S.hauler(c, x, y, DX[b.dir], b.load, t);
      if (b.hp < b.hpMax) this.bar(c, x, y - 0.6, 0.7, b.hp / b.hpMax, S.ORANGE);
    }

    this.drawEnemies(c, w, t);

    // The rig, on the surface above its shaft.
    const firing = w.tick - w.gunFired < 4;
    const ex = xOf(w.entrance) + 0.5;
    const ey = yOf(w.entrance);
    const lifting = w.liftoff >= 0 ? 0.3 + 0.7 * (1 - w.liftoff / w.mods.liftTicks) : ui.lift > 0 ? 1 : 0;
    S.rig(c, ex, ey, {
      t,
      hullFrac: w.hull / w.hullMax,
      gunFlash: firing ? 1 : 0,
      gunAngle: w.tick - w.gunFired < 12 ? Math.atan2(w.gunAimY / UNIT + 0.5 - (ey - 1.05), w.gunAimX / UNIT + 0.5 - ex) - Math.PI / 2 : 0,
      thrust: lifting,
      lift: ui.lift * ui.lift * 40,
      alarm: w.hull < w.hullMax * 0.3 && Math.sin(t * 8) > 0,
    });

    this.fx.draw(c);
    this.drawOverlay(c, w, ui, t);

    // Labels are drawn in pixel space so small text stays crisp.
    c.setTransform(1, 0, 0, 1, 0, 0);
    c.textAlign = 'center';
    c.textBaseline = 'middle';
    for (const l of this.fx.labels) {
      const px = this.ox + sx + l.x * this.s;
      const py = this.oy + sy + l.y * this.s;
      const size = Math.max(11 * this.dpr, l.size * this.s * 1.15);
      c.font = `800 ${size}px ${FONT}`;
      c.globalAlpha = Math.min(1, (l.life / l.max) * 2);
      c.lineWidth = size * 0.28;
      c.strokeStyle = S.OUTLINE;
      c.lineJoin = 'round';
      c.strokeText(l.text, px, py);
      c.fillStyle = l.color;
      c.fillText(l.text, px, py);
    }
    c.globalAlpha = 1;
    this.drawLoupe(c, ui, sx, sy);
  }

  private zzz(c: CanvasRenderingContext2D, x: number, y: number, t: number): void {
    c.strokeStyle = '#7dffd0';
    c.lineWidth = 0.09;
    for (let k = 0; k < 2; k++) {
      const f = (t * 0.5 + k * 0.5) % 1;
      const s = 0.22 + f * 0.2;
      const zx = x + f * 0.7;
      const zy = y - f * 1.1;
      c.globalAlpha = 1 - f;
      c.beginPath();
      c.moveTo(zx - s, zy - s);
      c.lineTo(zx + s, zy - s);
      c.lineTo(zx - s, zy + s);
      c.lineTo(zx + s, zy + s);
      c.stroke();
    }
    c.globalAlpha = 1;
  }

  private bar(c: CanvasRenderingContext2D, x: number, y: number, width: number, frac: number, color: string): void {
    c.fillStyle = S.OUTLINE;
    c.fillRect(x - width / 2 - 0.04, y - 0.09, width + 0.08, 0.18);
    c.fillStyle = color;
    c.fillRect(x - width / 2, y - 0.05, width * Math.max(0, Math.min(1, frac)), 0.1);
  }

  private drawDevice(c: CanvasRenderingContext2D, w: World, d: Device, t: number): void {
    const x = xOf(d.tile) + 0.5;
    const y = yOf(d.tile) + 0.5;
    const building = d.build > 0;
    const total = Math.max(1, ((d.def.buildTicks * w.mods.buildPct) / 100) | 0);
    if (building && d.def.kind !== 'charge') c.globalAlpha = 0.55;
    const flash = w.tick - d.fired < 3 ? 1 : 0;
    switch (d.def.kind) {
      case 'lane': {
        let angle = Math.PI / 2;
        if (w.tick - d.fired < TPS) angle = Math.atan2(d.aimY / UNIT + 0.5 - y, d.aimX / UNIT + 0.5 - x);
        else {
          let best = 0;
          for (let k = 1; k < 4; k++) if (d.lanes[k] > d.lanes[best]) best = k;
          angle = Math.atan2(DY[best], DX[best]) + Math.sin(t * 1.5 + d.id) * 0.15;
        }
        S.sentry(c, x, y, angle, flash);
        break;
      }
      case 'area':
        S.coil(c, x, y, t, flash);
        break;
      case 'door':
        S.door(c, x, y, d.hp / d.hpMax);
        break;
      case 'slow':
        S.foam(c, x, y, t);
        break;
      default:
        S.charge(c, x, y, t, 1 - d.build / total);
    }
    c.globalAlpha = 1;
    if (building) {
      c.strokeStyle = d.def.kind === 'charge' ? '#ff5a4d' : S.YELLOW;
      c.lineWidth = 0.1;
      c.beginPath();
      c.arc(x, y, 0.52, -Math.PI / 2, -Math.PI / 2 + (1 - d.build / total) * Math.PI * 2);
      c.stroke();
    } else if (d.hp < d.hpMax) {
      this.bar(c, x, y - 0.62, 0.8, d.hp / d.hpMax, S.YELLOW);
    }
  }

  private drawEnemies(c: CanvasRenderingContext2D, w: World, t: number): void {
    const alive = new Set<number>();
    // Small ones first so the big ones are not hidden behind a swarm.
    const order = w.enemies.slice().sort((a, b) => b.def.look.size - a.def.look.size);
    for (const e of order) {
      alive.add(e.id);
      const jx = (((e.id * 37) % 7) - 3) * 0.045;
      const jy = (((e.id * 53) % 7) - 3) * 0.045;
      const x = this.mx(e) + jx;
      const y = this.my(e) + jy;
      let tr = this.trails.get(e.id);
      if (!tr) {
        tr = { pts: [], hp: e.hp, hurt: 0 };
        this.trails.set(e.id, tr);
      }
      const last = tr.pts[0];
      if (!last || Math.abs(last.x - x) + Math.abs(last.y - y) > 0.04) {
        tr.pts.unshift({ x, y });
        if (tr.pts.length > 80) tr.pts.length = 80;
      }
      if (e.hp < tr.hp) tr.hurt = t + 0.08;
      tr.hp = e.hp;

      const look = e.def.look;
      const spacing = look.size * 0.42;
      const pts = [{ x, y }];
      let acc = 0;
      let k = 1;
      for (let i = 1; i < tr.pts.length && k < look.segments; i++) {
        acc += Math.hypot(tr.pts[i].x - tr.pts[i - 1].x, tr.pts[i].y - tr.pts[i - 1].y);
        if (acc >= k * spacing) {
          pts.push(tr.pts[i]);
          k++;
        }
      }
      while (pts.length < look.segments) pts.push(pts[pts.length - 1]);
      const age = w.tick - e.acted;
      S.enemy(c, e.def.id, look, {
        pts, dirX: DX[e.dir], dirY: DY[e.dir], t: t + e.id,
        attack: age < 8 ? 1 - age / 8 : 0, hurt: tr.hurt > t ? 1 : 0, slowed: e.slowed,
      });
      if (e.hp < e.def.health) this.bar(c, x, y - look.size * 0.5 - 0.25, Math.max(0.5, look.size), e.hp / e.def.health, '#7dffd0');
    }
    if (this.trails.size > alive.size) {
      for (const id of this.trails.keys()) if (!alive.has(id)) this.trails.delete(id);
    }
  }

  /** Selection and range previews. */
  private drawOverlay(c: CanvasRenderingContext2D, w: World, ui: UiView, t: number): void {
    if (ui.selected >= 0) {
      const x = xOf(ui.selected);
      const y = yOf(ui.selected);
      const at = w.deviceAt[ui.selected];
      const def = ui.armed ? deviceDef(ui.armed) : at >= 0 ? w.devices[at].def : null;
      if (def) this.rangePreview(c, w, ui.selected, def.kind, def.range + (def.kind === 'lane' ? w.mods.sentryRange : def.kind === 'area' ? w.mods.coilRange : 0), def.collapse);
      const g = 0.08 + Math.sin(t * 6) * 0.04;
      c.strokeStyle = '#ffffff';
      c.lineWidth = 0.1;
      c.beginPath();
      c.roundRect(x - g, y - g, 1 + g * 2, 1 + g * 2, 0.25);
      c.stroke();
    }
  }

  private drawLoupe(c: CanvasRenderingContext2D, ui: UiView, sx: number, sy: number): void {
    const l = ui.loupe;
    if (!l) return;
    const R = 46 * this.dpr;
    const w = this.canvas.width;
    let cx = l.px * this.dpr;
    let cy = l.py * this.dpr - 92 * this.dpr;
    if (cy < R + 6) {
      // No room above the finger: move the loupe to the side.
      cy = Math.max(R + 6, l.py * this.dpr);
      cx += (cx < w / 2 ? 1 : -1) * 100 * this.dpr;
    }
    cx = Math.max(R + 4, Math.min(w - R - 4, cx));
    const src = 6.5 * this.s;
    const fx = this.ox + sx + l.tx * this.s;
    const fy = this.oy + sy + l.ty * this.s;
    c.save();
    c.beginPath();
    c.arc(cx, cy, R, 0, Math.PI * 2);
    c.clip();
    c.fillStyle = '#0c0e22';
    c.fillRect(cx - R, cy - R, R * 2, R * 2);
    c.drawImage(this.canvas, fx - src / 2, fy - src / 2, src, src, cx - R, cy - R, R * 2, R * 2);
    c.restore();
    c.beginPath();
    c.arc(cx, cy, R, 0, Math.PI * 2);
    c.lineWidth = 5 * this.dpr;
    c.strokeStyle = S.OUTLINE;
    c.stroke();
    c.lineWidth = 2 * this.dpr;
    c.strokeStyle = '#ffffff';
    c.stroke();
  }

  private rangePreview(c: CanvasRenderingContext2D, w: World, tile: number, kind: string, range: number, collapse: number): void {
    const x = xOf(tile) + 0.5;
    const y = yOf(tile) + 0.5;
    c.fillStyle = 'rgba(255,210,63,0.22)';
    c.strokeStyle = 'rgba(255,210,63,0.7)';
    c.lineWidth = 0.07;
    if (kind === 'lane') {
      for (let d = 0; d < 4; d++) {
        let at = tile;
        for (let k = 0; k < range; k++) {
          at = nb(at, d);
          if (at < 0 || w.tiles[at] !== T.OPEN || (w.deviceAt[at] >= 0 && w.devices[w.deviceAt[at]].def.kind === 'door')) break;
          c.fillRect(xOf(at) + 0.1, yOf(at) + 0.1, 0.8, 0.8);
        }
      }
    } else if (kind === 'area' || kind === 'slow') {
      c.beginPath();
      c.arc(x, y, range + 0.5, 0, Math.PI * 2);
      c.fill();
      c.stroke();
    } else if (kind === 'charge') {
      c.fillStyle = 'rgba(255,90,77,0.3)';
      let shown = 0;
      c.fillRect(x - 0.5, y - 0.5, 1, 1);
      for (let d = 0; d < 4 && shown < collapse - 1; d++) {
        const n = nb(tile, d);
        if (n >= 0 && w.tiles[n] === T.OPEN) {
          c.fillRect(xOf(n), yOf(n), 1, 1);
          shown++;
        }
      }
    }
  }
}
