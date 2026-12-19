// Every sprite is drawn by code, in tile units (1 = one grid tile), so the
// same art scales from a small phone to an iPad. The look is flat shapes,
// chunky dark outlines and big eyes: warm orange and yellow for the player's
// equipment, cool green and cyan for sleepers. Friend and foe never share a hue.

import type { EnemyLook } from '../sim/content.ts';

export type Ctx = CanvasRenderingContext2D;

export const OUTLINE = '#170d12';
export const ORANGE = '#ff9a3c';
export const ORANGE_DARK = '#d96a1d';
export const YELLOW = '#ffd23f';
export const METAL = '#544c66';
export const METAL_LIGHT = '#cfc8dc';
export const ORE_COLORS = ['', '#dccbbd', '#7b93ff', '#fff3ae'];
export const ORE_SHADE = ['', '#8f7a6c', '#3c4fd0', '#ff8ad8'];
export const AMBER = '#ffb300';
export const GAS = '#b98cff';

const LW = 0.09;
const TAU = Math.PI * 2;

function outline(c: Ctx, w = LW): void {
  c.lineWidth = w;
  c.strokeStyle = OUTLINE;
  c.lineJoin = 'round';
  c.stroke();
}

export function blob(c: Ctx, x: number, y: number, r: number, fill: string, w = LW): void {
  c.beginPath();
  c.arc(x, y, r, 0, TAU);
  c.fillStyle = fill;
  c.fill();
  outline(c, w);
}

export function eye(c: Ctx, x: number, y: number, r: number, lookX: number, lookY: number, lid = 0): void {
  c.beginPath();
  c.arc(x, y, r, 0, TAU);
  c.fillStyle = '#ffffff';
  c.fill();
  outline(c, LW * 0.7);
  c.beginPath();
  c.arc(x + lookX * r * 0.4, y + lookY * r * 0.4, r * 0.52, 0, TAU);
  c.fillStyle = OUTLINE;
  c.fill();
  if (lid > 0) {
    // An angry or sleepy eyelid: a filled chord across the top of the eye.
    c.beginPath();
    c.arc(x, y, r * 1.05, Math.PI * (1.05 + lid * 0.2), Math.PI * (1.95 - lid * 0.2));
    c.closePath();
    c.fillStyle = OUTLINE;
    c.fill();
  }
}

function rr(c: Ctx, x: number, y: number, w: number, h: number, r: number): void {
  c.beginPath();
  c.roundRect(x, y, w, h, r);
}

// ----------------------------------------------------------------------- ore

/** Ore differs by shape as well as color: nugget, diamond, star. */
export function oreGem(c: Ctx, x: number, y: number, kind: number, r: number, t = 0): void {
  c.save();
  c.translate(x, y);
  if (kind === 1) {
    c.rotate(0.3);
    rr(c, -r, -r * 0.8, r * 2, r * 1.6, r * 0.45);
    c.fillStyle = ORE_COLORS[1];
    c.fill();
    outline(c, LW * 0.8);
    c.fillStyle = ORE_SHADE[1];
    c.fillRect(-r * 0.2, 0, r * 0.9, r * 0.35);
  } else if (kind === 2) {
    c.beginPath();
    c.moveTo(0, -r * 1.2);
    c.lineTo(r, 0);
    c.lineTo(0, r * 1.2);
    c.lineTo(-r, 0);
    c.closePath();
    c.fillStyle = ORE_COLORS[2];
    c.fill();
    outline(c, LW * 0.8);
    c.beginPath();
    c.moveTo(0, -r * 1.2);
    c.lineTo(r, 0);
    c.lineTo(0, 0);
    c.closePath();
    c.fillStyle = '#b9c6ff';
    c.fill();
  } else {
    const pulse = 1 + 0.08 * Math.sin(t * 4 + x * 3);
    c.beginPath();
    for (let i = 0; i < 10; i++) {
      const a = (i / 10) * TAU - Math.PI / 2;
      const rad = (i % 2 ? r * 0.55 : r * 1.3) * pulse;
      c.lineTo(Math.cos(a) * rad, Math.sin(a) * rad);
    }
    c.closePath();
    c.fillStyle = ORE_SHADE[3];
    c.globalAlpha = 0.35;
    c.fill();
    c.globalAlpha = 1;
    c.scale(0.8, 0.8);
    c.fillStyle = ORE_COLORS[3];
    c.fill();
    outline(c, LW);
  }
  c.restore();
}

