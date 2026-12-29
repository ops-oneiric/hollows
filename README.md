# DrillBot

The game was called Hollows while it was being started; the repository and its folder keep that name.

A one-finger roguelite: draw tunnels to mine an asteroid, and the creatures that wake inside it use those same tunnels to reach your rig. The mine layout is the defense layout.

This repository holds the first playable slice, built in Godot 4 to answer the Gate 1 question from the design document: does tunnel shape matter?

![Digging, a wave in the tunnels, and the upgrade pick](docs/screens.png)

## Run it

Install [Godot 4.7 or later](https://godotengine.org/download) (the standard build, not .NET). Open the editor, choose **Import**, pick this folder's `project.godot`, and press **F5**.

On a desktop the mouse stands in for the finger. Keys: `P` opens the pause menu, `Space` toggles plan pause, `1` to `8` pick a device, `S` scans, `R` recalls the drill.

The app opens on the developer logo (a pixel psi over "an original game by wph", `art/splash.png`, drawn by `tools/make_splash.py`), which is both iOS's launch screen and Godot's boot splash, held for at least 1.2 seconds. The game then opens on a **home screen**: the rig parked on a dug-out rock, killing time between drops (every few seconds it squats, fidgets or scratches itself with a leg, and every few turns it lets out a robotic crow's caw, once or twice, soft and dulled with a faint echo as if from across the rock), with Start run (or Resume run and New drop when a run is saved), the workshop, a medal for the **mastery** card (once a drop has been flown), a gear for **settings** (switches for sound, haptics, the magnifier, a slower game, left-handed controls, steady routes, less motion, high contrast and larger text, the full-game unlock and Restore purchases, and Reset progress behind a confirmation) and **?** for **how to play**.

There are two kinds of pause. The **pause button** at the left of the status strip stops everything and opens a menu with the settings and Quit to home (the run is kept and can be resumed). **Plan** in the tray is the design document's plan pause: time stops, but tunnels can still be drawn and devices placed.

Everything else runs from a terminal in this folder. The first command is needed once after cloning, to build Godot's import cache:

```bash
godot --headless --path . --import
```

| Command | What it does |
| --- | --- |
| `godot --path .` | Runs the game |
| `godot --headless --path . --script res://tests/run_tests.gd` | Simulation tests: generation, digging, pathing, devices, determinism, save and resume (about two minutes; `-- --part 1/3`, `2/3` and `3/3` side by side take one); add `-- --only tide` to run just the tests with "tide" in their names |
| `godot --headless --path . --script res://tests/guide_test.gd -- --fresh` | Plays the guided drop from the first tap to the first lift-off, and lays out the tips, the prompts and a full results card on five screen sizes, with and without larger text. It can run beside `ui_test.gd` |
| `godot --headless --path . --script res://tests/fixes_test.gd -- --fresh` | What goes wrong between the player and the game: double taps, fingers that slide off, cards that come up mid-stroke, leaving the app during the landing, giving up a saved run, midnight, silent buttons, cues cutting each other off. It can run beside the others |
| `godot --headless --path . --script res://tests/fold_test.gd -- --fresh` | Plays on a folding iPhone's two screens, each held both ways: a drop with either hand, every card with and without larger text, and folding, opening and turning in the middle of a drop. `--shots <folder>` with a window saves a picture of each |
| `godot --headless --path . --script res://tests/ui_test.gd` | Plays the real game with synthetic pointer events: home, settings and help, draw, cancel, place, remove, plan pause, pause menu, save, the lift-off countdown and flight, results, workshop, paint shop, mastery, reset. It keeps its own save folder. With a window it also checks the picture after a resize, but then a real mouse over that window spoils its taps |
| `godot --headless --path . --script res://tools/balance.gd` | Balance run: five tunnel policies over 200 seeds |
| `godot --headless --path . --script res://tools/balance.gd -- --seeds 1000` | The full 1,000-seed run from the design document |
| `godot --headless --path . --script res://tools/gate1.gd -- <runs folder>` | Gate 1 report on recorded runs: did players dig differently after the first wave? See below |
| `godot --headless --path . --script res://tools/gate2.gd` | Gate 2 report: every rock, rig and boss checked for fair and different play by the bots. See below |
| `python3 tools/make_audio.py [names]` | Composes and renders the music, ambience and effects into `audio/` (needs `numpy scipy soundfile`), a minute or two for all |
| `python3 tools/list_text.py` | Lists every word the player sees, with the file and line or data entry it comes from, in `docs/text.md`, and plainly by screen in `docs/text.txt`, for editing; `--changes FILE` says what an edited copy of that changes |
| `godot --path . --resolution 786x1704 --script res://tools/shots.gd -- --fresh --safe-area 62,0,34,0 shots` | Plays a scripted run and saves screenshots to `shots/`, here with an iPhone 16 Pro's Dynamic Island and home indicator faked |
| `xvfb-run -a -s "-screen 0 2100x2900x24" godot --path . --fixed-fps 30 --rendering-driver opengl3 --resolution 1320x2868 --script res://tools/store_shots.gd -- --fresh --safe-area 55,0,30,0 phone docs/site/screenshots/iphone` | Makes the ten App Store pictures, each a real moment framed under its tagline; `--resolution 1206x2622` makes the 6.3" iPhone's, and the iPad's is at the top of the script |
| `python3 tools/store_video.py phone build/DrillBot-iPhone.mp4` | Films and scores the App Store video, 26 seconds of the real game; `pad` makes the iPad's. Needs ffmpeg and numpy |
| `python3 tools/social_ad.py build/ad` | Films and scores the Instagram ad, 36 seconds: `reel.mp4` for Reels and Stories, `feed.mp4` for the feed, and a cover picture |
| `godot --path . --rendering-driver opengl3 --script res://tools/make_header.gd -- build/header.png` | Draws the App Store header image (5244 × 2950); add `plain` to leave the name off |

`--fresh` makes the game ignore and leave alone the save file on that machine, and record no runs.

## How it is put together

```
project.godot  Portrait, 390 x 844 base (shorter on 16:9 phones, see `_fit_canvas`), Compatibility renderer
main.tscn      One node. The interface is built in code
data/          Content as JSON: enemies, devices, upgrades, asteroid types, rigs, unlock prices, paint jobs, hazards, contracts, Game Center IDs
sim/           The simulation. Integer math, seeded, no nodes, no rendering
  world.gd       Run state, tick, commands, flow fields, replay
  gen.gd         Asteroid generation and validation
  bots.gd        Scripted players for the balance simulation
  contracts.gd   Contract checks against a run's statistics
game/          The client
  game.gd        Input, HUD, game loop, saving, the workshop card
  progress.gd    What the player keeps between runs: ore, unlocks, workshop, mastery, paint
  paint.gd       Paint jobs: the rig's colors and the patterns cut to its hull
  play_area.gd   Places the status strip, rock and buttons for the screen's shape
  board.gd       Draws the rock, tunnels, actors and the magnifier
  sprites.gd     Every character and device, drawn by code
  pen.gd, fx.gd  Drawing helper and particles
  widgets.gd     Status-strip meters, icons and the starfield behind everything
  sound.gd       The effects and the drill's motor; the rig's caws are synthesized here
  music.gd       The music's layers, each rock's ambience, and the sound buses
  haptics.gd     Touch cues from the design document's table
  voice.gd       The rig assistant's lines and the first-run prompts
  runlog.gd      Records every run as its seed and input log
  center.gd      Game Center: checks runs by replay, keeps what is waiting, sends it
  center_apple.gd  The GameKit calls themselves
tools/         balance.gd, gate1.gd, hashes.gd, shots.gd, ios.sh
tests/         run_tests.gd, ui_test.gd, guide_test.gd, fixes_test.gd, fold_test.gd, golden.txt, fake_apple.gd (a stand-in Game Center)
fonts/         Nunito ExtraBold (SIL Open Font License, see fonts/OFL.txt)
```

The simulation runs at a fixed 30 ticks per second, separate from drawing. Every player action is a command logged with its tick, so a run rebuilds exactly from its seed and log. Saving a run in progress, resuming it, and the balance simulation all rest on that.

`tests/golden.txt` records the outcome and state hash of 100 bot runs (20 asteroids, five policies). Any change to the rules changes those hashes, so regenerate the file on purpose when you retune, and raise `RULES` in `sim/world.gd`: a run saved under older rules cannot be played back as it was, so the game sets it aside, gives back its stakes and any amber won earlier and loaded into it, reopens the daily rock if it was one, and says so on the home screen.

To regenerate:

```bash
godot --headless --no-header --path . --script res://tools/hashes.gd -- --seeds 20 > tests/golden.txt
```

There are no image files. All art is drawn with antialiased shapes in screen pixels, so it stays sharp on any display. Small round shapes (dots, stars, gems, joints) come from one atlas of discs baked at start-up, with soft edges, so hundreds of them cost one draw call instead of hundreds of tessellated circles; bigger ones still use real circles. The rock is painted into seven off-screen strips of eight rows each, and only the strips holding a changed tile are repainted, so a dug tile costs about a quarter of a full repaint. Actors are redrawn each frame while the board is live; behind the pause menu or any other card, and on the home screen, it holds its last picture and costs nothing, though a change to the rock, the screen's size or the colors still repaints it once. (The planning pause is live: the player draws and builds in it.) The rocks on cards are baked into small pictures, one a frame ahead of time while the home screen or the results are up, so the drop card opens at once. The home screen's rock is painted once, and only its moving parts redraw. In the simulation, the two distance maps that only bot-hunters and ore-eaters read are worked out when one of them asks and not whenever a bot steps. The game runs at 60 frames a second while a drop is being played, the rig flies, or a finger is on the screen; on menus and the pause screen it drops to 30 once nothing has been touched for two seconds, to save battery.

## What is in this slice

| Area | Built | Not yet |
| --- | --- | --- |
| Rock | 36 x 56 grid, all seven tile types, scan and fog; all four of the document's asteroid types (Iron, Ice, Hollow, Hive) and two more, Lava and Tide; all eight modifiers | |
| Digging | Draw-to-dig with snapping, drag-back to erase, tap to cancel, magnifier above the finger; wide bore and backfill (long-press a tunnel) | |
| Hauling | Haulers, loose ore, ore counts only in the hold; conveyor, ore magnet, priority haul | |
| Tremor | Four (Iron) or five thresholds, breach wakes at +50%, amber from cleared nests; seismograph, lullaby | |
| Enemies | Crawler, sprinter, swarmlings, gnawer, shellback, spitter, rustmite, stalker, carrier, screecher, borer, brood guard, Matriarch, bore worm, rime queen, cinder mother, undertow | |
| Devices | All eight: sentry, arc coil, blast door, foam emitter, seismic charge, flame vent, decoy beacon, repair station. A new player has the sentry, door and charge; the other five are bought with ore | |
| Run | Drop choice of every open rock, up to three contracts a run, taken with a stake, lift-off, ejection, window timer, plan pause, pause menu, double speed, upgrade pick with reroll and second pick, a choice of four rigs at the drop | |
| Upgrades | All 40, four of them relics; a new player's pool holds 13, and contracts add the rest | Icons per upgrade (each card shows its family's color) |
| Meta | Ore to spend, the device, rig, hazard and upgrade-pool unlock tracks, rig feats, the workshop (hull, power, starting amber), hazard levels 1 to 5, contracts (28 templates in three tiers, staked with ore or amber), mastery of six rocks at five hazard levels, 19 paint jobs, banked total and best haul | |
| Audio and touch | Music that follows the dig, an ambience for each rock, about 40 effects, each cue with a visual twin, and the rig's caw as ore comes in; haptics for drilling, a nest waking, a device under attack, hull damage and the last minute | A listen on headphones and older iPhones |
| Daily | The daily rock: one rock, rig and modifier per date for everyone, one try, a streak | |
| Full game | The $4.99 unlock card, its locks on hazards 3 to 5, four rocks, three rigs and the daily, restore, StoreKit 2 in the iOS build, and a stand-in store when run from the project | A purchase made through the App Store |
| Accessibility | Slower game (three-quarter speed), left-handed controls, steady routes, less motion, high contrast, larger text, a visual twin for every sound cue | Text that follows the system's text size; VoiceOver |
| First run | The guided drop, repeated until the first lift-off: six prompts, smaller broods, a stop at the first wake, and a ghost finger drawing the first tunnel; one-time tips; the guided drop replayable from Help | |
| Playtesting | Every run recorded for replay; the Gate 1 report | Sending runs from inside the game |
| Platform | iPhone (checked on an iPhone 17 Pro Max), the iOS simulator and desktop; the layout keeps clear of notches, the Dynamic Island and the home indicator | A folding iPhone checked on a device, iPad landscape, iCloud |
| Game Center | A daily rock leaderboard and a best haul leaderboard, ten achievements, a rank on the results and daily cards, scores checked by replaying the run, and sent later if flown offline | The boards and achievements in App Store Connect; a weekly deep core |

## What comes next

Phase 2 finishes the systems and ends at Gate 2:

1. **Rocks.** Done: Iron, Ice, Hollow, Hive, and two types that are not in the design document: **Lava** and **Tide** (see below).
2. **Bosses.** Done: the Matriarch (Iron and Hive), the bore worm (Hollow), the rime queen (Ice), the cinder mother (Lava) and the undertow (Tide).
3. **Rigs.** Done: the Prospector, Mole, Bastion and Ghost, each opened by a feat and then ore, with a choice at the drop.
4. **Missing systems.** Done: wide bore, backfill, conveyor, ore magnet, priority haul, charge crate, auto-repair, seismograph, shockwave, and the four relics (live cargo, echo chamber, fault line, lullaby).
5. **Smarter bots.** Done: the bots move devices to meet each wave, hold the drill near a tremor mark and pick upgrades by rank; hazard levels and the Bastion were retuned against them (see Balance).
6. **Gate 2.** Passed: every rock, rig and boss plays fair and differently by the bots' measure, all 70 checks, with Tide (`tools/gate2.gd`; see Gate 2, below). The person-in-hand half of the question is for playtesting.

Phase 3 is polish and beta (final art per rock, TestFlight; the accessibility settings are in). Phase 4 is launch (the App Store side of the $4.99 unlock, a weekly deep core with its own leaderboard, iCloud saves, iPad landscape, localization, store work).

## Where the build fills in or departs from the design document

These are decisions the document left open. Each is a starting point and easy to change.

- **Nests woken by tremor dig their own way out.** Sleepers move only through open tiles, but a nest woken by a threshold has no tunnel. The brood digs the cheapest route from its chamber to the player's network, shown as a pulsing line while it happens. Where they break in depends on where the player dug.
- **Sleepers cut off by a collapse dig back in.** A seismic charge buys time and moves the breach; it cannot seal a nest off for good.
- **The core nest wakes last.** Thresholds wake the nearest sleeping nest to the drill; the core sleeps until the others have woken, or until the player digs into it.
- **A seismic charge burns its power for good.** One power, single use, read literally. Otherwise charges are free and unlimited.
- **The daily rock.** Once the guided drop is done, the home screen has a **Daily rock** button. Each calendar date (UTC, so that it turns over for everyone at the same moment) has one rock that is the same for everyone: the rock type turns over daily through all six, unlocked or not, and the rig (any of the four, owned or not), the seed and one modifier the rock can carry follow from the date. It is flown at hazard 2 with a standard kit, every device and the starting upgrade pool, and no workshop tiers, contract amber or contracts, so every player meets the same rock on the same terms. There is one try a day: it is taken when the drop starts, and a daily left on the home screen and then given up counts as tried. The ore banks as usual. Days in a row build a streak, shown on the daily card with the best; the card also shows how today's try ended and when the next rock comes. The home screen and the card notice midnight, and a drop is always on the rock the card shows. Its Game Center leaderboard is described under **Game Center**, below.
- **Short phones.** The canvas is 390 points wide and 844 tall and grows to fill the screen. On a 16:9 phone (iPhone SE and the older 4.7-inch ones) it would grow sideways and shrink all text by a fifth, so there it is made shorter instead and the cards scroll sooner. Tablets keep the full height.
- **The guided drop.** It comes round until the player has lifted off once (which is also what opens Ice), so an ejected first run is followed by another lesson and not by a list of one rock. The prompts put the first sentry down before the first tremor mark. When the first nest has picked its way out, time stops with the route on show until the player taps Resume, and a second sentry is asked for. A hull below half brings the lift-off prompt at once. Broods are 60% of the usual size (`gentle` in the run's terms, so replays and resumed runs keep it). Measured with a bot that only does what the prompts say and then keeps digging, over 50 runs: with the old prompts it was ejected in 26, with the new prompts in 23, and with the smaller broods as well in 1. Once a second rock or rig, or hazard 2, is open there is something to choose, so the drop card comes back and only a plain Iron rock with the Prospector is guided.
- **Gestures taught in play.** On the guided drop a ghost finger presses on the shaft and draws a tunnel down and aside, over and over, until the player touches the board or plans a tunnel. The first plan ever drawn brings a tip that a tap on a dotted tile calls it off, and the first device placed one that holding a device takes it back. Each tip shows once per save. Removing a device by hold is deliberate: a red ring fills round it and it comes off only when the ring closes (0.8 s); letting go early keeps it. Help ends with **Play the guided drop**, which replays the guided Iron rock with the Prospector and no contracts. The finger and ring are sized in screen points, so they read on the guided drop's zoomed-out rock.
- **Easy to read and to hit.** No text is smaller than 12 points, and secondary text is a lighter lilac for contrast. Every button is at least 44 points tall, the hazard picker included. Settings are switches whose knob and tick show the state, not just their colour, and each upgrade on the pick card names its family (DRILL, HAUL, DEFENSE, RIG, RELIC) beside its colour bar. Skip sits apart from Reroll and Take two, so a slip does not lose the pick.
- **A magnifier, not an offset cursor.** While drawing by touch, a loupe above the finger shows the path tip. Taps stay where the finger is.
- **Sprinters dodge 60% of sentry shots.** This is how "outruns a sentry lane" is implemented.
- **When the window closes without a lift-off, the rig makes an emergency launch and keeps 25%**, the same as ejecting.
- **The board never changes size mid-run.** The status strip and tray fade out during the flight but keep their place, and the Remove button takes exactly the device row's height, because a resized board rescales and repaints the whole rock.
- **Landing on it.** A new run opens with the rig coming down on its engines for 2.4 seconds while the rock rises to meet it, then a thud, dust, and the status strip and tray fading in (`start_landing` in `game/board.gd`). The simulation does not tick until it is down, so the landing takes nothing off the clock and run logs know nothing of it. It waits behind the contracts card. A touch lands the rig at once: a finger that goes on to draw is already drawing, and a plain tap does nothing more. Less motion skips it, and a resumed run has none.
- **Leaving the rock.** The last five seconds of a lift-off are counted out large, each with a beep, a tap and a shake that grow toward zero. Then the engines roar, the screen shakes, and the camera follows the rig up: it eases ahead so the rig settles a little above the middle, climbs half the height that takes the rock out of frame, then slows at a constant rate and stops just as the rock leaves the bottom of the screen, while the rig flies on out of the top. The status strip and tray fade meanwhile, and the stars drift past at a third of the camera's speed. An ejection fires the escape pod and leaves the wreck. A tap skips the flight, and the **less motion** setting skips it outright, stops every shake and stills the countdown's pulse and the coach's bob. The results float over open space with no card behind them, with the same kind of rock again, the other rocks, the workshop and Home, and their numbers count up with rising ticks, a chime as each lands, and a bigger one for the ore banked.
- **Enemies do not block each other in a one-tile tunnel yet.** They overlap. Queuing matters for wide bore and is not built.
- **Hauler stats.** One hauler carrying 5 ore at 2.5 tiles a second. The document gives no numbers.
- **How a borer digs.** It digs across first, toward the rig's column, then straight up, so its tunnel is an L the player can read and cut. Where something it cannot dig sits on that line (a sleeping nest, amber, the rock's edge), it works out the shortest way round to the rig through anything it can dig and keeps to it; a first build stepped aside and straight back for ever, and held the wave open with it. It walks any open tile on that line, chews through a device in its way, and digs rock at 1.6 seconds a tile, more for hard rock as for the drill. It never digs through a nest, amber or the rock's edge. A seismic charge on its tunnel refills the rock and shoves the borer to the nearest open tile, so it digs that stretch again; a sentry moved onto its line meets it on the way. It first appears at depth 2.
- **How a brood guard waits.** At most one per wave, only from nests at depth 3 and below, and on top of the wave's usual budget rather than in place of attackers. It sits in its chamber and is not counted as part of the wave: the nest falls, and the next upgrade pick comes, without it. It wakes when it is hit, when a bot or device comes within two tiles or onto its chamber, or when the player digs into its chamber; a nest dug into wakes its guard at once. Awake, it hunts bots. While it sleeps it shows Z's; waking shakes the screen.
- **Ice: what freezes.** A tunnel joined to the rig's network freezes shut after 90 seconds with nothing moving through or standing on it. The rig's entrance, nest chambers, tiles holding a device or loose ore never freeze. A frozen tile is thin ice: drawn pale, as quick to dig as regolith, and passable to no one until dug. A brood cut off by ice digs its way out, as any stranded sleeper does. Ice digs in 60% of the usual time, has a little less hard rock, and holds four nests and a core.
- **Hollow.** Big caverns cut by a coarse noise field, about 36% of the rock and never less than 24%, kept 9 tiles clear of the rig's shaft and 3 tiles inside the surface. Winding corridors then join every nest to the next one, deepest last, so reaching any cavern puts a road between the rig and every nest on it. The caverns show from the start, drawn darker until a tunnel joins them to the rig; the nests in their walls stay hidden until scanned or reached. The tremor marks are 35, 80, 130, 190 and 260, well under Iron's at first, because there is so little to dig before the first nest stirs. Four nests and a core, with a bore worm in the core instead of the Matriarch. It comes with the full game, ready to fly the moment it is bought.
- **Hive.** One giant core nest (a 5x5 chamber with its corners cut, 21 tiles) and no other nests. It wakes once at each of the five tremor marks, which are lower than Iron's (40, 90, 145, 205 and 270 against Iron's 60, 140, 220 and 360). Each stage's brood is picked as if from a nest of depth 1, 2, then 3; only the fifth stage brings the core bonus and the Matriarch. When a stage's brood is dead the player gets the usual upgrade pick and the chamber goes back to sleep, open, with its tunnel to the network still there, so the next stage comes straight up it; a mark passed while a stage is out wakes the next one as soon as that brood is dead. Only the last stage clears the core and leaves amber. The rock has about 55% more hard rock than Iron (hardness bias +18), 30 rich ore tiles round the core instead of 16, and more veins: rocks are worth about 400 to 620 ore against Iron's 230 to 390. It is bought in the workshop for 1,400 ore and is part of the full game.
- **Lava** (not in the design document). Lava pockets are seams of two to four tiles, about 36 tiles a rock, never within 10 tiles of the rig so none show before a scan; a scan shows them as glowing orange. Opening one, by the drill, a brood digging out, a borer or a bore worm, erupts it: lava bursts out one tile every way, so whatever dug into it is caught, then runs only down and sideways along open tunnel, never up, a tile every 4 ticks, until it has flooded 10 tiles. The rig's entrance and nest chambers are spared. Where it lands, loose ore is gone, a drill bot or hauler is lost, a sleeper takes 70 damage and is pushed out, and a device takes 50. Molten tunnel is passable to no one and cannot be built on; after 12 seconds it cools back to open tunnel. The bots steer round pockets they have scanned and still open about one a run. Otherwise a Lava rock is close to Iron: Iron's veins and gas, a little more hard rock, four nests and a core, and five tremor marks (50, 105, 160, 220 and 290) where Iron has four, in basalt and orange. Its core holds the cinder mother (below). Bought in the workshop for 1,100 ore, as part of the full game.
- **Tide** (not in the design document; the first of the new rock types proposed after Gate 2, for time pressure, the one axis no rock used). Water rises from the bottom of the rock: it waits 60 seconds, then rises a row every 20 seconds, and surges 2 rows at every tremor mark, so digging hurries it as well as the clock. It never comes within 12 rows of the rig. Everything below the line is under water: a bot or device the water reaches is lost, rock under it cannot be planned or dug, devices cannot be placed in it, and the haulers leave loose ore there. Bots keep to the dry tunnels and come home round the water, and one left with no dry way home is lost as after a collapse. Sleepers wade through it at half speed. The water is drawn as a blue wash with a rippling surface, a faint dashed line on the next row up that firms as it gets ready to rise, and "SURGE!" when a mark lifts it; on the drop card the rock's thumbnail has water in its lowest quarter. The rock is Iron's shape with more ore (veins of 14, 9 and 6, so a Tide rock holds about 430 ore against Iron's 315) and marks at 50, 110, 170, 240 and 315, in wet slate and sea glass. The decision it asks for is the order: the deep ore first, before the water takes it, then climb. Its core holds the undertow (below). Bought in the workshop for 1,200 ore, as part of the full game.
- **The rig's caw.** During a run, ore reaching the hold sets the rig cawing from somewhere off across the rock, at most once every four seconds and not once lift-off has started. It is always the same single caw, the home screen's, crunched like an old speaker (held every fourth sample, rounded to 24 levels), dulled, echoed and played at three quarters of full volume. A deposit makes no other sound. The rig's beak opens in time with it, so a muted game shows it too.
- **Credits and licenses.** Settings ends with a card that credits the game and Godot and opens the notices that must come with every copy. Godot's, and those of the parts inside it, are read from the engine itself, so they match the version the build was made with; the Apple libraries' and the font's are in `data/licenses.json`. Add a row there, and to `_show_credits`, with any new library.
- **Music and ambience.** All original, composed and rendered by `tools/make_audio.py` into `audio/`; nothing is sampled or licensed. The home screen has its own piece, which plays softly under the results too, and on over the contracts card; as the rig comes down it fades out slowly while the rock's music rises under it. Each rock has its own, in five layers of the same length played in step (`AudioStreamSynchronized`), and `mix_for()` in `game/music.gd` decides which are in: a slow bed always, a low sequence and heartbeat creeping in on the way to the first tremor mark and staying after it, drums while a brood is out (and quieter while one stirs, during lift-off and in the last 30 seconds), brass while the core is awake, and the rock's own voice, which carries the tune and rests now and then. The wave drums and brass are arranged alike on every rock, in its own chords. A rock's layers are read from storage when its run starts. Each rock also has a 24-second ambience and small noises from far off every 7 to 17 seconds. Behind a card everything sounds as if through a thin wall, easing in and out over 0.7 seconds, and half so in Plan. The filter that does it is never set above 45% of the output's sample rate: past half, Godot's filter runs away and silences the whole game until the card closes, and a phone's rate can drop below 40 kHz (with a headset, say). Settings has Music on its own switch; Sound has the effects and the ambience. iOS mutes it all in silent mode and lets the player's own music play along (the Ambient audio session).
- **The drill's motor, and the haptic engine.** A drill used to be silent until its first tile broke, so a new tunnel's first sound came half a second late or more. Now a motor runs from the moment the bit bites. On the phone that first sound was also heard on the left only; the game's own mix measured the same on both sides, so the likely cause is Apple's haptic engine, which stops after about two minutes without a tap and was being started again by the very tap that goes with the first dig. `game/haptics.gd` now starts it when a run begins and nudges it every 20 seconds, so a tap never does.
- **The rigs.** Four, from `data/rigs.json`:

  | Rig | Hull | Power | Gun (tiles, damage) | Drill | Tremor a tile | Price and feat |
  | --- | --- | --- | --- | --- | --- | --- |
  | Prospector | 100 | 6 | 3, 5 every 0.5 s | one | 100% | Owned from the start |
  | Mole | 70 | 6 | 3, 5 every 0.5 s | two | 85% | 700 ore, after digging 250 tiles in a run and lifting off |
  | Bastion | 120 | 7 | 4, 6 every 0.5 s | one, slow (1.5 times as long a tile, moves at 2.4) | 120% | 900 ore, after clearing 3 nests in a run and lifting off |
  | Ghost | 80 | 6 | none | one | 60% | 1,100 ore, after lifting off with 80 ore having woken 2 nests or fewer |

  Where the build departs from the document's rig table, it is for balance; the numbers are under Balance below. The Mole's tremor is 85% of the usual amount a tile, and it still builds faster because two drills dig: the document's "twice as fast" applied to each tile as well left it lifting off in 3% to 20% of runs. A slow drill turned out to be a strength, not a weakness: tremor marks come further apart, so waves rarely overlap, and a Bastion with only the document's slow drill lifted off in 90% to 96% of runs. Its heavy drill now shakes the rock 20% more a tile, and its hull and gun are a step above the Prospector's rather than a leap. Once the bots learned to move devices to meet a wave, power turned out to be what counts: with 8 power (the document's figure) the Bastion lifted off in 89% of runs at hazard 3 against the Prospector's 74%, whatever its hull; with 7 it is 78%. Sentries and coils cost 2, so the odd unit buys a door or a charge, not another gun. The Ghost, with the document's 40% less tremor and no gun, also beat the Prospector, so it carries a light hull. Only the hull, power, gun, drill and tremor differ; every rig has one hauler. A lone drill digs the plans in the order they were drawn. The Mole's two drills split the work: each takes the nearest planned tile it can reach and leaves the ones the other drill is nearer to, so each keeps to its own tunnel instead of crossing the rock to finish the other's, and each shows its own progress ring and sparks. A drill with nothing of its own left takes a rock face the other is not working, if there is one.
