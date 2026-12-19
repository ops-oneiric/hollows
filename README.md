# Hollows

A one-finger roguelite: draw tunnels to mine an asteroid, and the creatures that wake inside it use those same tunnels to reach your rig. The mine layout is the defense layout.

This repository holds the first playable slice, built to answer the Gate 1 question from the design document: does tunnel shape matter?

## Run it

```bash
npm install
```

```bash
npm run dev
```

Open the address it prints. On a phone, use the same address over your local network (`npm run dev -- --host`).

| Command | What it does |
| --- | --- |
| `npm run dev` | Live-reloading dev server |
| `npm run build` | Type-checks, then writes one self-contained `dist/index.html` |
| `npm test` | Simulation tests: generation, digging, pathing, devices, determinism, save and resume |
| `npm run balance` | Headless balance run: four tunnel policies over 200 seeds |
| `npm run balance -- --seeds 1000` | The full 1,000-seed run from the design document (about 7 minutes) |

Node 22.18 or later is needed, because tests and tools run the TypeScript sources directly.

## How it is put together

```
data/          Content as JSON: enemies, devices, upgrades, asteroid types, rigs
src/sim/       The simulation. Integer math, seeded, no DOM. Runs in the browser and in Node
  world.ts       Run state, tick, commands, flow fields, replay
  gen.ts         Asteroid generation and validation
  bots.ts        Scripted players for the balance simulation
src/render/    Canvas drawing. All art is drawn by code; there are no image files
src/ui/        Sound placeholders and the rig assistant's lines
src/main.ts    Input, HUD, game loop, saving
tools/         balance.ts
tests/         sim.test.ts
```

The simulation runs at a fixed 30 ticks per second, separate from drawing. Every player action is a command logged with its tick, so a run rebuilds exactly from its seed and log. Saving a run in progress, resuming it, and the balance simulation all rest on that.

## What is in this slice

| Area | Built | Not yet |
| --- | --- | --- |
| Rock | 36 x 56 grid, all seven tile types, scan and fog | Ice, Hollow and Hive types; modifiers |
| Digging | Draw-to-dig with snapping, drag-back to erase, tap to cancel, magnifier above the finger | Wide bore, backfill |
| Hauling | Haulers, loose ore, ore counts only in the hold | Conveyor, magnet, priority haul |
| Tremor | Five thresholds, breach wakes at +50%, amber from cleared nests | Seismograph, lullaby |
| Enemies | Crawler, sprinter, swarmlings, gnawer, shellback, spitter, rustmite, stalker, carrier, screecher, Matriarch | Borer, brood guard, bore worm, rime queen |
| Devices | Sentry, arc coil, blast door, foam emitter, seismic charge | Flame vent, decoy beacon, repair station |
| Run | Lift-off, ejection, window timer, plan pause, double speed, upgrade pick with reroll and second pick | Contracts, drop choice of three asteroids |
| Upgrades | 27 of 40 | The relics and a few that need unbuilt systems |
| Meta | Banked total and best haul | Unlock tracks, hazard levels, daily asteroid |
| Audio | A dozen synthesized cues, each with a visual twin | Everything real |
| First run | The five guided prompts | |

## Where the build fills in or departs from the design document

These are decisions the document left open. Each is a starting point and easy to change.

- **Engine.** TypeScript on Canvas 2D, not Godot or Unity. See the note below.
- **Nests woken by tremor dig their own way out.** Sleepers move only through open tiles, but a nest woken by a threshold has no tunnel. The brood now digs the cheapest route from its chamber to the player's network, shown as a pulsing line while it happens. Where they break in depends on where the player dug.
- **Sleepers cut off by a collapse dig back in.** A seismic charge buys time and moves the breach; it cannot seal a nest off for good.
- **The core nest wakes last.** Thresholds wake the nearest sleeping nest to the drill; the core sleeps until the others have woken, or until the player digs into it.
- **A seismic charge burns its power for good.** One power, single use, read literally. Otherwise charges are free and unlimited.
- **A magnifier, not an offset cursor.** While drawing by touch, a loupe above the finger shows the path tip. Taps stay where the finger is.
- **Sprinters dodge 60% of sentry shots.** This is how "outruns a sentry lane" is implemented.
- **When the window closes without a lift-off, the rig makes an emergency launch and keeps 25%**, the same as ejecting.
- **Enemies do not block each other in a one-tile tunnel yet.** They overlap. Queuing matters for wide bore and is not built.
- **Hauler stats.** One hauler carrying 5 ore at 2.5 tiles a second. The document gives no numbers.

## Balance, as it stands

`npm run balance` on 200 seeds, hazard 1, Iron asteroid, Prospector rig:

| Policy | Lifted off | Ore banked (mean) | Waves cleared | Hull at end |
| --- | --- | --- | --- | --- |
| Straight shaft | 84% | 109 | 2.0 | 76 |
| Comb | 79% | 102 | 2.0 | 78 |
| Spiral | 62% | 69 | 1.7 | 52 |
| Wide loop | 76% | 68 | 1.4 | 63 |

The straight shaft leads on both survival and ore, by a small margin over the comb. Spiral and loop trail clearly. This is first-pass tuning, not a balanced game: the enemies meant to punish long lanes (sprinters, swarmlings, shellbacks) do not yet punish them enough, and winding layouts are not yet rewarded. The bots also dig only about 200 tiles a run and see two waves; a person drawing long paths will dig more and see more.

Wave strength is set by four constants at the top of `src/sim/world.ts` (`WAVE_BASE` and its neighbors) and by each enemy's `cost` in `data/enemies.json`.

## A note on the engine

The design document says to choose between Godot and Unity in Month 1, on which gets draw-to-dig feeling right fastest. This slice uses web technology instead, for three reasons:

- It can be played on an iPhone from a link today, with no Mac, Xcode or signing in the way. That is the fastest route to the Gate 1 test.
- The balance simulation runs the same code headless in Node at about 10 runs a second on one core.
- Integer determinism is straightforward to keep.

It ships to the App Store through a web-view wrapper such as Capacitor, which also covers Game Center, iCloud, haptics and the in-app purchase, and to Steam through a desktop wrapper. If Gate 1 passes and a native engine is still preferred, the JSON content and the simulation's rules carry over; the TypeScript does not.