export function amberGem(c: Ctx, x: number, y: number, r: number): void {
  c.save();
  c.translate(x, y);
  c.beginPath();
  c.moveTo(-r * 0.6, -r);
  c.lineTo(r * 0.6, -r);
  c.lineTo(r, 0);
  c.lineTo(0, r * 1.1);
  c.lineTo(-r, 0);
  c.closePath();
  c.fillStyle = AMBER;
  c.fill();
  outline(c);
  c.beginPath();
  c.moveTo(-r * 0.6, -r);
  c.lineTo(r * 0.6, -r);
  c.lineTo(0, -r * 0.2);
  c.closePath();
  c.fillStyle = '#ffe08a';
  c.fill();
  c.restore();
}

// ---------------------------------------------------------------------- bots

export function drillBot(c: Ctx, x: number, y: number, dirX: number, dirY: number, digging: boolean, t: number): void {
  c.save();
  const shake = digging ? 0.04 : 0;
  c.translate(x + Math.sin(t * 60) * shake, y + Math.cos(t * 47) * shake);
  const a = Math.atan2(dirY, dirX);
  // Treads.
  c.save();
  c.rotate(a);
  c.fillStyle = METAL;
  rr(c, -0.34, -0.42, 0.62, 0.2, 0.08);
  c.fill();
  outline(c, LW * 0.7);
  rr(c, -0.34, 0.22, 0.62, 0.2, 0.08);
  c.fill();
  outline(c, LW * 0.7);
  // Drill bit: a striped cone that spins while digging.
  c.beginPath();
  c.moveTo(0.2, -0.26);
  c.lineTo(0.78, 0);
  c.lineTo(0.2, 0.26);
  c.closePath();
  c.fillStyle = METAL_LIGHT;
  c.fill();
  outline(c);
  c.save();
  c.clip();
  c.strokeStyle = METAL;
  c.lineWidth = 0.07;
  const spin = digging ? (t * 9) % 0.2 : 0;
  for (let k = -1; k < 5; k++) {
    c.beginPath();
    c.moveTo(0.14 + k * 0.2 + spin, -0.3);
    c.lineTo(0.3 + k * 0.2 + spin, 0.3);
    c.stroke();
  }
  c.restore();
  c.restore();
  // Body.
  blob(c, 0, 0, 0.36, ORANGE);
  c.beginPath();
  c.arc(-0.06, -0.1, 0.2, Math.PI, Math.PI * 1.7);
  c.strokeStyle = '#ffd3a1';
  c.lineWidth = 0.07;
  c.stroke();
  const ex = dirX * 0.1;
  const ey = dirY * 0.1;
  eye(c, -0.14 + ex, -0.04 + ey, 0.13, dirX, dirY);
  eye(c, 0.14 + ex, -0.04 + ey, 0.13, dirX, dirY);
  c.restore();
}

export function hauler(c: Ctx, x: number, y: number, dirX: number, load: number[], t: number): void {
  c.save();
  c.translate(x, y + Math.sin(t * 12 + x) * 0.015);
  const face = dirX < 0 ? -1 : 1;
  // Wheels.
  blob(c, -0.22, 0.26, 0.13, METAL, LW * 0.7);
  blob(c, 0.22, 0.26, 0.13, METAL, LW * 0.7);
  // Cargo sits in the hopper.
  for (let i = 0; i < Math.min(load.length, 8); i++) {
    oreGem(c, -0.2 + (i % 4) * 0.13, -0.3 - ((i / 4) | 0) * 0.14, load[i], 0.11, t);
  }
  rr(c, -0.4, -0.22, 0.8, 0.46, 0.14);
  c.fillStyle = YELLOW;
  c.fill();
  outline(c);
  c.fillStyle = '#fff1a8';
  c.fillRect(-0.3, -0.16, 0.6, 0.07);
  eye(c, face * 0.2, 0.02, 0.11, face, 0);
  eye(c, face * -0.02, 0.02, 0.11, face, 0);
  c.restore();
}

