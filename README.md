# Hollows

A one-finger roguelite: draw tunnels to mine an asteroid, and the creatures that wake inside it use those same tunnels to reach your rig. The mine layout is the defense layout.

This repository holds the first playable slice, built in Godot 4 to answer the Gate 1 question from the design document: does tunnel shape matter?

![Digging, a wave in the tunnels, and the upgrade pick](docs/screens.png)

## Run it

Install [Godot 4.7 or later](https://godotengine.org/download) (the standard build, not .NET). Open the editor, choose **Import**, pick this folder's `project.godot`, and press **F5**.

On a desktop the mouse stands in for the finger. Keys: `Space` pauses, `1` to `5` pick a device, `S` scans, `R` recalls the drill.

Everything else runs from a terminal in this folder. The first command is needed once after cloning, to build Godot's import cache:

```bash
godot --headless --path . --import
```

| Command | What it does |
| --- | --- |
| `godot --path .` | Runs the game |
| `godot --headless --path . --script res://tests/run_tests.gd` | Simulation tests: generation, digging, pathing, devices, determinism, save and resume (about 30 seconds) |
| `godot --headless --path . --script res://tests/ui_test.gd -- --fresh` | Plays the real game with synthetic pointer events: draw, cancel, place, remove, pause, save, lift off |
| `godot --headless --path . --script res://tools/balance.gd` | Balance run: four tunnel policies over 200 seeds |
| `godot --headless --path . --script res://tools/balance.gd -- --seeds 1000` | The full 1,000-seed run from the design document |
| `godot --path . --resolution 780x1688 --script res://tools/shots.gd -- --fresh shots` | Plays a scripted run and saves eight screenshots to `shots/` |

`--fresh` makes the game ignore and leave alone the save file on that machine.

## How it is put together

```
project.godot  Portrait, 390 x 844 base, Compatibility renderer
main.tscn      One node. The interface is built in code
data/          Content as JSON: enemies, devices, upgrades, asteroid types, rigs
sim/           The simulation. Integer math, seeded, no nodes, no rendering
  world.gd       Run state, tick, commands, flow fields, replay
  gen.gd         Asteroid generation and validation
  bots.gd        Scripted players for the balance simulation
game/          The client
  game.gd        Input, HUD, game loop, saving
  board.gd       Draws the rock, tunnels, actors and the magnifier
  sprites.gd     Every character and device, drawn by code
  pen.gd, fx.gd  Drawing helper and particles
  sound.gd       Placeholder cues, synthesized at startup
  voice.gd       The rig assistant's lines and the first-run prompts
tools/         balance.gd, hashes.gd, shots.gd
tests/         run_tests.gd, ui_test.gd, golden.txt
fonts/         Nunito ExtraBold (SIL Open Font License, see fonts/OFL.txt)
```

The simulation runs at a fixed 30 ticks per second, separate from drawing. Every player action is a command logged with its tick, so a run rebuilds exactly from its seed and log. Saving a run in progress, resuming it, and the balance simulation all rest on that.

`tests/golden.txt` records the outcome and state hash of 80 bot runs. Any change to the rules changes those hashes, so regenerate the file on purpose when you retune:

```bash
godot --headless --no-header --path . --script res://tools/hashes.gd -- --seeds 20 > tests/golden.txt
```

There are no image files. All art is drawn with antialiased shapes in screen pixels, so it stays sharp on any display. The rock is painted once into an off-screen texture and repainted only when a tile changes; actors are redrawn each frame.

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
| Platform | Runs on desktop; touch goes through Godot's touch-to-mouse emulation | iOS export, haptics, Game Center, iCloud, the purchase |

## Where the build fills in or departs from the design document

These are decisions the document left open. Each is a starting point and easy to change.

- **Nests woken by tremor dig their own way out.** Sleepers move only through open tiles, but a nest woken by a threshold has no tunnel. The brood digs the cheapest route from its chamber to the player's network, shown as a pulsing line while it happens. Where they break in depends on where the player dug.
- **Sleepers cut off by a collapse dig back in.** A seismic charge buys time and moves the breach; it cannot seal a nest off for good.
- **The core nest wakes last.** Thresholds wake the nearest sleeping nest to the drill; the core sleeps until the others have woken, or until the player digs into it.
- **A seismic charge burns its power for good.** One power, single use, read literally. Otherwise charges are free and unlimited.
- **A magnifier, not an offset cursor.** While drawing by touch, a loupe above the finger shows the path tip. Taps stay where the finger is.
- **Sprinters dodge 60% of sentry shots.** This is how "outruns a sentry lane" is implemented.
- **When the window closes without a lift-off, the rig makes an emergency launch and keeps 25%**, the same as ejecting.
- **Enemies do not block each other in a one-tile tunnel yet.** They overlap. Queuing matters for wide bore and is not built.
- **Hauler stats.** One hauler carrying 5 ore at 2.5 tiles a second. The document gives no numbers.

## Balance, as it stands

The balance run on 200 seeds, hazard 1, Iron asteroid, Prospector rig:

| Policy | Lifted off | Ore banked (mean) | Waves cleared | Hull at end |
| --- | --- | --- | --- | --- |
| Straight shaft | 84% | 109 | 2.0 | 76 |
| Comb | 79% | 102 | 2.0 | 78 |
| Spiral | 62% | 69 | 1.7 | 52 |
| Wide loop | 76% | 68 | 1.4 | 63 |

The straight shaft leads on both survival and ore, by a small margin over the comb. Spiral and loop trail clearly. This is first-pass tuning, not a balanced game: the enemies meant to punish long lanes (sprinters, swarmlings, shellbacks) do not yet punish them enough, and winding layouts are not yet rewarded. The bots also dig only about 200 tiles a run and see two waves; a person drawing long paths will dig more and see more.

Wave strength is set by four constants at the top of `sim/world.gd` (`WAVE_BASE` and its neighbors) and by each enemy's `cost` in `data/enemies.json`.

One bot run takes about 1.6 seconds of processor time in GDScript. Under a third of that is the simulation itself (about 40 microseconds a tick); most of the rest is the bot working out where to dig next (`dig_toward` in `sim/bots.gd`), which is the first place to look if the tool feels slow. The tool splits the work across one process per core: the 800 runs above took six minutes on a 4-core machine, so the 1,000-seed run is about half an hour there.

## Building for iPhone and iPad

Not done yet, and it cannot be done from Linux. It needs:

- A Mac with Xcode and the Godot editor, plus Godot's export templates (Editor, Manage Export Templates).
- An Apple Developer Program membership for signing and TestFlight.

In Godot, add an iOS preset under Project, Export. Two settings matter for this project:

- Under Resources, set the filter to export non-resource files to `*.json`. The content in `data/` is read as plain JSON and is left out of the build otherwise.
- The project already asks for portrait orientation and the Compatibility renderer.

`game.gd` keeps the interface inside the device's safe area and in a centered column on wide screens, so the same layout serves iPad. That has only been checked at phone proportions on a desktop.

`export_presets.cfg` holds an iOS preset that exports an Xcode project to `build/ios/`. Its App Store Team ID is a placeholder (`0000000000`): that is enough for a simulator build, which is not signed. Put your own ten-character Team ID there (Apple Developer account, Membership details) before building for a real device or TestFlight.
