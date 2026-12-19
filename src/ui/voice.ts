// The rig's onboard assistant: dry one-line comments, and the guided prompts
// of a player's first drop. Tone is blue-collar and wry.

import type { SimEvent, World } from '../sim/world.ts';

const LINES = {
  start: 'Rig down. The rock is yours for ten minutes. Try not to wake it.',
  firstOre: 'Ore in the hold. That is the whole job, really.',
  wake: 'Something woke up. It heard the drilling. So did I.',
  breached: 'You dug into a nest. Bold. Wrong, but bold.',
  core: 'The core is awake. That is the big one.',
  connect: 'They are in your tunnels now. Technically, you built them a road.',
  cleared: 'Nest is quiet. There is amber in the chamber, if you want it.',
  hullHalf: 'Hull at half. I would like to file a complaint.',
  hullLow: 'Hull critical. I am pointing at the lift-off button.',
  late: 'Sixty seconds of window left. The rock does not wait.',
  gas: 'That was a gas pocket. Scans are free, you know.',
  drill: 'Drill bot is gone. A new one in ten seconds. Be nicer to it.',
  hauler: 'We lost a hauler. And whatever it was carrying.',
  tremor: 'Tremor is climbing. The next nest is a light sleeper.',
  liftoff: 'Lift-off sequence started. Anything still in the tunnels stays there.',
  collapse: 'Tunnel collapsed. On purpose, I assume.',
  devlost: 'They ate one of your devices. It was not cheap.',
};
type Key = keyof typeof LINES;

export class Voice {
  private said = new Set<Key>();
  private el: HTMLElement;
  private hideAt = 0;

  constructor(el: HTMLElement) {
    this.el = el;
  }

  reset(): void {
    this.said.clear();
    this.say('start');
  }

  private say(key: Key, repeat = false): void {
    if (!repeat && this.said.has(key)) return;
    this.said.add(key);
    this.el.textContent = LINES[key];
    this.el.classList.add('on');
    this.hideAt = performance.now() + 5000;
  }

  onEvent(ev: SimEvent, w: World): void {
    switch (ev.e) {
      case 'bank': this.say('firstOre'); break;
      case 'wake': this.say(w.nests[ev.nest].core ? 'core' : ev.breached ? 'breached' : 'wake', true); break;
      case 'connect': this.say('connect'); break;
      case 'cleared': this.say('cleared'); break;
      case 'gas': this.say('gas'); break;
      case 'botlost': this.say(ev.drill ? 'drill' : 'hauler', true); break;
      case 'liftoff': this.say('liftoff'); break;
      case 'collapse': this.say('collapse'); break;
      case 'devlost': this.say('devlost'); break;
      default: break;
    }
  }

  update(w: World): void {
    if (w.hull < w.hullMax / 4) this.say('hullLow');
    else if (w.hull < w.hullMax / 2) this.say('hullHalf');
    if (w.windowLeft < 60 * 30) this.say('late');
    const marks = w.thresholds();
    if (w.thresholdIdx < marks.length && w.tremor >= marks[w.thresholdIdx] * 80 && !w.waveActive()) this.say('tremor');
    if (this.hideAt && performance.now() > this.hideAt) {
      this.el.classList.remove('on');
      this.hideAt = 0;
    }
  }
}

/** The five prompts of the guided first drop. */
export class Coach {
  step = -1;
  private el: HTMLElement;
  private steps: { text: string; done: (w: World) => boolean }[] = [
    { text: 'Drag from the glowing shaft to draw a tunnel', done: (w) => w.stats.dug >= 4 },
    { text: 'Dig through ore. The hauler carries it home', done: (w) => w.holdValue() > 0 },
    { text: 'Each mark on the tremor meter wakes a nest', done: (w) => w.thresholdIdx > 0 || w.wavesWoken > 0 },
    { text: 'Tap a tunnel tile, then tap Sentry to defend', done: (w) => w.devices.length > 0 || w.stats.waves > 0 },
    { text: 'Hold LIFT OFF to leave with your haul', done: (w) => w.liftoff >= 0 },
  ];

  constructor(el: HTMLElement) {
    this.el = el;
  }

  start(enabled: boolean): void {
    this.step = enabled ? 0 : -1;
    this.show();
  }

  private show(): void {
    const s = this.steps[this.step];
    this.el.classList.toggle('on', !!s);
    if (s) this.el.textContent = s.text;
  }

  update(w: World): void {
    if (this.step < 0 || this.step >= this.steps.length) return;
    // The lift-off prompt waits until there is something worth leaving with.
    if (this.step === 4 && w.stats.waves < 1) {
      this.el.classList.remove('on');
      return;
    }
    if (this.steps[this.step].done(w)) this.step++;
    this.show();
  }
}