// ----------------------------------------------------------------------- rig

export interface RigPose {
  t: number;
  hullFrac: number;
  gunFlash: number;
  gunAngle: number;
  thrust: number;
  lift: number;
  alarm: boolean;
}

/** The lander. (x, y) is the top center of the entrance tile. */
export function rig(c: Ctx, x: number, y: number, p: RigPose): void {
  c.save();
  c.translate(x + (p.thrust > 0 ? Math.sin(p.t * 70) * 0.03 * p.thrust : 0), y - p.lift);
  // Legs and feet.
  c.strokeStyle = OUTLINE;
  c.lineCap = 'round';
  for (const s of [-1, 1]) {
    c.lineWidth = 0.3;
    c.strokeStyle = OUTLINE;
    c.beginPath();
    c.moveTo(s * 1.1, -1.2);
    c.lineTo(s * 2.1, -0.12);
    c.stroke();
    c.lineWidth = 0.14;
    c.strokeStyle = METAL_LIGHT;
    c.stroke();
    rr(c, s * 2.1 - 0.42, -0.2, 0.84, 0.22, 0.1);
    c.fillStyle = METAL;
    c.fill();
    outline(c);
  }
  // Thruster bells and flame.
  for (const s of [-0.8, 0.8]) {
    if (p.thrust > 0) {
      const len = (0.7 + Math.sin(p.t * 40 + s) * 0.2) * p.thrust;
      c.beginPath();
      c.moveTo(s - 0.22, -0.9);
      c.quadraticCurveTo(s, -0.9 + len * 2.2, s + 0.22, -0.9);
      c.fillStyle = YELLOW;
      c.fill();
      c.beginPath();
      c.moveTo(s - 0.12, -0.9);
      c.quadraticCurveTo(s, -0.9 + len * 1.3, s + 0.12, -0.9);
      c.fillStyle = '#ffffff';
      c.fill();
    }
    c.beginPath();
    c.moveTo(s - 0.2, -1.25);
    c.lineTo(s + 0.2, -1.25);
    c.lineTo(s + 0.32, -0.88);
    c.lineTo(s - 0.32, -0.88);
    c.closePath();
    c.fillStyle = METAL;
    c.fill();
    outline(c);
  }
  // Gun under the hull, pointing into the shaft.
  c.save();
  c.translate(0, -1.05);
  c.rotate(p.gunAngle);
  rr(c, -0.13, 0, 0.26, 0.85, 0.08);
  c.fillStyle = METAL_LIGHT;
  c.fill();
  outline(c);
  if (p.gunFlash > 0) {
    c.beginPath();
    c.arc(0, 1.0, 0.3 * p.gunFlash, 0, TAU);
    c.fillStyle = '#fff6c9';
    c.fill();
  }
  c.restore();
  // Hull.
  c.beginPath();
  c.moveTo(-1.5, -1.2);
  c.lineTo(-1.75, -2.2);
  c.quadraticCurveTo(-1.7, -3.5, 0, -3.55);
  c.quadraticCurveTo(1.7, -3.5, 1.75, -2.2);
  c.lineTo(1.5, -1.2);
  c.closePath();
  c.fillStyle = ORANGE;
  c.fill();
  outline(c, 0.13);
  // Belly stripe and highlight.
  c.save();
  c.clip();
  c.fillStyle = ORANGE_DARK;
  c.fillRect(-2, -1.75, 4, 0.6);
  c.fillStyle = YELLOW;
  for (let k = -5; k < 6; k++) {
    c.beginPath();
    c.moveTo(k * 0.5, -1.72);
    c.lineTo(k * 0.5 + 0.25, -1.72);
    c.lineTo(k * 0.5 + 0.05, -1.4);
    c.lineTo(k * 0.5 - 0.2, -1.4);
    c.fill();
  }
  c.fillStyle = 'rgba(255,255,255,0.22)';
  c.beginPath();
  c.ellipse(-0.7, -3.0, 0.7, 0.28, -0.4, 0, TAU);
  c.fill();
  c.restore();
  // The assistant's window: one big eye that watches the tunnels.
  const blink = Math.sin(p.t * 0.9) > 0.985 ? 0.9 : 0;
  c.beginPath();
  c.arc(0, -2.45, 0.62, 0, TAU);
  c.fillStyle = p.alarm ? '#ff5a4d' : '#2b2440';
  c.fill();
  outline(c, 0.12);
  c.beginPath();
  c.ellipse(0, -2.45, 0.4, 0.4 * (1 - blink), 0, 0, TAU);
  c.fillStyle = p.alarm ? '#ffe0dc' : '#ffe9a3';
  c.fill();
  c.beginPath();
  c.arc(0, -2.36, 0.17 * (1 - blink), 0, TAU);
  c.fillStyle = OUTLINE;
  c.fill();
  // Antenna with a blinking light.
  c.lineWidth = 0.09;
  c.strokeStyle = OUTLINE;
  c.beginPath();
  c.moveTo(1.0, -3.3);
  c.lineTo(1.35, -4.25);
  c.stroke();
  blob(c, 1.37, -4.3, 0.15, Math.sin(p.t * 5) > 0 ? '#ff5a4d' : '#7a2a26', 0.07);
  // Damage: scorch marks as the hull drops.
  if (p.hullFrac < 0.6) {
    c.fillStyle = 'rgba(23,13,18,0.55)';
    c.beginPath();
    c.arc(-1.05, -1.95, 0.22, 0, TAU);
    c.fill();
  }
  if (p.hullFrac < 0.3) {
    c.fillStyle = 'rgba(23,13,18,0.55)';
    c.beginPath();
    c.arc(1.0, -2.7, 0.3, 0, TAU);
    c.fill();
  }
  c.restore();
}