- **Rig feats.** A feat counts when the run that meets it lifts off, and stays done; the results say so, and the rig then shows in the workshop's Rigs list at its price. Before that the row shows the feat. Rigs belong to the full game, and are the one part of it bought with ore. Once a player owns two, the drop card shows a rig picker with the chosen rig's strength and weakness; the pick is saved, and the home screen parks the chosen rig. The workshop's old "Rig" section (hull, power, starting amber) is now "Fittings", and applies to every rig.
- **Two drills share a plan.** The Mole's drills each take the nearest planned tile that is not within one tile of the other's, so they split a forked plan and work two faces rather than queueing on one. A drill with nothing left it can reach waits at its face; the player gives it a tunnel of its own. The Ghost is never offered gun upgrades.
- **The last thirteen upgrades.** New ones join the end of the pool's unlock order, so contracts hand out the older ones first.
  - **Wide bore.** There is no crowding in the simulation (bots and sleepers already pass each other), so "two tiles wide" is taken literally: each tile the drill digs opens the tile beside it too, across the way it faces, at no extra time. That doubles the ore exposed and the tremor, and gives sleepers a wider road. The extra tile is only plain rock, regolith, frost or ore; hard rock, gas, lava, amber, nests and the rock's edge are left alone.
  - **Backfill.** Long-press a tunnel and the drill fills it with rubble (regolith: quick to dig again, with no ore). The drill does it from the rig's side of the tile, so its own rubble never shuts it out, and waits while a bot or sleeper stands there. Not within a tile of the rig, in a nest, on a device or on loose ore. A tap on the mark calls it off. Anything cut off by the rubble is handled as after a collapse: bots are lost and come again, sleepers dig out.
  - **Ore magnet** picks up loose ore on the four tiles beside a hauler as well as under it. **Priority haul** sends haulers to the most valuable loose ore they can reach, then the nearest of that. **Conveyor** moves loose ore within 6 tiles of the rig one tile toward it three times a second, banking it on arrival; ore further out still waits for a hauler.
  - **Charge crate.** Two seismic charges after each cleared wave that cost no power and burn none; the charge button shows "free" while they last. Offered only where charges are unlocked.
  - **Auto-repair.** With no nest awake and no sleeper in the tunnels, every device mends 5% of its health a second.
  - **Seismograph.** A cyan target on the nest the next tremor mark will wake, even before a scan has found it.
  - **Shockwave.** Charged when picked and after each cleared wave. The first sleeper to come within 3 tiles of the rig sets it off, and everything within 6 tiles is stunned for 3 seconds. Automatic, so it never needs a free hand mid-fight.
  - **Relics** are rare: a hand of three holds one in about two hands of five, never more than one. **Live cargo**: a hauler carrying ore deals 4 damage twice a second to every sleeper on or beside it. **Echo chamber**: every cleared nest zaps like an arc coil from its center, at the coil's reach, damage and rate (and the coil upgrades). **Fault line**: a seismic charge deals 80 damage to every sleeper caught in its collapse, then shoves it out as before. **Lullaby**: the next tremor mark wakes nothing. The design document says "the first", but picks only come after a wave, when the first mark has almost always passed.
