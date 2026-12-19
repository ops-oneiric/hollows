// The client: owns the screen, turns touches into simulation commands, and
// runs the fixed-rate simulation separately from drawing.

import './styles.css';
import { H, N, ORE_NAME, T, TPS, W, idx, inBounds, xOf, yOf } from './sim/consts.ts';
import { DEVICES, deviceDef, upgradeDef } from './sim/content.ts';
import { World, replay } from './sim/world.ts';
import type { Cmd, LogEntry, RunConfig } from './sim/world.ts';
import { Renderer } from './render/renderer.ts';
import type { UiView } from './render/renderer.ts';
import { deviceIcon } from './render/sprites.ts';
import { Sound } from './ui/sound.ts';
import { Coach, Voice } from './ui/voice.ts';

const $ = <E extends HTMLElement = HTMLElement>(id: string): E => document.getElementById(id) as E;

interface Meta { bank: number; runs: number; best: number }
interface Settings { sound: boolean; loupe: boolean; sticky: boolean }
interface SavedRun { cfg: RunConfig; log: LogEntry[]; tick: number }

// Browser storage may be missing or blocked; the game must run without it.
function load<V>(key: string, fallback: V): V {
  try {
    const raw = localStorage.getItem(key);
    return raw ? { ...fallback, ...JSON.parse(raw) } : fallback;
  } catch {
    return fallback;
  }
}
function store(key: string, value: unknown): void {
  try {
    if (value === null) localStorage.removeItem(key);
    else localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* Play on without saving. */
  }
}
const KEY_META = 'hollows.meta.v1';
const KEY_SET = 'hollows.settings.v1';
const KEY_RUN = 'hollows.run.v1';

const LIFT_HOLD_MS = 650;

class Game {
  world: World;
  renderer = new Renderer($<HTMLCanvasElement>('view'));
  sound = new Sound();
  voice = new Voice($('says'));
  coach = new Coach($('coach'));
  ui: UiView = { stroke: [], loupe: null, selected: -1, armed: null, lift: 0 };
  meta = load<Meta>(KEY_META, { bank: 0, runs: 0, best: 0 });
  settings = load<Settings>(KEY_SET, { sound: true, loupe: true, sticky: false });

  screen: 'title' | 'play' | 'over' = 'title';
  speed = 1;
  paused = false;
  private acc = 0;
  private last = 0;
  private overAt = 0;
  private overlayKind = '';
  private pickTwo = false;
  private saveAt = 0;
  private hud = new Map<string, string>();
  private devButtons = new Map<string, HTMLButtonElement>();
  private removeButton!: HTMLButtonElement;
  private liftHold = 0;
  private toastAt = 0;

  private ptr: { id: number; x: number; y: number; moved: boolean; touch: boolean; long: number; fired: boolean; dead: boolean } | null = null;