// ------------------------------------------------------------------- devices

export function sentry(c: Ctx, x: number, y: number, angle: number, flash: number): void {
  c.save();
  c.translate(x, y);
  blob(c, 0, 0, 0.4, METAL);
  c.rotate(angle);
  rr(c, 0.05, -0.11, 0.58, 0.22, 0.06);
  c.fillStyle = METAL_LIGHT;
  c.fill();
  outline(c);
  if (flash > 0) {
    c.beginPath();
    c.arc(0.78, 0, 0.26 * flash, 0, TAU);
    c.fillStyle = '#fff6c9';
    c.fill();
  }
  blob(c, 0, 0, 0.25, ORANGE);
  blob(c, 0, 0, 0.09, YELLOW, 0.05);
  c.restore();
}

export function coil(c: Ctx, x: number, y: number, t: number, flash: number): void {
  c.save();
  c.translate(x, y);
  blob(c, 0, 0, 0.4, METAL);
  c.strokeStyle = ORANGE;
  c.lineWidth = 0.09;
  c.beginPath();
  c.arc(0, 0, 0.26, t * 2, t * 2 + Math.PI * 1.4);
  c.stroke();
  blob(c, 0, 0, 0.15 + flash * 0.08, flash > 0 ? '#ffffff' : YELLOW, 0.06);
  c.restore();
}