- **How the rime queen freezes.** The Ice core's boss walks the tunnels to the rig like any sleeper, slowly (0.5 tiles a second), with 620 health and 26 hull damage every 1.5 seconds. Every tile she walks off freezes shut 1.5 seconds later, as thin ice like Ice's own: passable to no one until dug again, quick to dig. A tile waits while a bot or sleeper stands on it, and one holding a device, loose ore or a nest chamber never freezes, nor the rig's pad and the tiles touching it, where every way in meets (without that one tile, two routes to the rig would help nobody). Bots left with no way back to the rig are lost and come again from it, as after a collapse; her own brood behind her digs its way out. So a single trunk with everything hanging off it is cut in two when she climbs it, and the design document's answer holds: give every group of devices and every far tunnel a second way home. She is pale cyan with a crown of ice crystals, and her trail crackles as it seals.
- **The cinder mother** (Lava's boss, not in the design document). She walks the sleepers' roads to the rig like the Matriarch, but sends no brood. Every 3 seconds she bursts the nearest lava pocket within 4 tiles of her that borders a tunnel, as if the drill had opened it, so the tunnels below it flood. Pockets sealed in rock are left alone: she needs a tunnel to pour into. Lava neither burns nor moves her; where her own flood blocks her road she waits or digs round it, as any stranded sleeper does. 650 health and 28 hull damage every 1.5 seconds. The player's answers are the scan, which shows the pockets; keeping bots and devices out from under pockets near her road; and opening those pockets themselves, while nothing is below them, before she arrives.
- **The undertow** (Tide's boss, not in the design document). A long eel with swept fins and barbels. On dry rock it is slow (0.4 tiles a second); in the water it swims at two and a half times that and wins back 8 health a second. 620 health and 26 hull damage every 1.5 seconds. The Tide core is deep, so by the time the undertow wakes the water is usually over it: it comes up the flooded tunnels fast and healing, and slows to a crawl where the tunnels leave the water. The player's answer is to meet it high, with devices on the dry stretch of its road, where it can neither hurry nor heal.
- **How a bore worm moves.** When it hatches it works out its whole route: two loops round the rock, centered on the rig's column and kept 7 tiles below the rig, the first nearly as wide as the rock and the second two thirds of that, starting at the point nearest its nest; then up to the rig. Each loop is 16 points joined by shortest paths through anything it can dig. It walks open tiles at 2.4 tiles a second, digs rock at 0.25 seconds a tile (more for hard rock), chews through any device on its route and bites any bot in its way. It never digs a sleeping nest, amber or the rock's edge, and goes round anything that gets in the way after it hatched. On an untouched rock it reaches the rig in about two and a half minutes and leaves 150 to 200 tiles of new tunnel behind. Its route is drawn as a pink dashed line, bright where it is going next and fainter further on. 400 health (more at higher hazard levels, as every boss) and 20 hull damage every 1.2 seconds; it was 900 and 30 until Gate 2 found that devices on its line could not finish it (see below).
- **The drop choice.** The document offers three random rocks; here the drop lists every rock type the player has opened, once each, so any of them can be played. Each row is one line of symbols and one of words: the rock's outline, its name, a nest symbol with the nest count, its richness as one to three gems (lean, fair or rich for its type, each a third of rocks over 600 seeds), a few words on its twist, and any hazard modifiers in orange. Each type gets a fresh seed every time the drop opens; changing hazard or rig keeps them. Rows size to what they hold and cut long words with an ellipsis, so nothing spills, and all six rocks fit with the hazard and rig pickers without scrolling: each row's words and modifiers share its second line, the modifiers keeping their room and the words trimmed. Rocks still to buy are counted in one line. A player's very first drop skips the choice and goes to the guided Iron rock. Leaving a saved run for a new drop gives it up only once a rock is picked, and the drop says so in red while a run is saved.
- **The upgrade pick waits for quiet tunnels.** Each cleared nest earns a pick, but the card opens only when no nest is awake or digging out and every sleeper is dead. Two nests cleared in one fight give two picks in a row.
- **A long straight is a fast road, literally.** After three steps without turning, sleepers move 50% faster until the next bend. The document calls a long straight "a long firing lane and also a fast road"; this is the fast-road half.
- **Arc coils ignore a shellback's front armor.** An arc hits from every side at once. Sentries and the rig gun firing at its face still do a quarter damage, so the document's counter (catch it at a junction) is a coil.
- **The flame vent picks its lane.** It sees up to 4 tiles each way along straight tunnel and bursts down whichever lane holds the most sleepers, burning all of them (14 damage every 1.2 seconds). A door stops the flame.
- **A decoy waits, then lights.** It does nothing until a sleeper comes within 8 steps by tunnel; then it pulls in every sleeper within 8 steps for 10 seconds and burns out, and its power comes back. Bosses ignore it.
- **The repair station mends, not the hull.** Every second it gives 4 health to each device and drill bot within 4 tiles, but not to itself or the rig.

- **Spending ore.** Ore banked from a run goes both to the lifetime total and to a purse the player spends in the workshop, from the home screen or the results. Saves from before the workshop turn their whole banked total into ore to spend, and players who have already flown keep the Ice asteroid. Ore is never sold.
- **Unlock prices** are in `data/unlocks.json` and are a first guess, aimed at the document's pacing (everything in 15 to 20 hours). A human run banks roughly 60 to 110 ore, so the first device costs about two runs.

  | Unlock | Ore |
  | --- | --- |
  | Arc coil | 150 |
  | Foam emitter | 250 |
  | Decoy beacon | 400 |
  | Repair station | 550 |
  | Flame vent | 700 |
  | Hull plating: +7%, +14%, +20% | 300, 600, 1,000 |
  | Spare cell: 1 more power | 1,200 |
  | Amber stash: start with 1, 2, 3 amber | 200, 450, 800 |
  | All of the above | 6,600 |
  | Paint jobs: four each at 200, 400 and 800 | 5,600 |

- **The workshop's 20% cap is per stat.** Hull stops at +20%. Power is whole units, so one tier (6 to 7 power, +17%) is all that fits under the cap; the document's three tiers each would break it. Amber has no base to take a percentage of, so its tiers are 1, 2 and 3 amber at the start of a run, which pays for one reroll or one second pick.
- **Ice opens after the first lift-off**, as the document says. Until then every drop offers three Iron rocks. Lava, Hollow, Tide and Hive all join the drop choice with the full game; no rock costs ore. The workshop list scrolls once it is taller than the screen.
- **Upgrades follow the unlocks.** Wide arc and Sticky foam are offered only once the player owns the coil and the foam emitter. The bots and the golden runs play with every device and no workshop bonus, so their numbers are unchanged.
- **Hazard levels** are in `data/hazards.json`, with the modifiers. Each level includes the ones below it:

  | Level | Change | Ore worth |
  | --- | --- | --- |
  | 1 | Baseline | 100% |
  | 2 | Wave budgets 40% larger; the first nest to wake can hold depth-2 sleepers | 110% |
  | 3 | Wave budgets 50% larger; one modifier on every rock; the window drops to 9 minutes | 120% |
  | 4 | Wave budgets 60% larger; two modifiers | 130% |
  | 5 | The last ordinary nest wakes the core with it, with wave budgets back to 25% larger; the core boss has 50% more health; ejecting keeps 10% of the hold | 140% |

  Wave budgets were 25% larger at every level from 2 up, with the core waking early from level 4, until the bots learned to react (see Balance): reactive bots then lifted off in 87% or more of runs up to hazard 3 and fell to half at 4. Bigger budgets level by level smooth that, and the core waking early moved to level 5, whose waves are kept smaller so that one change does not halve the lift-off rate again.

- **Higher levels pay more.** The document gives no reward for hazard, and without one the best place to earn ore would always be hazard 1. Each level above 1 adds 10% to ore value. The modifiers' own bonuses (Rich veins +50%, Short window +40%) add on top.
- **Hazard 5's "core boss on every asteroid".** In this build every core already holds a boss, so at hazard 5 the boss is tougher instead: 50% more health.
- **"The last two nests wake together"** is read as: the last ordinary nest to wake brings the core with it, whether a tremor threshold or the drill wakes it.
- **A level opens by clearing a core at the level below**, as the document says, whether the rig then lifts off or not. Hazard 2 has a second way in: clear three nests in a run and lift off (`openNests` in `data/hazards.json`). A new player has only Iron and Ice, where the bots clear a core in 5% and 1% of runs at hazard 1, but clear three nests and lift off in 62% and 53% (about 70% on Ice since its marks came sooner). Hazards 3 to 5 still ask for a core. The drop screen has a hazard picker; levels not yet open are greyed out, with what opens the next one. Rocks show their modifiers on the drop cards, and each rock keeps the same two candidate modifiers while the player flips between levels (hazard 3 uses the first).
- **The full game.** One $4.99 purchase, as in the document, opens hazards 3 to 5, the Hollow, Lava, Tide and Hive rocks, the Mole, Bastion and Ghost rigs, and the daily rock. It is the only thing for sale: no ads, timers or currency. All four rocks come with it, ready to fly at once (`fullGameRocks` in `data/unlocks.json`). Lava, Tide and Hive used to cost ore on top; a save that paid gets that ore back once, on its first load (`rocksOnceCost`), and a save that already owned the full game gets every rock. The rigs are still earned: a feat, then ore. The unlock card says so in two lists: what is yours at once (the rocks, the daily rock, and hazards 3 to 5 as cores are cleared) and what is then earned (the rigs, and a paint job for mastering each rock). Everything behind it points to the unlock card instead of hiding: the workshop row shows a Full game button, the hazard chip and a "More rocks in the full game" button on the drop card open it, the home button reads "Daily rock · full game", and the daily card shows today's rock with an Unlock button in place of Drop. Settings carries the purchase and Restore purchases. Ownership is saved as `full` in the save; a purchase that is later refunded does not take it away again.
- **Mastery.** A card of 30 squares, six rocks by five hazard levels. Clearing a rock's core fills its square whether or not the rig lifts off, and fills the easier ones on that rock too, so nobody has to go back down. The save keeps the hardest level cleared for each rock (`mastery`); cores cleared before this existed were not recorded by rock, so older saves start with an empty card. A full row earns that rock's paint job, and the full card earns one more, the Motherlode. The daily rock counts.
- **Paint.** 19 paint jobs in `data/paints.json`: 12 cost ore, for free players too, and 7 are only ever earned by mastery. One paint covers every rig, and shows on the home screen, in the run, on the flight and on the icons. It changes nothing in a run and never touches the simulation. It gives ore a use once the workshop is bought out, so the "next" line on the results names a paint only when everything that changes a run is owned. Paints keep clear of the greens the sleepers wear. Real money never buys paint.
- **Accessibility settings.** The document asks for a route flash kept on screen, high contrast, 75% speed, mirrored buttons for left hands and text that follows the system size. Steady routes and less motion came first. **Slower game** runs the rock's clock at 0.75 of real time, so double speed runs at 1.5 and the speed button reads ¾× or 1½×; the simulation itself is untouched, so replays and the daily rock are the same rock in every respect but how long it takes in real time. **Left-handed** reverses the action row (Lift off on the left) and moves the pause button to the right of the status strip; the device row stays in its order. **High contrast** repaints the rock: one plain dark shade for rock, hard rock lighter and hatched so it reads by pattern too, lighter tunnels and rim, ore in a white ring at a larger size, a stronger shade on unscanned rock, and a pale halo under every sleeper that is awake. **Larger text** scales text under 20 px by 1.2 (capped at 20) on every card and over the board; the status strip and the tray keep their sizes, as they have no room to grow. Godot cannot read iOS's own text size setting without native code, so this is an in-game switch for now. The pause menu offers six of the nine switches; settings has all of them, in two groups.
- **The store.** `game/store.gd` speaks to StoreKit 2 through the `StoreKitManager` class of [GodotApplePlugins](https://github.com/migueldeicaza/GodotApplePlugins) (MIT) when that library is in the build. The product is the non-consumable `com.helix.drillbot.unlock`. The app asks for the product and the player's current purchases at launch, asks about purchases again on returning to the app and on opening the unlock card while the full game is not owned, saves the unlock before telling Apple it was delivered, finishes every transaction it is given, and also accepts a purchase that arrives later (Ask to Buy, a purchase on another device, a promo code). Restore purchases syncs with the App Store and checks again, even when the sync fails, since the phone may already know of the purchase. If the product has not come back, opening the unlock card asks again, and Buy says why it cannot sell: still asking, could not reach the App Store, or the App Store has no such product for this app. Debug builds log every answer from the App Store to `store_log.txt` in the app's data folder. Without the library, the game run from the project uses a stand-in store whose Buy unlocks at once; an exported app without it, debug or release, says the App Store is not available. Test builds before 1.0 had switches in Settings to open everything; a save that still has them on gets back what the player really had (`Progress.read`). The library is not kept in the repository: its prebuilt releases are no longer published, so `tools/build_apple.sh` builds it from source on the Mac (below).
- **Game Center.** `game/center.gd` keeps two leaderboards (a daily rock board that starts again each UTC day, and the best haul from one drop) and the ten achievements in `data/center.json`; `game/center_apple.gd` is the only file that speaks to GameKit, through the Game Center half of GodotApplePlugins, and the tests put `tests/fake_apple.gd` in its place. Signing in is optional. The game asks at launch once a first run is over, which is silent for a player who already uses Game Center, and the trophy on the home screen asks again or opens Apple's own screen. **Every score is replayed before it is sent**: when a run ends, its recorded seed and moves are played again on a worker thread, and the score and achievements are read from that second playing; a record that does not come out the same earns nothing. A daily must also be that day's rock flown with the daily kit. What was earned waits in the signed save until Apple has taken it (a daily score until the board shows it, since a board that is not running accepts scores and keeps none), so runs flown offline or signed out count later, except a daily, which is dropped when its UTC day ends. One try is one score: if the account already has a score on today's board, from another device or before a reinstall, that one stands. The board's own start date guards against a phone with its date moved. The guided drop, whose broods are smaller, does not count for best haul. This stops edited records and saves; it does not stop someone who scripts a good run, since that is a legal set of moves. What to enter in App Store Connect is in `docs/site/game-center.md`, with the pictures beside it.
- **Modifiers.** Dense adds 16 to the hardness bias (about 50% more hard rock) and 30% more ore veins. Twin nests pairs the ordinary nests in generation order, shallowest first, and waking either one wakes its partner; the nests are not moved closer together. The Hive has one nest, so it never carries Twin nests, nor is it offered Lullaby or the contract to gather amber (`notOn` in the data). Brittle doubles a seismic charge's collapse (6 tiles) and halves the time a borer takes to dig a tile. Short window and the hazard's nine minutes do not stack: the shorter wins.
- **Contracts.** Every drop that is not a guided one may offer up to three, on a card before digging starts. Each row is a goal, its tier (Easy, Medium or Hard), its stake and what it wins; there are no clients or quotes. A tap ticks a row and a second tap unticks it; **Start digging** takes the ticked ones and leaves the rest. **Quit to home** calls the drop off as if it was never chosen: no run is kept, and amber loaded into it waits for the next. Progress shows in a line under the tremor meter, two or three words a contract (`short` in the data), and in full in the pause menu; a toast says when one is met, and the results card says what each won or lost. The 28 templates and the tier table are in `data/contracts.json`; the checks are in `sim/contracts.gd` and read only the run's statistics, so they never change how a run plays and the golden runs are unaffected.
- **Back to digging.** The results card's main button flies the same kind of rock again ("Iron again") at the picked hazard level: a new rock, the one the drop card would offer, with any modifiers named on the button. **Other rocks** opens the drop card. After the daily, or while the next drop is the guided one, there is a single Drop again. A line above names the cheapest thing in the workshop still out of reach, and how much more ore it takes.
- **Resuming.** A saved run is a seed and a log, so resuming plays it forward from the start. That runs on a worker thread as soon as the home screen offers the run, and the run stays saved until it is ready.
- **Stakes.** Taking a contract stakes ore from the bank or amber from the run's starting hold, set by its tier: 25, 50 or 90 ore, or 1, 2 or 3 amber. Ore leaves the bank the moment the card closes. Amber leaves the hold before the first tick, and the run's saved loadout is changed to match, so a replay starts with the same amber. Meeting the contract pays back 50, 125 or 360 ore (2, 2.5 and 4 times the stake), or 2, 5 or 12 amber, into the bank or the next drop's hold (up to 12 amber waiting); missing it, or ejecting from a contract that needs a lift-off, loses the stake. Fifteen templates also add a random locked upgrade to the pool when met.
- **Only contracts the player can afford.** A contract is offered only if its stake fits the player's ore or starting amber, and amber is the stake about one time in three when both fit. Ticked rows count against what is left, and a row the rest cannot cover is greyed out and cannot be ticked. With nothing to stake no contract fits, the card is skipped and the run has none. The offer takes three different kinds of job, one from each tier where it can, and while upgrades are still locked one of them pays an upgrade.
- **The upgrade pool.** A new player's runs draw from 13 of the 27 upgrades (the plain stat ones: dig speed, quiet bit, armor, deep scan, haulers, overcharge, long barrels, capacitors, doors, plating, field repairs). The other 14 come from contracts met. The document's split is 16 of 40.
- **"Lift off with" means it.** Contracts about the hold, the hull or the clock count only if the rig lifts off; ejecting or being stranded misses them. Contracts about kills, digging or nests count the moment they are met and stay met, even if, say, a device is lost after the second nest falls.
- **Tiers follow measured rates.** A contract pays for itself when it is met more often than its stake over its payout: 50% of the time for Easy, 40% for Medium and 25% for Hard. The tiers and targets were set from bot runs on all six rocks at hazard 1, which play for ore and not for the contract. By accident the Easy ones are met in about 63 to 87% of runs, the Medium ones in about 32 to 55% and the Hard ones in 5 to 23%. (Measured again when the tremor marks came down: "Clear 3 nests" had gone from 45% to 77%, so it and its no-doors twin now ask for 4, and the amber one asks for 6 instead of 4.) A few the bots never try (charges, digging into a nest, gathering amber, no sentries, frozen tiles, the last half minute) are placed by judgment. A player who plays for a contract does better: "lift off with 100 ore and 150 seconds to spare" was open at some point in about half the runs, though the bots stayed on and ended 17% of them that way. Targets are the same at every hazard level: on Iron at hazard 3 and Tide at hazard 4 the kill contracts are met more often and the ones about losing nothing less often, and most stay near their tier.
- **The core shows from the start.** A broken green ring marks the core's chamber before any scan, so there is something to aim for or keep away from. It is drawn on the board only: the simulation still counts the core as hidden, and what is in it stays unknown.
- **A run carries its loadout and its terms.** The devices, bonuses, hazard level and modifiers a run started with are saved with its seed and log, so a saved run resumes, and a recorded run replays, with the loadout it had even after the player buys more.

## Balance, as it stands

Gate 2 (below) changed Iron's and Hollow's tremor marks, Hollow's caverns, the bore worm, the Matriarch's brood, the rime queen and Lava's boss, and taught the bots to keep both of a two-drill rig's drills at work. The tables in this section were measured before that and are kept as the record of how the balance got here; Gate 2's tables are the current numbers. Tide came after Gate 2 and is measured only there.

### Reactive bots

The first bots placed three devices when a run started and never touched them again, so they were a floor for any player who reacts. The bots in `sim/bots.gd` now react, and `tools/balance.gd` uses them unless given `--bots static`. On top of its layout, a reactive bot:

- works out the road every waking brood and every loose sleeper will take to the rig (the same road the game draws), and every half second puts a sentry or coil where it covers the most of that road, moving one that covers none when power is short;
- stops digging while a wave is on and the next tremor mark is within six tiles' worth of tremor, so two nests do not wake on top of each other, and goes back to work when the tunnels are quiet;
- takes upgrades from a ranked list (relics, then hull and defense, then hauling, then digging) instead of the first card.

It reacts instantly and never misjudges a road, so it is an upper bound: a person sits between the two kinds of bot. The recorded hashes in `tests/golden.txt` still come from the static bots.

Iron, hazard 1, Prospector, 100 seeds; lifted off and mean ore:

| Policy | Reactive | Static |
| --- | --- | --- |
| Straight shaft | 98%, 134 | 77%, 107 |
| Comb | 96%, 133 | 78%, 96 |
| Spiral | 95%, 124 | 67%, 76 |
| Wide loop | 91%, 98 | 74%, 74 |
| Combination | 95%, 113 | 70%, 70 |

Reacting lifts every layout, the winding ones most: the spiral goes from 21 points behind the shaft to 3, as Gate 1's players found. The shaft still leads both columns, but by 2 points of survival and 1% of ore, which is no dominant layout. Hazard 1 is the teaching level, so a player who reacts well should rarely lose there.

Every rock at hazard 1, reactive bots, 100 seeds:

| Policy | Iron | Ice | Hollow | Hive | Lava |
| --- | --- | --- | --- | --- | --- |
| Straight shaft | 98%, 134 | 98%, 94 | 96%, 125 | 96%, 186 | 99%, 119 |
| Comb | 96%, 133 | 100%, 89 | 97%, 122 | 100%, 158 | 98%, 123 |
| Spiral | 95%, 124 | 98%, 78 | 99%, 119 | 99%, 148 | 99%, 105 |
| Wide loop | 91%, 98 | 99%, 67 | 91%, 101 | 93%, 115 | 92%, 84 |
| Combination | 95%, 113 | 98%, 83 | 96%, 113 | 97%, 154 | 93%, 110 |

The rocks differ more in ore than in danger once the bot reacts: Ice is the lean one, the Hive the rich one. Reactive bots now reach the core in up to 11% of runs, so the bosses are met at last.

Hazard levels on Iron, reactive bots, 60 seeds (100 at hazard 1), with the levels as now set (see Hazard levels above):

| Policy | 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- |
| Straight shaft | 98%, 134 | 93%, 142 | 68%, 108 | 47%, 98 | 35%, 75 |
| Comb | 96%, 133 | 88%, 116 | 85%, 136 | 82%, 143 | 40%, 72 |
| Spiral | 95%, 124 | 92%, 118 | 78%, 117 | 77%, 125 | 47%, 76 |
| Wide loop | 91%, 98 | 87%, 97 | 70%, 91 | 57%, 86 | 40%, 63 |
| Combination | 95%, 113 | 88%, 115 | 70%, 103 | 68%, 102 | 47%, 77 |
| Mean | 95% | 90% | 74% | 66% | 42% |

With the old levels the reactive bots lifted off in 95%, 94%, 87%, 49% and 42% of runs: no real change until 4, then half the runs lost at once. Mean ore per run stays between 110 and 120 up to hazard 4 because the higher levels pay more, so a player who survives them is paid for it. The straight shaft suffers most as waves grow: one road, so every brood meets every device in the same place, and a big enough brood walks through.

Rigs at hazard 3 on Iron, reactive bots, 60 seeds:

| Policy | Prospector | Mole | Bastion | Ghost |
| --- | --- | --- | --- | --- |
| Straight shaft | 68%, 108 | 65%, 112 | 68%, 119 | 78%, 148 |
| Comb | 85%, 136 | 67%, 114 | 85%, 117 | 88%, 134 |
| Spiral | 78%, 117 | 67%, 100 | 75%, 96 | 82%, 126 |
| Wide loop | 70%, 91 | 68%, 86 | 78%, 117 | 78%, 102 |
| Combination | 70%, 103 | 78%, 114 | 82%, 125 | 80%, 118 |
| Mean | 74%, 111 | 69%, 105 | 78%, 115 | 81%, 125 |

Within about 7 points of the Prospector each. The Ghost comes out a little ahead, and this time the bot does use its strength: holding the drill near a mark and waking fewer nests (1.4 waves a run against 2.1). The Mole is the riskiest and the Bastion the steadiest.

### Static bots

The figures from here on were measured with the static bots, before they learned to react.

The balance run on 200 seeds, hazard 1, Iron asteroid, Prospector rig:

| Policy | Lifted off | Ore banked (mean) | Waves cleared | Hull at end |
| --- | --- | --- | --- | --- |
| Straight shaft | 79% | 106 | 1.9 | 69 |
| Comb | 81% | 102 | 2.1 | 78 |
| Spiral | 63% | 66 | 1.7 | 47 |
| Wide loop | 69% | 60 | 1.4 | 52 |
| Combination | 66% | 67 | 1.3 | 44 |

No policy leads both columns: the comb survives most and the shaft banks most. Layouts built on a straight trunk still beat winding ones in the simulation.

That disagrees with Gate 1, where winding play beat straight and a mix did best. The likely reason is the bots, not the rules. A bot places three devices when the run starts and never moves them, and never reacts to a wave. Winding layouts pay off through reaction: moving devices to where a brood breaks in, shutting a door, sending sleepers the long way round. So these numbers are a floor for winding layouts, not a verdict. Retuning until static bots prefer winding would probably make winding too strong for a person who plays reactively.

The combination bot is the closest to how a person plays. It runs a straight haul road under a sentry with a blast door on it, and a winding detour beside it with a coil where the detour leaves the road. Haulers pass the door and sleepers cannot, so sleepers take the long way round. The bot shuts the door only once the detour is dug, and only if a way round exists.

Changes in this round: sleepers speed up on long straights, arc coils get past a shellback's front armor, and the bots gained the combination policy. The straight shaft's lead on survival is gone (it was 84% against the comb's 79%), but the trunk layouts remain ahead.

On Ice (same 200 seeds, `--asteroid ice`):

| Policy | Lifted off | Ore banked (mean) | Waves cleared | Hull at end |
| --- | --- | --- | --- | --- |
| Straight shaft | 83% | 75 | 1.8 | 73 |
| Comb | 87% | 71 | 2.1 | 85 |
| Spiral | 72% | 49 | 1.8 | 63 |
| Wide loop | 59% | 34 | 1.1 | 45 |
| Combination | 70% | 52 | 1.6 | 54 |

Ice is safer than Iron and leaner: survival is a little higher, because tunnels that freeze close routes to sleepers as well, but ore is about 30% lower, because branches nobody walks freeze and strand what lies beyond them. The ring suffers most: one of its two sides always goes quiet and freezes. The bots never re-dig a frozen branch on purpose; a person will. If players pass Ice over, its ore is the dial to turn (`veins` in `data/asteroids.json`).

### By hazard level

100 seeds on Iron (`--hazard N`; at 3 and up each seed draws its own modifiers, as the drop screen does). Lifted off, then mean ore banked:

| Policy | Hazard 1 | 2 | 3 | 4 | 5 |
| --- | --- | --- | --- | --- | --- |
| Straight shaft | 75%, 105 | 58%, 84 | 47%, 72 | 27%, 53 | 27%, 45 |
| Comb | 80%, 104 | 60%, 79 | 50%, 73 | 20%, 43 | 20%, 35 |
| Combination | 66%, 71 | 47%, 42 | 38%, 41 | 28%, 29 | 28%, 24 |

The bots never clear a core at any level: they lift off when the rock runs dry or the hull drops to 40%, before the core wakes. So hazard 5's tougher boss never reaches them, and 4 and 5 differ only in the 10% kept on ejection. The large step is from 3 to 4, from the second modifier. People playing reactively, with workshop bonuses, will do better than these static bots, as at hazard 1.

Each modifier alone at hazard 3 (`--mods <id>`), lifted off and mean ore:

| Modifier | Shaft | Comb | Combination |
| --- | --- | --- | --- |
| Short window | 62%, 114 | 73%, 113 | 55%, 64 |
| Brittle | 58%, 91 | 62%, 86 | 47%, 44 |
| Gassy | 56%, 82 | 69%, 91 | 37%, 33 |
| Dense | 50%, 83 | 57%, 81 | 48%, 52 |
| Rich veins | 44%, 84 | 41%, 85 | 31%, 43 |
| Dark | 38%, 53 | 40%, 57 | 32%, 30 |
| Light sleepers | 26%, 41 | 29%, 44 | 25%, 23 |
| Twin nests | 31%, 29 | 14%, 21 | 14%, 15 |

With the borer added, Brittle measures 64%, 99 for the shaft, 71%, 96 for the comb and 48%, 61 for the combination: still one of the gentler modifiers, because the bots lift off before many borers arrive.

Twin nests and Light sleepers are far harsher than the rest; both make sleepers come sooner and in bigger groups. Short window is a gift to anyone who leaves early, as these bots do, because its +40% ore costs them nothing. These are the document's numbers, unchanged. The dials are in `data/hazards.json`.

### After the borer and brood guard

The same 100 seeds, hazard 1, lifted off and mean ore:

| Policy | Iron | Ice | Iron, hazard 3 |
| --- | --- | --- | --- |
| Straight shaft | 77%, 108 | 79%, 73 | 45%, 82 |
| Comb | 74%, 100 | 92%, 75 | 55%, 86 |
| Spiral | 78%, 82 | 78%, 60 | 46%, 61 |
| Wide loop | 76%, 70 | 60%, 41 | 50%, 54 |
| Combination | 73%, 76 | 64%, 54 | 40%, 49 |

The winding layouts gained: a borer ignores the maze but walks into the rig's gun, so it costs the rig hull instead of costing haulers and devices, and a borer's place in a wave is a place a stalker or spitter does not take. A first build that had the guard spend wave budget made waves weaker still, so the guard now comes on top. The trunk layouts are about where they were. These bots never move a sentry onto a borer's line or collapse its tunnel, so a person will meet borers with more than the rig's gun.

### Ice, with the rime queen

The same 100 seeds, hazard 1 (`--asteroid ice`), after the rime queen and the borer's way round, with the Ice column above for comparison:

| Policy | Ice now | Ice before |
| --- | --- | --- |
| Straight shaft | 78%, 71 | 79%, 73 |
| Comb | 92%, 76 | 92%, 75 |
| Spiral | 79%, 60 | 78%, 60 |
| Wide loop | 58%, 40 | 60%, 41 |
| Combination | 66%, 55 | 64%, 54 |

Within a point or two everywhere: no bot run reached the core (0% in every row), so the bots never met the queen, and the borer's change only matters where a nest sat on its line. Her tests check that the tunnel behind her freezes, that a hauler cut off below her is lost and one with a second way round is not, and that the tile under the rig never freezes.

### Hollow

The same 100 seeds, hazard 1 (`--asteroid hollow`), lifted off and mean ore, with Iron from the table above:

| Policy | Hollow | Iron |
| --- | --- | --- |
| Straight shaft | 82%, 101 | 77%, 108 |
| Comb | 88%, 106 | 74%, 100 |
| Spiral | 71%, 70 | 78%, 82 |
| Wide loop | 60%, 53 | 76%, 70 |
| Combination | 55%, 55 | 73%, 76 |

Hollow turns Gate 1's lesson round: winding layouts do worse, because the caverns already give sleepers short roads past any maze, and trunk layouts that keep the fight near the rig do better. That fits a rock whose problem is defense rather than digging. With Iron's tremor marks Hollow was the easiest rock (94% lifted for the shaft); halving them brought the winding layouts down more than the trunks. No bot run reached the core (0% in every row), so these numbers say nothing about the bore worm; its tests check that it loops, digs, chews a door on its route and reaches the rig.

### Hive

The same 100 seeds, hazard 1 (`--asteroid hive`):

| Policy | Hive | Iron |
| --- | --- | --- |
| Straight shaft | 33%, 79 | 77%, 108 |
| Comb | 57%, 103 | 74%, 100 |
| Spiral | 61%, 90 | 78%, 82 |
| Wide loop | 62%, 82 | 76%, 70 |
| Combination | 45%, 78 | 73%, 76 |

The Hive is the hardest rock, and the opposite of Hollow: every stage climbs the same tunnel from one chamber, so a straight shaft hands each brood a road to the rig, and the winding layouts survive best. Ore per run is no higher than Iron's even though the rock is worth half as much again, because so many runs end in ejection. The bots woke two to three stages a run and only one run in a hundred reached the Matriarch. If players find it too punishing, the dials are the tremor marks and `hardBias` in `data/asteroids.json`.

### Rigs

The same 100 seeds, hazard 1, Iron (`--rig`), lifted off and mean ore:

| Policy | Prospector | Mole | Bastion | Ghost |
| --- | --- | --- | --- | --- |
| Straight shaft | 77%, 107 | 78%, 116 | 83%, 133 | 88%, 131 |
| Comb | 74%, 100 | 79%, 98 | 82%, 110 | 90%, 122 |
| Spiral | 77%, 82 | 52%, 62 | 69%, 88 | 66%, 91 |
| Wide loop | 75%, 70 | 69%, 78 | 69%, 71 | 76%, 87 |
| Combination | 73%, 77 | 52%, 64 | 58%, 82 | 60%, 78 |

No rig wins everywhere, and each plays differently. Every new rig is best on a trunk and worst on the winding layouts: the Mole's thin hull pays for long tunnels, the Bastion's louder drill wakes more nests on a long dig, and the Ghost has no gun for the sleepers that reach it. A static bot cannot use what the Ghost is for (digging far while waking little), so these numbers undersell it in a careful player's hands, and they say nothing about the Mole's two faces in a player's plan; the bots dig one path at a time.

### After the last upgrades

The same 100 seeds, hazard 1, Iron, Prospector, with all 40 upgrades in the bots' pool (they take the first card in a hand, and a relic always comes last, so they never pick one), against the Prospector column above:

| Policy | Now | Before |
| --- | --- | --- |
| Straight shaft | 77%, 107 | 77%, 107 |
| Comb | 78%, 96 | 74%, 100 |
| Spiral | 67%, 76 | 77%, 82 |
| Wide loop | 74%, 74 | 75%, 70 |
| Combination | 70%, 70 | 73%, 77 |

Mostly within the noise of 100 seeds. The spiral lost the most, which fits wide bore (a bot that takes it digs twice the tunnel and twice the tremor, and a spiral is the longest dig). The new upgrades that pay off through a player's hands (backfill, the seismograph, the charge crate's free charges) do nothing for these bots.

### Lava

The same 100 seeds, hazard 1 (`--asteroid lava`):

| Policy | Lava | Iron |
| --- | --- | --- |
| Straight shaft | 79%, 100 | 77%, 108 |
| Comb | 86%, 95 | 74%, 100 |
| Spiral | 69%, 63 | 78%, 82 |
| Wide loop | 68%, 58 | 76%, 70 |
| Combination | 61%, 60 | 73%, 76 |

A first build with fewer, smaller pockets, Iron's tremor marks and fewer gas pockets came out easier than Iron (72% to 96% lifted): the bots opened a pocket only once every two to ten runs, and every drill lost to lava meant less digging and so fewer waves. Bigger seams, Iron's gas and slightly lower marks put it a little harder than Iron, hardest on the winding layouts, whose long tunnels run under more pockets. These bots never open a pocket on purpose to burn a brood, so a person who scans will find it easier.

Wave strength is set by four constants at the top of `sim/world.gd` (`WAVE_BASE` and its neighbors) and by each enemy's `cost` in `data/enemies.json`.

One bot run takes about 1.6 seconds of processor time in GDScript. Under a third of that is the simulation itself (about 40 microseconds a tick); most of the rest is the bot working out where to dig next (`dig_toward` in `sim/bots.gd`), which is the first place to look if the tool feels slow. The tool splits the work across one process per core: the 1,000 runs above took eight minutes on a 4-core machine, so the 1,000-seed run is about 40 minutes there.

## Gate 1: does tunnel shape matter?

**Passed, December 2026,** on the developer's own play on iPhone: winding tunnels did better than straight ones, and a mix of the two did best. The tools below are for checking the same thing with other testers.

The design document's first gate asks whether testers dig differently once they have seen a wave. The game records every run, finished or abandoned, as its seed and input log in a `runs` folder, which replays it exactly.

**Getting the runs.** The folder is private to the app (see Where the game keeps its files, below). From a phone connected to a Mac with Xcode:

```bash
xcrun devicectl device copy from --device <device id> --domain-type appDataContainer --domain-identifier com.helix.drillbot --source "Library/Application Support/DrillBot/runs" --destination runs
```

`xcrun devicectl list devices` gives the device id. This works for builds installed from Xcode; testers on TestFlight will need a way to send runs from inside the game, which is not built yet. On a desktop the runs are in Godot's data folder for the project (Project, Open User Data Folder in the editor).

**Reading them.** Put the files in one folder and run:

```bash
godot --headless --path . --script res://tools/gate1.gd -- path/to/runs --out gate1
```

It prints a table and writes `gate1/report.md` with a map of each run: tunnels dug before the first nest woke in orange, after it in cyan, devices as white (before) and pink (after) squares.

**How it judges.** Every run's shape changes as it goes on, from the opening layout to mining branches, wave or no wave. So the tool compares only the last 30 tiles dug before the first wave with the first 30 after it, and measures the share at junctions, bends, straights and dead ends, and the average straight-lane length. It replays the five scripted bots on the same asteroid for reference: they never react to waves, so their shift is the change that happens anyway. A player whose shift is larger than every bot's dug differently after the wave. The bots' range is wide (on test seeds, from about 55 to 210), so only a clear change registers. Treat the verdict as a pointer to the maps, and watch testers play.

The baseline costs about four seconds per asteroid; `--no-baseline` skips it and gives the measurements without a verdict. A run recorded under different rules replays differently, and the report says so.

## Gate 2: does every rock, rig and boss play fair and differently?

**Passed.** All 70 checks pass, Tide's included. Run it with:

```bash
godot --headless --path . --script res://tools/gate2.gd -- --seeds 40 --trials 80
```

It plays the reactive bots in three parts, about 4,300 runs and trials, in about 17 minutes on eight cores, and prints every check with pass or FAIL. The conditions are written at the top of `tools/gate2.gd`.

- **Rocks.** Every rock with every layout at hazards 1 and 3. Fair: each rock lifts off in 85% of runs or more at hazard 1, with no layout under 75%; at hazard 3 the rocks lie within 20 points of each other and none is both 10 points safer and 10% richer than another; no layout leads both lift-off (by 10 points) and ore (by 10%). Different: each rock's twist shows in play (Ice freezes tunnels, Lava floods them, Tide's water rises 10 rows or more, Hollow's nests wake sooner, Hive banks most and its stages come quickly), and any two rocks differ by 20% on two measures of how a run goes.
- **Rigs.** Every rig on every rock at hazard 2. Fair: each within 10 points and 20% ore of the Prospector. Different: the Mole digs 15% more, the Bastion ends with 15% more hull, the Ghost wakes 15% fewer nests per tile.
- **Bosses.** A boss trial plays a normal run until the boss's turn (its tremor mark, or the first quiet moment once the bot has nothing left to dig or four minutes of window remain), wakes the core, calls the drill home and defends: once moving sentries and coils onto the boss's road, once leaving them. Fair: the moving defense beats or holds the boss in 30% of trials or more, ends better than the still one in 10% or more, and the boss first reaches the hull 20 seconds or more after its turn. Different: each boss does its own thing in most trials (a brood of 20, 40 tiles dug, 10 tiles frozen, a pocket burst, 5 tiles swum), and no rock borrows another's boss.

**What the first run found, and what changed.**

| Found | Change |
| --- | --- |
| Lava borrowed Iron's Matriarch | A boss of its own, the cinder mother (see above) |
| The bore worm was beaten or held in 8% of trials, and moving devices made no difference: it killed the rig in seconds once it arrived | 400 health and 20 damage (was 900 and 30): now 38%, and moving devices ends better in 32% of trials |
| The bots never weighed the worm's route, which the player is shown | They now count its whole route as road, rock and all, since a coil reaches through rock |
| Iron at hazard 3 was the hardest rock (71%) and paid less than Hive, which was safer: a trap. With three nests, Iron's core woke at its fourth tremor mark, the other rocks' at their fifth | Iron's marks are 60, 150, 270 and 440 (were 60, 140, 240, 360 and 500, the last never waking anything). Iron at hazard 3 now lifts off in 83% of runs, hazard 1 in 98% |
| The Mole dug no more than the Prospector | The bots: a single planned tunnel left the second drill waiting. Bots with two drills now plan two tunnels apart |
| Three measures were wrong: Ice's freezing counted only the queen's, Hive's twist was measured as ore per tile, and rocks were compared at hazard 1, where every rock is easy | Fixed in the tool. Rocks are now compared at hazard 3, with three more measures: nests that wake, tiles frozen, pockets burst |

**What the second run found, and what changed.** Five checks failed, all near misses.

| Found | Change |
| --- | --- |
| Hollow and Lava differed by 20% only in pockets burst | Hollow's caverns are bigger (about 36% of the rock, was 31%) and its marks a little later (35, 100, 175, 270 and 380, were 30, 90, 160, 250 and 360). Hollow now banks 0.81 ore a tile dug against Lava's 0.59, and lifts off as often as before at hazard 3 (84%) |
| The Mole dug 11% more than the Prospector, though on Hive, where every run goes to the clock, no more at all | The bots: they planned new tunnels only once the whole plan was dug, so the drill that finished first stood idle until the other was done. A drill left waiting now gets a tunnel of its own, as a player would give it. The Mole now digs 34% more, lifts off 7 points less often, and banks 3% more ore |
| The Matriarch on Iron was beaten or held in 29.6% of trials, the rime queen in 29% | Less bite did nothing for the Matriarch (the rig is lost to her brood, not to her), so her brood comes every 5 seconds (was 4): 44% on Iron, 39% on Hive, still a brood of 60 or more. The rime queen has 620 health and 26 damage (was 700 and 30): 36% |
| Iron at hazard 3: the comb led both lift-off and ore | The tool counted any lift-off lead, one run in 20, though the condition it states is a lead of 10% in both. It now counts 10 points. The comb still leads Iron at hazard 3 by 5 points (95% to the spiral's 90%) and 15% ore: worth watching in play, not a dominant layout by the gate's own rule |

Hollow with much bigger caverns (about 41% open) or with three nests was tried and dropped: both cost 10 or more points of lift-off at hazard 3. So were calmer nests and more pockets on Lava, which left Iron and Lava different only in lava.

**What Tide's run found, and what changed.** Tide was added after Gate 2 and run through it before it shipped.

| Found | Change |
| --- | --- |
| Bots sat on the rig until the window closed: they planned tunnels through the water and waited for ore the water had taken | Bots plan only through dry rock, and lift off once no loose ore is within dry reach. They also dig for known ore in the 12 rows above the water first, as the rock's tag tells the player |
| Too lean: with water from 45 seconds and a row every 14 seconds, the bots banked well short of Iron | Water from 60 seconds, a row every 20, and richer veins (14, 9 and 6, were 11, 7 and 5): now 107 ore at hazard 3 against Iron's 119 |
| The undertow never healed: the bots meet it on dry rock near the rig, where their devices are, so the water never had a hurt undertow to mend | Its own thing is now measured as swimming: it swims 5 tiles or more in 70% of trials. Healing stays, as the cost of fighting it in the water, which the bots never do |

**What the sooner marks changed.** A review found runs too quiet: about two waves and two upgrade picks against the design's four to six, with Iron's last two marks beyond the 210 tiles a run digs, and a core cleared in only one or two runs in a hundred at hazard 1. The marks now come sooner on every rock, and waves grow by 1 from one to the next (`WAVE_PER_WAVE`, was 5) so that more of them do not end more runs. The gate was run three times, the last two with 40 seeds a layout. The bots now meet about three waves a run on Iron and Ice, up to four on Hive, and clear a core in about 9% of runs at hazard 1 (was 2%) without aiming for it, though in only 5% on Iron and 1% on Ice: still under the design's four to six waves, as far as the marks can go before the bots start losing runs.

| Found | Change |
| --- | --- |
| With the old growth, sooner marks cost Iron 15 points of lift-off at hazard 1 and Ice 10, and Iron's weakest layout lost half its runs | Growth of 1 a wave |
| Iron's and Ice's bosses woke too often at hazard 3 | Their last marks stay later: 360 and 370 |
| Iron and Ice differed by 20% only in tiles frozen | Iron's marks are 60, 140, 220 and 360: it now also banks more a tile |
| The Mole met the marks soonest: 11 points less lift-off than the Prospector | It shakes the rock 85% as much a tile (was 100%): now 2 points less |
| Lava's loop lifted off in 70% of runs at hazard 1 | Marks of 50, 105, 160, 220 and 290 |
| Tide at hazard 3 was both less safe and poorer than Hive and Lava | Marks of 50, 110, 170, 240 and 315 |

**What leveling Ice changed.** Ice is the only second rock a free player gets, and it paid about 30% less than Iron. It now has more veins (17, 10 and 6, were 10, 6 and 4) and banks 99 ore at hazard 1 to Iron's 121, and 107 to 129 at hazard 3. Richer veins alone left it different from Iron only in freezing, so its marks also come sooner (50, 100, 155, 225 and 340, were 60, 120, 185, 265 and 370): it wakes about a quarter more nests a tile dug than Iron at hazard 3, and lifts off as often as before. All 70 checks passed on the rerun, 4,320 runs and trials. A saved run holds only its commands, so this raised `RULES` to 3.

**Where it stands** (40 seeds a layout, 80 boss trials a rock):

| Rock | Lifted, hazard 1 | Lifted, hazard 3 | Ore, hazard 3 | Nests woken a run, hazard 1 | Best layout, hazard 3 |
| --- | --- | --- | --- | --- | --- |
| Iron | 96% | 91% | 129 | 2.8 | comb |
| Ice | 98% | 92% | 107 | 3.4 | shaft |
| Hollow | 94% | 84% | 123 | 3.2 | spiral |
| Hive | 96% | 92% | 155 | 4.3 | shaft |
| Lava | 94% | 94% | 117 | 3.9 | comb |
| Tide | 98% | 85% | 105 | 3.1 | shaft |

| Rig (hazard 2) | Lifted | Ore | Tiles dug | Hull at the end | Waves per 100 tiles |
| --- | --- | --- | --- | --- | --- |
| Prospector | 94% | 123 | 189 | 95 | 1.81 |
| Mole | 92% | 130 | 261 | 64 | 1.45 |
| Bastion | 96% | 127 | 169 | 117 | 2.15 |
| Ghost | 91% | 127 | 201 | 72 | 1.19 |

| Boss (hazard 2) | Beaten or held, moving / still | First reaches the hull | Its own thing |
| --- | --- | --- | --- |
| Matriarch, Iron | 61% / 19% | 47 s | brood of 60 |
| Rime queen, Ice | 58% / 25% | 51 s | 32 tiles frozen |
| Bore worm, Hollow | 49% / 13% | 46 s | 70 tiles dug |
| Matriarch, Hive | 68% / 33% | 43 s | brood of 58 |
| Cinder mother, Lava | 79% / 57% | 39 s | 6 pockets burst |
| Undertow, Tide | 65% / 30% | 54 s | 12 tiles swum |

These are bot numbers, and the bots defend crudely: they move one device every half second and never dig to meet a boss. Passing says no rock, rig or boss is a trap or a gift for a bot that plays reasonably; how they feel in a person's hands is the next thing to learn. Some passes are thin: Hive and Lava are 7 and 9 points safer than Tide at hazard 3 and richer than it, just inside the 10-point rule, and Iron's comb still leads its other layouts by a few points. A change to any rock should be followed by a rerun.

## Building for iPhone and iPad

This needs a Mac with Xcode, Godot 4.8 and Godot's 4.8 export templates (in the editor: Editor, Manage Export Templates; or unzip the `templates/` folder of the `.tpz` from the Godot download page into `~/Library/Application Support/Godot/export_templates/4.8.stable/`).

From the project folder on the Mac:

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot tools/ios.sh sim
```

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot tools/ios.sh device
```

`sim` exports the Xcode project to `build/ios/`, builds it, and installs and launches it in a simulator. `device` builds an unsigned app for real iPhones and iPads, to check that it compiles.

The iOS preset is in `export_presets.cfg`. It packs the JSON in `data/` (Godot leaves plain JSON out otherwise), leaves out `tools/` and `tests/`, and keeps the app's files out of the Files app.

**The simulator build** is made in `build/simgame`, a copy of the project without the StoreKit and Game Center libraries, which are for devices only. Godot 4.8's official simulator library contains only Intel (x86_64) code, which the simulators for iOS 27, the iPhone Duo's among them, do not run. Build Godot's own source once to get one for Apple silicon (about four minutes); `tools/ios.sh sim` then uses it:

```
git clone --depth 1 --branch 4.8-stable https://github.com/godotengine/godot.git build/godot-src
python3 -m venv build/scons-env && build/scons-env/bin/pip install scons
cd build/godot-src && ../scons-env/bin/scons platform=ios target=template_debug arch=arm64 simulator=yes vulkan=no metal=no accesskit=no debug_symbols=no
```

Without it the simulator app is an Intel build, runs under Rosetta on iOS 26 and earlier, and links do-nothing stand-ins for AccessKit. Screen-reader support is missing in the simulator and nowhere else. Device builds use the matching arm64 libraries and need none of this.

**To run on your own iPhone or iPad, or upload to TestFlight,** put your ten-character Team ID (Apple Developer account, Membership details) in place of the placeholder `0000000000` in `export_presets.cfg`, run `tools/ios.sh device` once to export, then open `build/ios/DrillBot.xcodeproj` in Xcode, pick your phone and press Run. Use Product, Archive for TestFlight. After an export from Godot itself, run `tools/tidy_export.sh`: it takes out the blank camera and photo library permission texts Godot always adds. The game uses neither, nor the microphone, but Godot's library has code that can ask for the microphone, and Apple refuses an upload with such code and no text for it, so `export_presets.cfg` has one that says the game does not use it.

`game.gd` keeps the interface inside the device's safe area and in a centered column on wide screens; the starfield behind it fills the whole screen. Try other insets on a desktop with `-- --safe-area top,right,bottom,left` (in points). This layout has been checked with an iPhone 16 Pro's insets faked on a desktop; the earlier one ran on an iPhone 17 Pro Max and the iPhone 16 Pro simulator. Not yet seen on an iPad.

**The full-game purchase and Game Center.** Run `tools/build_apple.sh` once on the Mac (and again after a fresh clone). It clones GodotApplePlugins at a pinned commit into `build/vendor/`, builds its StoreKit and Game Center frameworks and the SwiftGodot runtime for iPhone (a few minutes the first time), and puts them as `.xcframework`s in `addons/GodotApplePluginsStoreKit/`, `addons/GodotApplePluginsGameCenter/` and `addons/GodotApplePluginsRuntime/`, which git ignores. Then re-import (`Godot --headless --path . --import`) and export as usual; Godot embeds them in the Xcode project, and `entitlements/game_center` in the preset adds the Game Center entitlement. Debug builds log what Game Center answers to `center_log.txt` in the app's Documents. The library needs iOS 17, which `export_presets.cfg` sets. It is built for devices only, so the simulator and desktop builds keep the stand-in store and show nothing about Game Center. In App Store Connect the app needs a non-consumable in-app purchase with the product ID `com.helix.drillbot.unlock` at $4.99, the Paid Apps agreement signed, and, for testing on a phone, a Sandbox Apple Account signed in under Settings, Developer.

**A folding iPhone** has two screens, both squarer than any other iPhone's, and `_folds` tells it by that. `play_area.gd` lays a drop out four ways:

| Held | Layout |
|---|---|
| Open, sideways | The rock on the left page; status, prompts, devices and cards on the right one, with nothing across the fold |
| Open, upright | The rock nearly as tall as the screen, everything else in a slim column beside it |
| Shut, upright | Status on top, the buttons in a slim column below the clock and camera |
| Shut, sideways | The two pages again, with the rock's only as wide as the rock |

Left-handed swaps the sides. Folding or opening the phone in the middle of a drop pauses it; turning it does not. On its short sides a card scrolls whatever does not fit. Every other device keeps one column and stays upright: the app's settings list only the upright position, `tools/fold_hook.cpp` (added to the Xcode project by `tools/tidy_export.sh`) lets the game ask for more, and `_allow_turning` asks only on a phone that folds.

**TestFlight.** `tools/testflight.sh` exports a release build, archives it (the build number is the commit count, so it always rises) and exports it for the App Store; `tools/testflight.sh upload` sends it to App Store Connect with the Apple account signed in to Xcode, and `archive` stops after the archive. Set `GODOT` to the Godot binary if it is not in /Applications. The App Store icon is `art/app_icon.png`, the Prospector rig taking off among the stars (its gun left off, so only the two legs show), drawn square and without transparency by `tools/make_icon.gd` (`-- all` renders its other poses to choose from); Godot's export already marks the app as using no non-exempt encryption, asks for full screen on iPad, and adds a privacy manifest.

The bundle identifier is `com.helix.drillbot`, matching the app record in App Store Connect that owns the full-game purchase; StoreKit only offers a product to the app it belongs to. Builds before this one used `com.opsoneiric.hollows`, which a phone treats as a different app with its own save.

## Where the game keeps its files

On iPhone and iPad the save and the recorded runs live in the app's private `Library/Application Support/DrillBot` folder. It is backed up with the device but does not appear in the Files app. Godot's own `user://` folder is the app's `Documents` folder, which the Files app can show, so the game does not use it for anything that matters. Builds before this one used `Documents`; the game moves those files on first launch. On a desktop everything is in `user://`.

The save file is signed. A save edited outside the game, or replaced with an unsigned one, is set aside as `save.json.rejected` and progress starts again, with a line on the home screen saying so.

This keeps players from editing their progress with the Files app or a text editor. It does not stop a determined one: the signing key ships inside the app, and anything stored on the device can be changed on a jailbroken phone or through a backup tool. What the save says is therefore not enough for a leaderboard: a score or achievement is read from replaying the run that earned it (see **Game Center**). Scores already checked and waiting to be sent do rest on the save's signature.
