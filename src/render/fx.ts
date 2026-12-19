// Short-lived visual effects. Render-only: nothing here feeds back into the
// simulation, so it is free to use Math.random.

import type { Ctx } from './sprites.ts';

interface Particle { x: number; y: number; vx: number; vy: number; life: number; max: number; r: number; color: string }
interface Tracer { x1: number; y1: number; x2: number; y2: number; life: number; max: number; color: string; w: number }
interface Ring { x: number; y: number; r0: number; r1: number; life: number; max: number; color: string; w: number }
interface Label { x: number; y: number; text: string; life: number; max: number; color: string; size: number }

export class Fx {
  particles: Particle[] = [];
  tracers: Tracer[] = [];
  rings: Ring[] = [];
  labels: Label[] = [];
  shake = 0;

  burst(x: number, y: number, n: number, color: string, speed = 2.5, r = 0.12, life = 0.5): void {
    if (this.particles.length > 400) return;
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2;
      const v = speed * (0.3 + Math.random() * 0.7);
      this.particles.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v, life, max: life, r: r * (0.6 + Math.random() * 0.8), color });
    }
  }

  tracer(x1: number, y1: number, x2: number, y2: number, color: string, w = 0.1, life = 0.1): void {
    this.tracers.push({ x1, y1, x2, y2, life, max: life, color, w });
  }

  /** A jagged bolt, for the arc coil. */
  bolt(x1: number, y1: number, x2: number, y2: number, color: string): void {
    let px = x1;
    let py = y1;
    for (let i = 1; i <= 4; i++) {
      const f = i / 4;
      const nx = x1 + (x2 - x1) * f + (i < 4 ? (Math.random() - 0.5) * 0.6 : 0);
      const ny = y1 + (y2 - y1) * f + (i < 4 ? (Math.random() - 0.5) * 0.6 : 0);
      this.tracer(px, py, nx, ny, color, 0.09, 0.14);
      px = nx;
      py = ny;
    }
  }

  ring(x: number, y: number, r0: number, r1: number, color: string, life = 0.4, w = 0.12): void {
    this.rings.push({ x, y, r0, r1, life, max: life, color, w });
  }

  label(x: number, y: number, text: string, color: string, size = 0.9, life = 1.1): void {
    this.labels.push({ x, y, text, life, max: life, color, size });
  }

  update(dt: number): void {
    for (const p of this.particles) {
      p.life -= dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vx *= 0.9;
      p.vy = p.vy * 0.9 + 3 * dt;
    }
    for (const t of this.tracers) t.life -= dt;
    for (const r of this.rings) r.life -= dt;
    for (const l of this.labels) {
      l.life -= dt;
      l.y -= dt * 1.2;
    }
    this.particles = this.particles.filter((p) => p.life > 0);
    this.tracers = this.tracers.filter((p) => p.life > 0);
    this.rings = this.rings.filter((p) => p.life > 0);
    this.labels = this.labels.filter((p) => p.life > 0);
    this.shake = Math.max(0, this.shake - dt * 2.5);
  }

  draw(c: Ctx): void {
    c.lineCap = 'round';
    for (const t of this.tracers) {
      c.globalAlpha = t.life / t.max;
      c.strokeStyle = t.color;
      c.lineWidth = t.w;
      c.beginPath();
      c.moveTo(t.x1, t.y1);
      c.lineTo(t.x2, t.y2);
      c.stroke();
    }
    for (const r of this.rings) {
      const f = 1 - r.life / r.max;
      c.globalAlpha = 1 - f;
      c.strokeStyle = r.color;
      c.lineWidth = r.w;
      c.beginPath();
      c.arc(r.x, r.y, r.r0 + (r.r1 - r.r0) * f, 0, Math.PI * 2);
      c.stroke();
    }
    for (const p of this.particles) {
      c.globalAlpha = Math.min(1, (p.life / p.max) * 1.5);
      c.fillStyle = p.color;
      c.beginPath();
      c.arc(p.x, p.y, p.r, 0, Math.PI * 2);
      c.fill();
    }
    c.globalAlpha = 1;
  }
}