export function door(c: Ctx, x: number, y: number, hpFrac: number): void {
  c.save();
  c.translate(x, y);
  rr(c, -0.5, -0.5, 1, 1, 0.14);
  c.fillStyle = YELLOW;
  c.fill();
  c.save();
  c.clip();
  c.fillStyle = OUTLINE;
  for (let k = -3; k < 4; k++) {
    c.beginPath();
    c.moveTo(k * 0.36, -0.5);
    c.lineTo(k * 0.36 + 0.18, -0.5);
    c.lineTo(k * 0.36 - 0.32, 0.5);
    c.lineTo(k * 0.36 - 0.5, 0.5);
    c.fill();
  }
  c.restore();
  rr(c, -0.5, -0.5, 1, 1, 0.14);
  outline(c, 0.11);
  rr(c, -0.22, -0.22, 0.44, 0.44, 0.1);
  c.fillStyle = METAL;
  c.fill();
  outline(c, 0.06);
  if (hpFrac < 0.66) {
    c.strokeStyle = OUTLINE;
    c.lineWidth = 0.06;
    c.beginPath();
    c.moveTo(-0.4, -0.3);
    c.lineTo(-0.1, -0.05);
    c.lineTo(-0.3, 0.2);
    if (hpFrac < 0.33) {
      c.moveTo(0.42, 0.35);
      c.lineTo(0.15, 0.1);
      c.lineTo(0.35, -0.2);
    }
    c.stroke();
  }
  c.restore();
}

export function foam(c: Ctx, x: number, y: number, t: number): void {
  c.save();
  c.translate(x, y);
  blob(c, 0, 0, 0.36, METAL);
  blob(c, 0, 0, 0.22, ORANGE, 0.06);
  c.fillStyle = '#fff7e6';
  for (let k = 0; k < 5; k++) {
    const a = t * 1.5 + (k * TAU) / 5;
    const r = 0.3 + 0.1 * Math.sin(t * 3 + k);
    c.beginPath();
    c.arc(Math.cos(a) * r, Math.sin(a) * r, 0.08, 0, TAU);
    c.fill();
  }
  c.restore();
}

export function charge(c: Ctx, x: number, y: number, t: number, frac: number): void {
  c.save();
  c.translate(x, y);
  rr(c, -0.3, -0.34, 0.6, 0.68, 0.12);
  c.fillStyle = '#e8502f';
  c.fill();
  outline(c);
  c.fillStyle = YELLOW;
  c.fillRect(-0.3, -0.08, 0.6, 0.16);
  const fast = 4 + frac * 22;
  blob(c, 0, -0.36, 0.1, Math.sin(t * fast) > 0 ? '#ffffff' : '#7a2a26', 0.05);
  c.restore();
}

/** Small icons for the tray, drawn with the same sprites as the game. */
export function deviceIcon(c: Ctx, id: string, t: number): void {
  if (id === 'sentry') sentry(c, 0, 0, -0.6, 0);
  else if (id === 'coil') coil(c, 0, 0, t, 0);
  else if (id === 'door') door(c, 0, 0, 1);
  else if (id === 'foam') foam(c, 0, 0, t);
  else charge(c, 0, 0.05, 0, 0);
}

// ------------------------------------------------------------------- enemies

export interface EnemyPose {
  /** Head first, then one point per body segment. */
  pts: { x: number; y: number }[];
  dirX: number;
  dirY: number;
  t: number;
  attack: number;
  hurt: number;
  slowed: boolean;
}

