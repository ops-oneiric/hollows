// Placeholder sound: a few synthesized cues so the prototype can be played by
// ear. Every cue has a visual twin, so the game is fully playable muted.
// Final audio is a contracted job (about 80 effects); this is a stand-in.

import { T } from '../sim/consts.ts';
import type { SimEvent } from '../sim/world.ts';

export class Sound {
  on = true;
  private ctx: AudioContext | null = null;
  private last = new Map<string, number>();

  /** Must be called from a tap: browsers only start audio on a gesture. */
  unlock(): void {
    if (!this.on) return;
    if (this.ctx) {
      if (this.ctx.state === 'suspended') void this.ctx.resume().catch(() => undefined);
      return;
    }
    try {
      this.ctx = new AudioContext();
    } catch {
      this.ctx = null;
    }
  }

  private gate(key: string, gapMs: number): boolean {
    const now = performance.now();
    if (now - (this.last.get(key) ?? -1e9) < gapMs) return false;
    this.last.set(key, now);
    return true;
  }

  private tone(freq: number, dur: number, type: OscillatorType, vol: number, slideTo = 0, delay = 0): void {
    const ctx = this.ctx;
    if (!ctx || !this.on) return;
    const t0 = ctx.currentTime + delay;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, t0);
    if (slideTo) osc.frequency.exponentialRampToValueAtTime(slideTo, t0 + dur);
    gain.gain.setValueAtTime(vol, t0);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    osc.connect(gain).connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + dur + 0.02);
  }

  play(ev: SimEvent): void {
    if (!this.ctx || !this.on) return;
    switch (ev.e) {
      case 'dig':
        // Pitch changes with rock type.
        if (this.gate('dig', 60)) this.tone(ev.was === T.HARD ? 90 : ev.was === T.REGOLITH ? 220 : 150, 0.07, 'square', 0.03, 60);
        break;
      case 'ore':
        this.tone(660, 0.08, 'triangle', 0.05);
        break;
      case 'bank':
        // Higher for rarer ore.
        if (this.gate('bank', 50)) this.tone(520 + ev.kind * 220, 0.14, 'triangle', 0.07, 880 + ev.kind * 260);
        break;
      case 'wake':
        this.tone(140, 0.5, 'sawtooth', 0.09, 50);
        this.tone(900, 0.25, 'square', 0.04, 300, 0.12);
        break;
      case 'connect':
        this.tone(300, 0.3, 'sawtooth', 0.05, 600);
        break;
      case 'cleared':
        this.tone(523, 0.12, 'triangle', 0.07);
        this.tone(659, 0.12, 'triangle', 0.07, 0, 0.1);
        this.tone(784, 0.2, 'triangle', 0.07, 0, 0.2);
        break;
      case 'shot':
        if (this.gate('shot', 70)) this.tone(ev.gun ? 500 : 720, 0.05, 'square', 0.025, 200);
        break;
      case 'zap':
        if (this.gate('zap', 120)) this.tone(1200, 0.1, 'sawtooth', 0.03, 300);
        break;
      case 'die':
        if (this.gate('die', 40)) this.tone(400, 0.09, 'sine', 0.05, 90);
        break;
      case 'hull':
        if (this.gate('hull', 150)) this.tone(180, 0.18, 'square', 0.07, 120);
        break;
      case 'gas':
      case 'collapse':
        this.tone(80, 0.5, 'sawtooth', 0.12, 30);
        break;
      case 'devlost':
      case 'botlost':
        this.tone(300, 0.3, 'square', 0.06, 60);
        break;
      case 'scan':
        this.tone(500, 0.4, 'sine', 0.05, 1500);
        break;
      case 'upgrade':
        this.tone(660, 0.1, 'triangle', 0.06);
        this.tone(990, 0.2, 'triangle', 0.06, 0, 0.09);
        break;
      case 'liftoff':
        this.tone(60, 1.5, 'sawtooth', 0.08, 200);
        break;
      default:
        break;
    }
  }

  beep(): void {
    this.tone(880, 0.08, 'square', 0.04);
  }
}