  constructor(saved: SavedRun | null) {
    this.world = new World({ seed: (Date.now() ^ 0x5a17) >>> 0, asteroid: 'iron', rig: 'prospector' });
    this.sound.on = this.settings.sound;
    this.renderer.stickyRoutes = this.settings.sticky;
    this.buildTray();
    this.bindInput();
    new ResizeObserver(() => this.resize()).observe($('stage'));
    this.resize();
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) {
        // A phone call must not end the run.
        this.saveRun();
        if (this.screen === 'play') this.setPaused(true);
      }
    });
    this.showTitle(saved ?? load<SavedRun | null>(KEY_RUN, null));
    requestAnimationFrame((t) => this.frame(t));
  }

  // -------------------------------------------------------------- run state

  private newRun(): void {
    const seed = (Math.random() * 0x100000000) >>> 0;
    this.world = new World({ seed, asteroid: 'iron', rig: 'prospector' });
    this.begin(this.meta.runs === 0);
  }

  private resume(saved: SavedRun): void {
    try {
      this.world = replay(saved.cfg, saved.log, saved.tick);
    } catch {
      return this.newRun();
    }
    this.begin(false);
    this.setPaused(true);
  }

  private begin(guided: boolean): void {
    this.screen = 'play';
    this.speed = 1;
    this.acc = 0;
    this.ui = { stroke: [], loupe: null, selected: -1, armed: null, lift: 0 };
    this.setPaused(false);
    this.hideOverlay();
    this.buildTremorMarks();
    this.voice.reset();
    this.coach.start(guided);
  }

  currentRun(): SavedRun | null {
    if (this.screen !== 'play' || this.world.phase === 'over') return null;
    return { cfg: this.world.cfg, log: this.world.log, tick: this.world.tick };
  }

  private saveRun(): void {
    store(KEY_RUN, this.currentRun());
  }

  private cmd(c: Cmd): void {
    this.world.apply(c);
  }

  private setPaused(p: boolean): void {
    this.paused = p;
    $('stage').classList.toggle('paused', p && this.screen === 'play');
  }

  // ------------------------------------------------------------------- loop

  private frame(now: number): void {
    const dt = Math.min(0.1, (now - (this.last || now)) / 1000);
    this.last = now;
    const w = this.world;

    if (this.screen === 'play' && !this.paused && w.phase === 'play') {
      if (this.speed > 1 && w.waveActive()) this.speed = 1;
      this.acc += dt * TPS * this.speed;
      let n = 0;
      while (this.acc >= 1 && n < 6 && w.phase === 'play') {
        w.tickOnce();
        this.acc -= 1;
        n++;
        this.drain();
      }
      if (this.acc > 3) this.acc = 0;
    }
    this.drain();

    if (this.screen === 'play') {
      this.voice.update(w);
      this.coach.update(w);
      if (w.phase === 'pick' && this.overlayKind !== 'pick') this.showPick();
      if (w.phase === 'over') this.finish(now);
      if (now > this.saveAt) {
        this.saveAt = now + 5000;
        this.saveRun();
      }
      if (this.liftHold && now - this.liftHold >= LIFT_HOLD_MS) {
        this.liftHold = 0;
        this.cmd({ k: 'liftoff' });
      }
    } else if (this.screen === 'over') {
      if (w.result === 'lifted') this.ui.lift = Math.min(1, this.ui.lift + dt / 1.8);
      if (this.overAt && now > this.overAt) {
        this.overAt = 0;
        this.showResults();
      }
    }

    // A selection that no longer makes sense is dropped.
    if (this.ui.selected >= 0 && w.tiles[this.ui.selected] !== T.OPEN) this.ui.selected = -1;
    if (this.toastAt && now > this.toastAt) {
      this.toastAt = 0;
      $('toast').classList.remove('on');
    }
    this.updateHud(now);
    this.renderer.draw(w, this.ui, dt);
    requestAnimationFrame((t) => this.frame(t));
  }

  /** Passes simulation events to the renderer, the speaker and the assistant. */
  private drain(): void {
    const w = this.world;
    if (!w.events.length) return;
    for (const ev of w.events) {
      this.renderer.handle(ev, w);
      this.sound.play(ev);
      if (this.screen === 'play') this.voice.onEvent(ev, w);
      if (ev.e === 'hull') {
        const strip = $('strip');
        strip.classList.remove('hit');
        void strip.offsetWidth;
        strip.classList.add('hit');
      }
    }
    w.events.length = 0;
  }

  private finish(now: number): void {
    const w = this.world;
    this.screen = 'over';
    this.setPaused(false);
    this.coach.start(false);
    this.meta.bank += w.banked;
    this.meta.runs += 1;
    this.meta.best = Math.max(this.meta.best, w.banked);
    store(KEY_META, this.meta);
    store(KEY_RUN, null);
    this.overAt = now + (w.result === 'lifted' ? 2000 : 1000);
  }

  // -------------------------------------------------------------------- hud

  private set(id: string, text: string): void {
    if (this.hud.get(id) === text) return;
    this.hud.set(id, text);
    $(id).textContent = text;
  }

  private cls(id: string, name: string, on: boolean): void {
    const key = `${id}.${name}`;
    const v = on ? '1' : '0';
    if (this.hud.get(key) === v) return;
    this.hud.set(key, v);
    $(id).classList.toggle(name, on);
  }

  private width(id: string, frac: number): void {
    const v = `${Math.round(Math.max(0, Math.min(1, frac)) * 1000) / 10}%`;
    const key = `${id}.w`;
    if (this.hud.get(key) === v) return;
    this.hud.set(key, v);
    $(id).style.width = v;
  }

  private buildTremorMarks(): void {
    const marks = this.world.thresholds();
    const max = marks[marks.length - 1];
    $('tremorMarks').innerHTML = marks.map((m) => `<span style="left:${(m / max) * 100}%"></span>`).join('');
    this.hud.clear();
  }

  private updateHud(now: number): void {
    const w = this.world;
    this.width('hullFill', w.hull / w.hullMax);
    this.cls('hullFill', 'x', false);
    $('hullFill').parentElement?.classList.toggle('low', w.hull < w.hullMax * 0.3);
    this.set('oreTxt', String(w.holdValue()));
    this.set('amberTxt', String(w.amber));
    this.set('powTxt', `${w.powerUsed()}/${w.powerTotal()}`);
    const left = Math.max(0, Math.ceil(w.windowLeft / TPS));
    this.set('timeTxt', `${(left / 60) | 0}:${String(left % 60).padStart(2, '0')}`);
    $('timeTxt').parentElement?.classList.toggle('late', left <= 60);

    const marks = w.thresholds();
    const max = marks[marks.length - 1];
    this.width('tremorFill', w.tremor / 100 / max);
    const next = marks[w.thresholdIdx];
    this.cls('tremor', 'near', next !== undefined && w.tremor >= next * 80);
    const spans = $('tremorMarks').children;
    for (let i = 0; i < spans.length; i++) spans[i].classList.toggle('done', i < w.thresholdIdx);

    const sel = this.ui.selected;
    const onDevice = sel >= 0 && w.deviceAt[sel] >= 0;
    $('devices').style.display = onDevice ? 'none' : '';
    this.removeButton.style.display = onDevice ? '' : 'none';
    if (onDevice) {
      const d = w.devices[w.deviceAt[sel]];
      this.set('bRemoveTxt', `Remove ${d.def.name.toLowerCase()}  (power back: ${d.def.power})`);
    }
    const free = w.powerTotal() - w.powerUsed();
    for (const [id, b] of this.devButtons) {
      b.classList.toggle('off', deviceDef(id).power > free);
      b.classList.toggle('armed', this.ui.armed === id);
    }

    const scanTotal = (20 * TPS * w.mods.scanCdPct) / 100;
    ($('bScan').lastElementChild as HTMLElement).style.width = `${(w.scanCd / scanTotal) * 100}%`;
    this.cls('bScan', 'off', w.scanCd > 0);
    this.cls('bRecall', 'on', w.recalled);
    this.set('bRecallTxt', w.recalled ? 'Resume' : 'Recall');
    this.set('bSpeedTxt', `${this.speed}\u00d7`);
    this.cls('bSpeed', 'off', w.waveActive());
    this.cls('bPause', 'on', this.paused);
    this.set('bPauseTxt', this.paused ? 'Play' : 'Pause');
    const lifting = w.liftoff >= 0;
    this.cls('bLift', 'go', lifting);
    this.set('bLiftTxt', lifting ? `Lift ${Math.ceil(w.liftoff / TPS)}` : 'Lift off');
    ($('bLift').lastElementChild as HTMLElement).style.width = this.liftHold ? `${Math.min(1, (now - this.liftHold) / LIFT_HOLD_MS) * 100}%` : '0';
  }

  private toast(text: string): void {
    const el = $('toast');
    el.textContent = text;
    el.classList.add('on');
    this.toastAt = performance.now() + 1400;
  }

  private buildTray(): void {
    const box = $('devices');
    for (const def of DEVICES) {
      const b = document.createElement('button');
      b.className = 'dev';
      b.title = def.hint;
      const cv = document.createElement('canvas');
      cv.width = cv.height = 102;
      const c = cv.getContext('2d') as CanvasRenderingContext2D;
      c.setTransform(84, 0, 0, 84, 51, 51);
      deviceIcon(c, def.id, 0.6);
      const name = document.createElement('small');
      name.textContent = def.name.replace(' turret', '').replace('Seismic ', '').replace(' emitter', '').replace('Blast ', '').replace('Arc ', '');
      name.textContent = name.textContent.charAt(0).toUpperCase() + name.textContent.slice(1);
      const cost = document.createElement('em');
      cost.textContent = `\u26a1${def.power}`;
      b.append(cv, name, cost);
      b.addEventListener('click', () => this.pickDevice(def.id));
      box.append(b);
      this.devButtons.set(def.id, b);
    }
    this.removeButton = document.createElement('button');
    this.removeButton.className = 'dev remove';
    this.removeButton.style.display = 'none';
    this.removeButton.innerHTML = '<small id="bRemoveTxt" style="font-size:14px;margin:auto"></small>';
    this.removeButton.addEventListener('click', () => {
      if (this.ui.selected >= 0) this.cmd({ k: 'remove', tile: this.ui.selected });
      this.ui.selected = -1;
    });
    $('tray').insertBefore(this.removeButton, $('actions'));
    for (const id of ['bScan', 'bRecall', 'bSpeed', 'bPause', 'bLift']) ($(id).firstElementChild as HTMLElement).id = `${id}Txt`;
  }

  /** Tap a tile then a device, or a device then a tile. Both orders work. */
  private pickDevice(id: string): void {
    this.sound.unlock();
    if (this.screen !== 'play') return;
    const w = this.world;
    const sel = this.ui.selected;
    if (sel >= 0 && w.deviceAt[sel] < 0) {
      const err = w.placeError(sel, id);
      if (err) return this.toast(err);
      this.cmd({ k: 'place', tile: sel, dev: id });
      this.ui.selected = -1;
      this.ui.armed = null;
      return;
    }
    this.ui.armed = this.ui.armed === id ? null : id;
    if (this.ui.armed) this.toast(`${deviceDef(id).name}: tap a tunnel tile`);
  }

  // ------------------------------------------------------------------ input

  private resize(): void {
    const r = $('stage').getBoundingClientRect();
    this.renderer.resize(r.width, r.height);
  }

  private bindInput(): void {
    const cv = this.renderer.canvas;
    const at = (e: PointerEvent): { x: number; y: number } => {
      const r = cv.getBoundingClientRect();
      return { x: e.clientX - r.left, y: e.clientY - r.top };
    };
    cv.addEventListener('pointerdown', (e) => {
      this.sound.unlock();
      if (this.screen !== 'play' || this.world.phase !== 'play' || this.ptr) return;
      cv.setPointerCapture(e.pointerId);
      const p = at(e);
      const ptr = { id: e.pointerId, x: p.x, y: p.y, moved: false, touch: e.pointerType !== 'mouse', long: 0, fired: false, dead: false };
      ptr.long = window.setTimeout(() => this.longPress(ptr), 450);
      this.ptr = ptr;
    });
    cv.addEventListener('pointermove', (e) => {
      const ptr = this.ptr;
      if (!ptr || e.pointerId !== ptr.id) return;
      const p = at(e);
      if (!ptr.moved && Math.hypot(p.x - ptr.x, p.y - ptr.y) > 7) {
        ptr.moved = true;
        clearTimeout(ptr.long);
        if (!ptr.fired) this.startStroke(ptr);
      }
      if (ptr.moved && !ptr.dead && !ptr.fired) {
        const t = this.renderer.toTile(p.x, p.y);
        this.extendStroke(Math.floor(t.x), Math.floor(t.y));
        const head = this.ui.stroke[this.ui.stroke.length - 1];
        this.ui.loupe = ptr.touch && this.settings.loupe && head !== undefined
          ? { tx: xOf(head) + 0.5, ty: yOf(head) + 0.5, px: p.x, py: p.y }
          : null;
      }
    });
    const end = (e: PointerEvent, cancelled: boolean): void => {
      const ptr = this.ptr;
      if (!ptr || e.pointerId !== ptr.id) return;
      clearTimeout(ptr.long);
      this.ptr = null;
      const stroke = this.ui.stroke;
      this.ui.stroke = [];
      this.ui.loupe = null;
      if (cancelled || ptr.fired) return;
      if (ptr.moved) {
        if (stroke.length > 1) {
          this.cmd({ k: 'plan', tiles: stroke });
          this.ui.selected = -1;
          this.ui.armed = null;
        }
      } else {
        this.tap(ptr.x, ptr.y);
      }
    };
    cv.addEventListener('pointerup', (e) => end(e, false));
    cv.addEventListener('pointercancel', (e) => end(e, true));
    cv.addEventListener('contextmenu', (e) => e.preventDefault());

    $('bScan').addEventListener('click', () => this.play(() => (this.world.scanCd > 0 ? this.toast('Scanner recharging') : this.cmd({ k: 'scan' }))));
    $('bRecall').addEventListener('click', () => this.play(() => this.cmd({ k: 'recall' })));
    $('bSpeed').addEventListener('click', () => this.play(() => {
      if (this.world.waveActive()) return this.toast('Normal speed during a wave');
      this.speed = this.speed === 1 ? 2 : 1;
    }));
    $('bPause').addEventListener('click', () => this.play(() => this.setPaused(!this.paused)));
    const lift = $('bLift');
    lift.addEventListener('pointerdown', () => this.play(() => {
      if (this.world.liftoff < 0) this.liftHold = performance.now();
    }));
    for (const type of ['pointerup', 'pointerleave', 'pointercancel']) {
      lift.addEventListener(type, () => {
        if (this.liftHold) this.toast('Hold to lift off');
        this.liftHold = 0;
      });
    }
    window.addEventListener('keydown', (e) => {
      if (this.screen !== 'play') return;
      if (e.code === 'Space') {
        e.preventDefault();
        this.setPaused(!this.paused);
      } else if (e.key >= '1' && e.key <= String(DEVICES.length)) this.pickDevice(DEVICES[Number(e.key) - 1].id);
      else if (e.key === 's') this.cmd({ k: 'scan' });
      else if (e.key === 'r') this.cmd({ k: 'recall' });
      else if (e.key === 'Escape') {
        this.ui.armed = null;
        this.ui.selected = -1;
      }
    });
  }

  private play(fn: () => void): void {
    this.sound.unlock();
    if (this.screen === 'play' && this.world.phase === 'play') fn();
  }

  /** A stroke may start on a connected tunnel tile or on an existing plan. */
  private isAnchor(tile: number): boolean {
    const w = this.world;
    return (w.tiles[tile] === T.OPEN && w.isConnected(tile)) || w.planned[tile] > 0;
  }

  /** The tile nearest a point (in CSS pixels) that passes a test, or -1. */
  private snap(px: number, py: number, radius: number, ok: (tile: number) => boolean): number {
    const p = this.renderer.toTile(px, py);
    let best = -1;
    let bestD = radius * radius;
    const r = Math.ceil(radius);
    for (let y = Math.floor(p.y) - r; y <= Math.floor(p.y) + r; y++) {
      for (let x = Math.floor(p.x) - r; x <= Math.floor(p.x) + r; x++) {
        if (!inBounds(x, y)) continue;
        const d = (x + 0.5 - p.x) ** 2 + (y + 0.5 - p.y) ** 2;
        if (d < bestD && ok(idx(x, y))) {
          bestD = d;
          best = idx(x, y);
        }
      }
    }
    return best;
  }

  private startStroke(ptr: { x: number; y: number; dead: boolean }): void {
    // Fingers are imprecise: begin from the nearest tunnel or plan tile.
    const anchor = this.snap(ptr.x, ptr.y, 2.6, (t) => this.isAnchor(t));
    if (anchor < 0) {
      ptr.dead = true;
      this.toast('Start from a tunnel');
      return;
    }
    this.ui.stroke = [anchor];
    const p = this.renderer.toTile(ptr.x, ptr.y);
    this.extendStroke(Math.floor(p.x), Math.floor(p.y));
  }

  /** Grows the stroke one grid step at a time toward a target cell. */
  private extendStroke(tx: number, ty: number): void {
    const stroke = this.ui.stroke;
    const w = this.world;
    if (!stroke.length) return;
    tx = Math.max(0, Math.min(W - 1, tx));
    ty = Math.max(0, Math.min(H - 1, ty));
    for (let guard = 0; guard < 120; guard++) {
      const last = stroke[stroke.length - 1];
      const dx = tx - xOf(last);
      const dy = ty - yOf(last);
      if (dx === 0 && dy === 0) break;
      const horizontal = Math.abs(dx) >= Math.abs(dy);
      const next = horizontal ? last + Math.sign(dx) : last + Math.sign(dy) * W;
      if (stroke.length >= 2 && next === stroke[stroke.length - 2]) {
        stroke.pop(); // Dragging back along the path erases it.
        continue;
      }
      const seen = stroke.indexOf(next);
      if (seen >= 0) {
        stroke.length = seen + 1;
        continue;
      }
      if (next < 0 || next >= N || w.tiles[next] === T.VOID || (w.tiles[next] === T.NEST && w.revealed[next])) break;
      if (stroke.length >= 240) break;
      stroke.push(next);
    }
  }

  private tap(px: number, py: number): void {
    const w = this.world;
    if (this.ui.armed) {
      const dev = this.ui.armed;
      const tile = this.snap(px, py, 1.6, (t) => !w.placeError(t, dev));
      if (tile >= 0) {
        this.cmd({ k: 'place', tile, dev });
        this.ui.armed = null;
        this.ui.selected = -1;
      } else {
        const p = this.renderer.toTile(px, py);
        const cell = inBounds(Math.floor(p.x), Math.floor(p.y)) ? idx(Math.floor(p.x), Math.floor(p.y)) : -1;
        this.toast((cell >= 0 && w.placeError(cell, dev)) || 'Needs an open tunnel');
      }
      return;
    }
    const device = this.snap(px, py, 1.1, (t) => w.deviceAt[t] >= 0);
    if (device >= 0) {
      this.ui.selected = this.ui.selected === device ? -1 : device;
      return;
    }
    const planned = this.snap(px, py, 0.9, (t) => w.planned[t] > 0);
    if (planned >= 0) {
      this.cmd({ k: 'cancel', tile: planned });
      return;
    }
    const open = this.snap(px, py, 1.3, (t) => w.tiles[t] === T.OPEN && w.isConnected(t) && w.nestAt[t] < 0 && t !== w.entrance);
    this.ui.selected = open >= 0 && open !== this.ui.selected ? open : -1;
  }

  private longPress(ptr: { x: number; y: number; fired: boolean }): void {
    const w = this.world;
    const device = this.snap(ptr.x, ptr.y, 1.1, (t) => w.deviceAt[t] >= 0);
    if (device < 0) return;
    ptr.fired = true;
    this.cmd({ k: 'remove', tile: device });
    this.ui.selected = -1;
    this.toast('Removed. Power refunded');
  }

  // --------------------------------------------------------------- overlays

  private overlay(kind: string, html: string): HTMLElement {
    const el = $('overlay');
    this.overlayKind = kind;
    el.innerHTML = `<div class="card">${html}</div>`;
    el.hidden = false;
    return el;
  }

  private hideOverlay(): void {
    this.overlayKind = '';
    $('overlay').hidden = true;
  }

  private showTitle(saved: SavedRun | null): void {
    const m = this.meta;
    const el = this.overlay('title', `
      <h1 class="logo">HOLLOWS</h1>
      <p class="tag">Every tunnel is a road.</p>
      <ul class="how">
        <li><b>Drag</b> from the shaft to draw tunnels. The drill follows.</li>
        <li>Digging shakes the rock. <b>Nests wake</b> and use your tunnels to reach the rig.</li>
        <li><b>Tap a tunnel tile</b>, then a device. Sentries need straight lanes; coils like junctions.</li>
        <li><b>Hold Lift off</b> to leave with the ore. Stay longer for richer rock.</li>
      </ul>
      ${saved ? '<button class="big" data-a="resume">Resume run</button>' : ''}
      <button class="big ${saved ? 'alt' : ''}" data-a="drop">${saved ? 'New drop' : 'Drop'}</button>
      <div class="opts">
        <button data-a="sound"></button><button data-a="loupe"></button><button data-a="sticky"></button>
      </div>
      <p class="fine">${m.runs ? `Banked ${m.bank} ore over ${m.runs} ${m.runs === 1 ? 'drop' : 'drops'}. Best haul ${m.best}.` : 'Prototype build. Iron asteroid, Prospector rig.'}</p>`);
    const labels = (): void => {
      const s = this.settings;
      const set = (a: string, on: boolean, text: string): void => {
        const b = el.querySelector(`[data-a="${a}"]`) as HTMLElement;
        b.textContent = text;
        b.classList.toggle('on', on);
      };
      set('sound', s.sound, s.sound ? 'Sound on' : 'Sound off');
      set('loupe', s.loupe, s.loupe ? 'Magnifier on' : 'Magnifier off');
      set('sticky', s.sticky, s.sticky ? 'Routes stay' : 'Routes flash');
    };
    labels();
    el.onclick = (e) => {
      const a = (e.target as HTMLElement).closest('[data-a]')?.getAttribute('data-a');
      if (!a) return;
      if (a === 'drop' || a === 'resume') {
        this.sound.unlock();
        this.sound.beep();
        if (a === 'resume' && saved) this.resume(saved);
        else this.newRun();
        return;
      }
      const s = this.settings;
      if (a === 'sound') s.sound = !s.sound;
      if (a === 'loupe') s.loupe = !s.loupe;
      if (a === 'sticky') s.sticky = !s.sticky;
      this.sound.on = s.sound;
      this.renderer.stickyRoutes = s.sticky;
      store(KEY_SET, s);
      labels();
    };
  }

  private showPick(): void {
    const w = this.world;
    const cards = w.offer.map((id, i) => {
      const u = upgradeDef(id);
      return `<button class="pick" data-i="${i}"><i class="fam ${u.family}"></i><div><b>${u.name}</b><span>${u.text}</span></div></button>`;
    }).join('');
    const el = this.overlay('pick', `
      <h2>Wave cleared</h2>
      <p class="sub">Pick one upgrade${this.pickTwo ? ', then a second' : ''}. Amber: ${w.amber}</p>
      <div class="picks">${cards}</div>
      <div class="opts">
        <button data-a="reroll" ${w.amber < 1 ? 'disabled style="opacity:.4"' : ''}>Reroll (1 amber)</button>
        <button data-a="two" class="${this.pickTwo ? 'on' : ''}" ${w.amber < 2 || w.offer.length < 2 ? 'disabled style="opacity:.4"' : ''}>Take two (2 amber)</button>
        <button data-a="skip">Skip</button>
      </div>`);
    el.onclick = (e) => {
      const target = e.target as HTMLElement;
      const pick = target.closest('[data-i]');
      const a = target.closest('[data-a]')?.getAttribute('data-a');
      if (pick) {
        this.cmd({ k: 'pick', i: Number(pick.getAttribute('data-i')), again: this.pickTwo });
        this.pickTwo = false;
      } else if (a === 'reroll') this.cmd({ k: 'reroll' });
      else if (a === 'skip') this.cmd({ k: 'skip' });
      else if (a === 'two') this.pickTwo = !this.pickTwo;
      else return;
      this.drain();
      if (this.world.phase === 'pick') this.showPick();
      else this.hideOverlay();
    };
  }

  private showResults(): void {
    const w = this.world;
    const title = w.result === 'lifted' ? 'Lifted off' : w.result === 'ejected' ? 'Rig ejected' : 'Window closed';
    const sub = w.result === 'lifted'
      ? 'The whole hold made it out.'
      : w.result === 'ejected'
        ? `Hull gone. The escape pod kept ${w.mods.ejectKeepPct}% of the hold.`
        : `The rock drifted out of range. Emergency launch kept ${w.mods.ejectKeepPct}%.`;
    const count = (k: number): string => `<div><b>${w.holdCount[k]}</b>${ORE_NAME[k]}</div>`;
    const el = this.overlay('over', `
      <h2>${title}</h2>
      <p class="sub">${sub}</p>
      <div class="score">${w.banked}</div>
      <p class="sub">ore banked</p>
      <div class="grid">
        ${count(1)}${count(2)}${count(3)}
        <div><b>${w.stats.waves}</b>nests cleared</div>
        <div><b>${w.stats.dug}</b>tiles dug</div>
        <div><b>${w.stats.kills}</b>sleepers</div>
      </div>
      <button class="big" data-a="again">Drop again</button>
      <p class="fine">Total banked ${this.meta.bank}. Best haul ${this.meta.best}. Seed ${w.cfg.seed}.</p>`);
    el.onclick = (e) => {
      if ((e.target as HTMLElement).closest('[data-a="again"]')) this.newRun();
    };
  }
}

// A republish of the page reloads it for anyone who has it open; when the
// host offers a snapshot hook, the run in progress is handed across.
interface Hot {
  snapshot?: (fn: () => unknown) => void;
  ready?: (fn: (data: { run?: SavedRun } | undefined) => void) => void;
  data?: { run?: SavedRun };
}
const hot = (window as unknown as { claude?: { hot?: Hot } }).claude?.hot;
let game: Game | null = null;
const start = (data?: { run?: SavedRun }): void => {
  if (game) return;
  game = new Game(data?.run ?? null);
  (window as unknown as { hollows: Game }).hollows = game;
};
hot?.snapshot?.(() => ({ run: game?.currentRun() ?? undefined }));
if (hot?.ready) hot.ready(start);
else start(hot?.data);