export function enemy(c: Ctx, id: string, look: EnemyLook, p: EnemyPose): void {
  const r = look.size * 0.5;
  const head = p.pts[0];
  const perpX = -p.dirY;
  const perpY = p.dirX;
  const body = p.hurt > 0 ? '#ffffff' : look.body;

  // Soft glow: sleepers give off their own light.
  c.globalAlpha = 0.16;
  c.fillStyle = look.body;
  c.beginPath();
  c.arc(head.x, head.y, r * 2.1, 0, TAU);
  c.fill();
  c.globalAlpha = 1;

  if (id === 'screecher') {
    c.strokeStyle = look.accent;
    c.lineWidth = 0.05;
    for (let k = 0; k < 2; k++) {
      const f = (p.t * 1.5 + k * 0.5) % 1;
      c.globalAlpha = 1 - f;
      c.beginPath();
      c.arc(head.x, head.y, r * (1.2 + f * 2), 0, TAU);
      c.stroke();
    }
    c.globalAlpha = 1;
  }

  // Tail to head, so the head draws on top.
  for (let k = p.pts.length - 1; k >= 1; k--) {
    const s = p.pts[k];
    const wob = Math.sin(p.t * 9 + k * 1.3) * r * 0.12;
    const sr = r * (0.92 - (k / p.pts.length) * 0.45);
    // Little legs.
    c.strokeStyle = OUTLINE;
    c.lineWidth = LW * 0.8;
    const kick = Math.sin(p.t * 16 + k * 2) * sr * 0.5;
    c.beginPath();
    c.moveTo(s.x + perpX * sr, s.y + perpY * sr);
    c.lineTo(s.x + perpX * (sr + r * 0.4) + p.dirX * kick, s.y + perpY * (sr + r * 0.4) + p.dirY * kick);
    c.moveTo(s.x - perpX * sr, s.y - perpY * sr);
    c.lineTo(s.x - perpX * (sr + r * 0.4) - p.dirX * kick, s.y - perpY * (sr + r * 0.4) - p.dirY * kick);
    c.stroke();
    blob(c, s.x + perpX * wob, s.y + perpY * wob, sr, body);
  }

  const lunge = p.attack * r * 0.5;
  const hx = head.x + p.dirX * lunge;
  const hy = head.y + p.dirY * lunge;

  if (id === 'matriarch') {
    // A crown of spines.
    c.fillStyle = look.accent;
    for (let k = -2; k <= 2; k++) {
      const a = Math.atan2(p.dirY, p.dirX) + Math.PI + k * 0.45;
      c.beginPath();
      c.moveTo(hx + Math.cos(a - 0.2) * r * 0.8, hy + Math.sin(a - 0.2) * r * 0.8);
      c.lineTo(hx + Math.cos(a) * r * 1.55, hy + Math.sin(a) * r * 1.55);
      c.lineTo(hx + Math.cos(a + 0.2) * r * 0.8, hy + Math.sin(a + 0.2) * r * 0.8);
      c.closePath();
      c.fill();
      outline(c, LW * 0.8);
    }
  }
  if (id === 'sprinter') {
    // Speed streaks.
    c.strokeStyle = look.accent;
    c.lineWidth = 0.05;
    c.globalAlpha = 0.7;
    for (const s of [-1, 1]) {
      c.beginPath();
      c.moveTo(hx + perpX * r * 0.7 * s - p.dirX * r, hy + perpY * r * 0.7 * s - p.dirY * r);
      c.lineTo(hx + perpX * r * 0.7 * s - p.dirX * r * 2.6, hy + perpY * r * 0.7 * s - p.dirY * r * 2.6);
      c.stroke();
    }
    c.globalAlpha = 1;
  }

  blob(c, hx, hy, r, body);

  if (id === 'shellback') {
    // An armored dome over the front.
    const a = Math.atan2(p.dirY, p.dirX);
    c.beginPath();
    c.arc(hx, hy, r * 1.12, a - 1.25, a + 1.25);
    c.arc(hx, hy, r * 0.55, a + 1.25, a - 1.25, true);
    c.closePath();
    c.fillStyle = '#0f6f66';
    c.fill();
    outline(c);
    c.strokeStyle = look.accent;
    c.lineWidth = 0.05;
    c.beginPath();
    c.arc(hx, hy, r * 0.86, a - 0.9, a + 0.9);
    c.stroke();
  } else if (id === 'carrier') {
    // A swollen sac with something moving inside.
    c.fillStyle = look.accent;
    c.globalAlpha = 0.75;
    for (let k = 0; k < 5; k++) {
      const a = p.t * 2 + k * 1.3;
      c.beginPath();
      c.arc(hx + Math.cos(a) * r * 0.45, hy + Math.sin(a * 1.3) * r * 0.45, r * 0.16, 0, TAU);
      c.fill();
    }
    c.globalAlpha = 1;
  } else {
    // Belly highlight.
    c.beginPath();
    c.arc(hx - r * 0.2, hy - r * 0.25, r * 0.5, Math.PI, Math.PI * 1.6);
    c.strokeStyle = look.accent;
    c.lineWidth = LW * 0.8;
    c.stroke();
  }

  // Face.
  const er = r * (id === 'swarmling' ? 0.5 : 0.36);
  const fx = hx + p.dirX * r * 0.3;
  const fy = hy + p.dirY * r * 0.3;
  const lid = p.attack > 0 || id === 'stalker' || id === 'matriarch' ? 0.7 : 0;
  if (id === 'swarmling' || id === 'stalker') {
    eye(c, fx, fy, er * (id === 'stalker' ? 1.3 : 1), p.dirX, p.dirY, lid);
  } else {
    eye(c, fx + perpX * r * 0.42, fy + perpY * r * 0.42, er, p.dirX, p.dirY, lid);
    eye(c, fx - perpX * r * 0.42, fy - perpY * r * 0.42, er, p.dirX, p.dirY, lid);
  }
  if (id === 'gnawer' || id === 'matriarch') {
    // Teeth.
    c.fillStyle = '#ffffff';
    for (const s of [-1, 1]) {
      const bx = hx + p.dirX * r * 0.85 + perpX * r * 0.3 * s;
      const by = hy + p.dirY * r * 0.85 + perpY * r * 0.3 * s;
      c.beginPath();
      c.moveTo(bx + perpX * r * 0.16, by + perpY * r * 0.16);
      c.lineTo(bx + p.dirX * r * 0.45, by + p.dirY * r * 0.45);
      c.lineTo(bx - perpX * r * 0.16, by - perpY * r * 0.16);
      c.closePath();
      c.fill();
      outline(c, LW * 0.6);
    }
  }
  if (id === 'spitter') {
    blob(c, hx + p.dirX * r * 1.05, hy + p.dirY * r * 1.05, r * 0.3, look.accent, LW * 0.7);
  }
  if (id === 'rustmite') {
    c.strokeStyle = OUTLINE;
    c.lineWidth = LW;
    for (const s of [-1, 1]) {
      c.beginPath();
      c.moveTo(hx + perpX * r * 0.6 * s + p.dirX * r * 0.6, hy + perpY * r * 0.6 * s + p.dirY * r * 0.6);
      c.lineTo(hx + perpX * r * 0.25 * s + p.dirX * r * 1.5, hy + perpY * r * 0.25 * s + p.dirY * r * 1.5);
      c.stroke();
    }
  }
  if (p.slowed) {
    c.fillStyle = 'rgba(255,247,230,0.8)';
    for (let k = 0; k < 3; k++) {
      c.beginPath();
      c.arc(hx + Math.cos(k * 2.1 + p.t) * r * 0.8, hy + Math.sin(k * 2.1 + p.t) * r * 0.8, r * 0.22, 0, TAU);
      c.fill();
    }
  }
}

/** A sleeping nest: a pod of eggs that breathes, with one eye half open. */
export function nestPod(c: Ctx, x: number, y: number, t: number, core: boolean, stirring: boolean): void {
  c.save();
  c.translate(x, y);
  const breathe = 1 + Math.sin(t * (stirring ? 9 : 1.6)) * (stirring ? 0.06 : 0.03);
  c.scale(breathe, breathe);
  c.globalAlpha = 0.22;
  c.fillStyle = '#3fe0a0';
  c.beginPath();
  c.arc(0, 0, 2.0, 0, TAU);
  c.fill();
  c.globalAlpha = 1;
  blob(c, 0, 0, 1.38, '#12332f', 0.12);
  const eggs = core ? 7 : 5;
  for (let k = 0; k < eggs; k++) {
    const a = (k / eggs) * TAU + 0.4;
    const glow = 0.5 + 0.5 * Math.sin(t * 2 + k * 1.7);
    blob(c, Math.cos(a) * 0.78, Math.sin(a) * 0.78, 0.3, glow > 0.5 ? '#5ff0c0' : '#2fb894', 0.07);
  }
  blob(c, 0, 0, 0.46, core ? '#b4ffe6' : '#7ce8d8', 0.08);
  eye(c, 0, 0, 0.3, 0, 0.4, stirring ? 0 : 1.6);
  c.restore();
}
