# Every word the player sees

Made by `python3 tools/list_text.py`; run it again after text changes. Each entry gives the file and line (or the data entry) it comes from, so a change can name it.

How to read the text:

- `[color=#...]word[/color]` colors a word. `{ore}`, `{amber}` and `{power}` draw their icon in the line.
- `%d` and `%s` are filled in when shown: a number or a name. `%%` is a percent sign.
- Some lines are built from pieces ("Daily rock" plus "  ·  done"); the pieces are listed where they live.

## Contents

- [Rocks: the drop card, workshop and help](#data-asteroids) (`data/asteroids.json`, 12)
- [Rigs: the drop card and workshop](#data-rigs) (`data/rigs.json`, 12)
- [Devices: the tray and workshop](#data-devices) (`data/devices.json`, 16)
- [Sleepers and bosses](#data-enemies) (`data/enemies.json`, 17)
- [Upgrades and relics: the pick card](#data-upgrades) (`data/upgrades.json`, 80)
- [Hazard levels and modifiers: the drop card](#data-hazards) (`data/hazards.json`, 21)
- [Contracts: the contract card and results](#data-contracts) (`data/contracts.json`, 59)
- [Game Center achievements, as entered in App Store Connect](#data-center) (`data/center.json`, 30)
- [Workshop items and rig feats](#data-unlocks) (`data/unlocks.json`, 13)
- [Every screen and card: home, settings, help, drop, workshop, results, toasts](#code-game-game) (`game/game.gd`, 237)
- [The rig's spoken lines and the guided first drop](#code-game-voice) (`game/voice.gd`, 51)
- [Words drawn on the board during play](#code-game-board) (`game/board.gd`, 12)
- [Lock reasons on the drop card and workshop](#code-game-progress) (`game/progress.gd`, 5)
- [Purchase and restore messages](#code-game-store) (`game/store.gd`, 13)
- [How a daily score stands on its leaderboard, and sign-in trouble](#code-game-center) (`game/center.gd`, 6)
- [Why a tap was refused, shown as a toast](#code-sim-world) (`sim/world.gd`, 17)

<a id="data-asteroids"></a>
## Rocks: the drop card, workshop and help

`data/asteroids.json`

| Entry | Field | Text |
| --- | --- | --- |
| iron | name | Iron |
| iron | twist | Balanced rock. |
| ice | name | Ice |
| ice | twist | Fast to dig. Unused tunnels freeze after 90s. |
| hollow | name | Hollow |
| hollow | twist | Caverns link every nest. Early trouble. |
| hive | name | Hive |
| hive | twist | One giant nest wakes at every mark. Richest ore. |
| lava | name | Lava |
| lava | twist | Lava pockets burst and scorch tunnels. |
| tide | name | Tide |
| tide | twist | Water rises from below. |

<a id="data-rigs"></a>
## Rigs: the drop card and workshop

`data/rigs.json`

| Entry | Field | Text |
| --- | --- | --- |
| prospector | name | Prospector |
| prospector | strength | One drill, one hauler, standard gun |
| prospector | weakness | No tricks |
| mole | name | Mole |
| mole | strength | Two drills dig at once |
| mole | weakness | Weak hull; tremor builds faster |
| bastion | name | Bastion |
| bastion | strength | Strong hull and gun, 7 power |
| bastion | weakness | Slow, heavy drill: 20% more tremor a tile |
| ghost | name | Ghost |
| ghost | strength | 40% less tremor per tile |
| ghost | weakness | No rig gun; a light hull |

<a id="data-devices"></a>
## Devices: the tray and workshop

`data/devices.json`

| Entry | Field | Text |
| --- | --- | --- |
| sentry | name | Sentry turret |
| sentry | hint | Fires down straight tunnels |
| coil | name | Arc coil |
| coil | hint | Zaps everything within 2 tiles |
| door | name | Blast door |
| door | hint | Blocks a tile until chewed through |
| foam | name | Foam emitter |
| foam | hint | Halves speed within 3 tiles |
| charge | name | Seismic charge |
| charge | hint | Collapses 3 tiles. Burns its power for good |
| flame | name | Flame vent |
| flame | hint | Burns everything in a 4-tile line |
| decoy | name | Decoy beacon |
| decoy | hint | Draws sleepers within 8 tiles for 10 s, then burns out |
| repair | name | Repair station |
| repair | hint | Mends devices and the drill within 4 tiles |

<a id="data-enemies"></a>
## Sleepers and bosses

`data/enemies.json`

| Entry | Field | Text |
| --- | --- | --- |
| crawler | name | Crawler |
| sprinter | name | Sprinter |
| swarmling | name | Swarmling |
| gnawer | name | Gnawer |
| shellback | name | Shellback |
| spitter | name | Spitter |
| rustmite | name | Rustmite |
| stalker | name | Stalker |
| carrier | name | Carrier |
| screecher | name | Screecher |
| borer | name | Borer |
| brood_guard | name | Brood guard |
| bore_worm | name | Bore worm |
| matriarch | name | Matriarch |
| rime_queen | name | Rime queen |
| cinder_mother | name | Cinder mother |
| undertow | name | Undertow |

<a id="data-upgrades"></a>
## Upgrades and relics: the pick card

`data/upgrades.json`

| Entry | Field | Text |
| --- | --- | --- |
| tempered_bit | name | Tempered bit |
| tempered_bit | text | Dig speed up 25% |
| hard_rock_bit | name | Hard-rock bit |
| hard_rock_bit | text | Hard rock digs in 1.0 s |
| quiet_bit | name | Quiet bit |
| quiet_bit | text | 25% less tremor per tile |
| armored_drill | name | Armored drill |
| armored_drill | text | Drill health doubled |
| spare_bot | name | Spare bot |
| spare_bot | text | Drill returns in 3 seconds |
| deep_scan | name | Deep scan |
| deep_scan | text | Scan radius up 50% |
| fast_scan | name | Fast scan |
| fast_scan | text | Scan recharges twice as fast |
| second_hauler | name | Second hauler |
| second_hauler | text | Adds a hauler |
| third_hauler | name | Third hauler |
| third_hauler | text | Adds another hauler |
| big_hoppers | name | Big hoppers |
| big_hoppers | text | Hauler capacity doubled |
| fast_treads | name | Fast treads |
| fast_treads | text | Hauler speed up 30% |
| armored_haulers | name | Armored haulers |
| armored_haulers | text | Hauler health doubled |
| assay | name | Assay |
| assay | text | Cobalt and lumen worth 25% more |
| overcharge | name | Overcharge |
| overcharge | text | Device damage up 25% |
| long_barrels | name | Long barrels |
| long_barrels | text | Sentry range up 4 tiles |
| capacitors | name | Capacitors |
| capacitors | text | 2 more power |
| reinforced_doors | name | Reinforced doors |
| reinforced_doors | text | Door health doubled |
| wide_arc | name | Wide arc |
| wide_arc | text | Coil radius up 1 tile |
| sticky_foam | name | Sticky foam |
| sticky_foam | text | Foam slows by 70% |
| quick_build | name | Quick build |
| quick_build | text | Devices build instantly |
| plating | name | Plating |
| plating | text | Hull up 30% |
| twin_gun | name | Twin gun |
| twin_gun | text | Rig gun fires twice as fast |
| field_repairs | name | Field repairs |
| field_repairs | text | Hull regains 10% after each wave |
| hot_start | name | Hot start |
| hot_start | text | Lift-off takes 8 seconds |
| bigger_hold | name | Bigger hold |
| bigger_hold | text | Ejecting keeps 50% of the hold |
| extended_window | name | Extended window |
| extended_window | text | 90 more seconds |
| amber_press | name | Amber press |
| amber_press | text | Nests yield 50% more amber |
| wide_bore | name | Wide bore |
| wide_bore | text | Each tile dug opens the one beside it too, with its ore and its tremor |
| backfill | name | Backfill |
| backfill | text | Long-press a tunnel and the drill fills it with rubble |
| ore_magnet | name | Ore magnet |
| ore_magnet | text | Haulers collect from adjacent tiles |
| conveyor | name | Conveyor |
| conveyor | text | Ore within 6 tiles of the rig moves itself |
| priority_haul | name | Priority haul |
| priority_haul | text | Haulers fetch the most valuable ore first |
| charge_crate | name | Charge crate |
| charge_crate | text | Two free seismic charges after each wave |
| auto_repair | name | Auto-repair |
| auto_repair | text | Devices heal slowly between waves |
| seismograph | name | Seismograph |
| seismograph | text | Marks the nest the next tremor mark wakes |
| shockwave | name | Shockwave |
| shockwave | text | Once per wave, the rig stuns everything within 6 tiles |
| live_cargo | name | Live cargo |
| live_cargo | text | A loaded hauler shocks sleepers it passes |
| echo_chamber | name | Echo chamber |
| echo_chamber | text | A cleared nest chamber zaps like a free arc coil |
| fault_line | name | Fault line |
| fault_line | text | Seismic charges crush sleepers caught in the collapse |
| lullaby | name | Lullaby |
| lullaby | text | The next tremor mark wakes nothing |

<a id="data-hazards"></a>
## Hazard levels and modifiers: the drop card

`data/hazards.json`

| Entry | Field | Text |
| --- | --- | --- |
| levels | text | Baseline |
| levels | text | Waves +40% · deeper first nest · ore +10% |
| levels | text | Waves +50% · 1 modifier · 9 min · ore +20% |
| levels | text | Waves +60% · 2 modifiers · 9 min · ore +30% |
| levels | text | Last nest wakes with the core · waves +25% · boss +50% · eject keeps 10% · ore +40% |
| dense | name | Dense |
| dense | text | 50% more hard rock and 30% more ore |
| gassy | name | Gassy |
| gassy | text | Three times the gas pockets |
| rich | name | Rich veins |
| rich | text | Ore worth 50% more; tremor builds 25% faster |
| light | name | Light sleepers |
| light | text | Tremor thresholds 25% lower |
| short | name | Short window |
| short | text | 7 minutes instead of 10; ore worth 40% more |
| dark | name | Dark |
| dark | text | Scan radius halved |
| twin | name | Twin nests |
| twin | text | Nests wake in pairs |
| brittle | name | Brittle |
| brittle | text | Seismic charges collapse twice the area; borers dig twice as fast |

<a id="data-contracts"></a>
## Contracts: the contract card and results

`data/contracts.json`

| Entry | Field | Text |
| --- | --- | --- |
| tiers | name | Easy |
| tiers | name | Medium |
| tiers | name | Hard |
| iron_bank | goal | Lift off with {n} iron |
| iron_bank | short | iron |
| big_dig | goal | Dig {n} tiles |
| big_dig | short | tiles |
| haulers_home | goal | Clear {n} nests and lift off without losing a hauler |
| haulers_home | short | haulers safe |
| hull_proud | goal | Clear {m} nests and lift off with {n}% hull |
| hull_proud | short | {n}% hull |
| core_job | goal | Clear the core nest |
| core_job | short | core |
| shell_samples | goal | Kill {n} shellbacks |
| shell_samples | short | shellbacks |
| spit_glands | goal | Kill {n} spitters |
| spit_glands | short | spitters |
| swarm_count | goal | Kill {n} swarmlings |
| swarm_count | short | swarmlings |
| stalker_study | goal | Kill {n} stalkers |
| stalker_study | short | stalkers |
| field_notes | goal | Kill {n} sleepers |
| field_notes | short | sleepers |
| open_nest | goal | Dig into a sleeping nest and lift off |
| open_nest | short | open nest |
| core_ice | goal | Dig through {n} frozen tiles |
| core_ice | short | frozen tiles |
| no_write_offs | goal | Clear {n} nests without losing a device |
| no_write_offs | short | devices safe |
| drill_home | goal | Clear {n} nests and lift off without losing the drill |
| drill_home | short | drill safe |
| light_touch | goal | Lift off with {m} ore having dug no more than {n} tiles |
| light_touch | short | ≤{n} tiles |
| use_charges | goal | Set off {n} seismic charges and lift off |
| use_charges | short | charges |
| cobalt_run | goal | Lift off with {n} cobalt |
| cobalt_run | short | cobalt |
| lumen_run | goal | Lift off with {n} lumen |
| lumen_run | short | lumen |
| amber_tithe | goal | Gather {n} amber |
| amber_tithe | short | amber |
| full_hold | goal | Bank {n} ore |
| full_hold | short | ore |
| no_doors | goal | Clear {n} nests without placing a blast door |
| no_doors | short | no doors |
| no_sentries | goal | Clear {n} nests without placing a sentry |
| no_sentries | short | no sentries |
| few_devices | goal | Clear {n} nests with never more than 3 devices |
| few_devices | short | ≤{m} devices |
| dig_blind | goal | Lift off with {m} ore without scanning |
| dig_blind | short | no scan |
| early_out | goal | Lift off with {m} ore and {n} seconds to spare |
| early_out | short | early |
| last_minute | goal | Lift off with under {n} seconds left |
| last_minute | short | last {n} s |
| three_nests | goal | Clear {n} nests |
| three_nests | short | nests |
| big_bank | goal | Bank {n} ore |
| big_bank | short | ore |

<a id="data-center"></a>
## Game Center achievements, as entered in App Store Connect

`data/center.json`

| Entry | Field | Text |
| --- | --- | --- |
| com.helix.drillbot.first_liftoff | name | Off the Rock |
| com.helix.drillbot.first_liftoff | before | Lift off with your hold. |
| com.helix.drillbot.first_liftoff | after | You lifted off with your hold. |
| com.helix.drillbot.first_core | name | Cored |
| com.helix.drillbot.first_core | before | Clear a rock's core nest. |
| com.helix.drillbot.first_core | after | You cleared a core nest. |
| com.helix.drillbot.matriarch | name | Family Trouble |
| com.helix.drillbot.matriarch | before | Beat the matriarch in an Iron or Hive core. |
| com.helix.drillbot.matriarch | after | You beat the matriarch. |
| com.helix.drillbot.rime_queen | name | The Big Thaw |
| com.helix.drillbot.rime_queen | before | Beat the rime queen in an Ice core. |
| com.helix.drillbot.rime_queen | after | You beat the rime queen. |
| com.helix.drillbot.bore_worm | name | Bored Stiff |
| com.helix.drillbot.bore_worm | before | Beat the bore worm in a Hollow core. |
| com.helix.drillbot.bore_worm | after | You beat the bore worm. |
| com.helix.drillbot.cinder_mother | name | Fire Drill |
| com.helix.drillbot.cinder_mother | before | Beat the cinder mother in a Lava core. |
| com.helix.drillbot.cinder_mother | after | You beat the cinder mother. |
| com.helix.drillbot.undertow | name | Turning the Tide |
| com.helix.drillbot.undertow | before | Beat the undertow in a Tide core. |
| com.helix.drillbot.undertow | after | You beat the undertow. |
| com.helix.drillbot.hazard_five | name | Hazard Pay |
| com.helix.drillbot.hazard_five | before | Lift off at hazard 5. |
| com.helix.drillbot.hazard_five | after | You lifted off at hazard 5. |
| com.helix.drillbot.big_haul | name | Heavy Lifting |
| com.helix.drillbot.big_haul | before | Bank 250 ore in one drop. |
| com.helix.drillbot.big_haul | after | You banked 250 ore in one drop. |
| com.helix.drillbot.daily_week | name | Seven Straight |
| com.helix.drillbot.daily_week | before | Fly the daily rock seven days in a row. |
| com.helix.drillbot.daily_week | after | You flew the daily rock seven days in a row. |

<a id="data-unlocks"></a>
## Workshop items and rig feats

`data/unlocks.json`

| Entry | Field | Text |
| --- | --- | --- |
| rigs.mole.feat | text | Dig 250 tiles in one run, then lift off |
| rigs.bastion.feat | text | Clear 3 nests in one run, then lift off |
| rigs.ghost.feat | text | Lift off with 80 ore having woken 2 nests or fewer |
| hull | name | Hull plating |
| hull | text | Hull +7% |
| hull | text | Hull +14% |
| hull | text | Hull +20% |
| power | name | Spare cell |
| power | text | 1 more power |
| amber | name | Amber stash |
| amber | text | Start with 1 amber |
| amber | text | Start with 2 amber |
| amber | text | Start with 3 amber |

<a id="code-game-game"></a>
## Every screen and card: home, settings, help, drop, workshop, results, toasts

`game/game.gd`

### `ROCK_TAGS` — A few words for each rock on the drop card.

| Line | Text |
| --- | --- |
| 330 (`iron`) | Balanced. Learn here. |
| 331 (`ice`) | Fast digging. Idle tunnels refreeze. |
| 332 (`hollow`) | Caverns link every nest. |
| 333 (`hive`) | One giant nest, five stages. |
| 334 (`lava`) | Pockets flood the tunnels below. |
| 335 (`tide`) | Water rises. Mine deep first. |

### `_show_drop` — The drop: pick a hazard level, a rig and one of the open rocks. A player's very first drop skips the choice and goes to the guided Iron rock, and so does every one after it until a lift-off opens a second rock.

| Line | Text |
| --- | --- |
| 371 | Pick a rock |
| 375 | Hazard |
| 378 | Full game |
| 399 | . %s to open hazard %d. |
| 403 | Picking a rock gives up the run you left. |
| 408 | Rig |
| 438 | More rocks in the full game |
| 445 | %d more %s in the workshop. |
| 446 | Back |

### `_rock_row` — One rock on the drop card: its outline, name, nests and richness on one line, a few words under it, and any hazard modifiers on a line of their own. Words and modifiers wrap rather than end in an ellipsis; the list scrolls when the rows get too tall for the screen.

| Line | Text |
| --- | --- |
| 532 | Lean |
| 532 | Fair |
| 532 | Rich |

### `_resume_saved` — Resumes the run left on the home screen, once it is ready. Until then it stays saved, so closing the app here loses nothing.

| Line | Text |
| --- | --- |
| 637 | Back to your run… |

### `_finish`

| Line | Text |
| --- | --- |
| 877 | Eject! |
| 877 | Lift off! |
| 877 | Launch! |

### `_update_hud`

| Line | Text |
| --- | --- |
| 944 | Remove %s  + |
| 959 | Scan |
| 960 | Resume |
| 960 | Recall |
| 962 | Resume |
| 962 | Plan |
| 965 | Lift %d |
| 965 | Lift off |

### `_build`

| Line | Text |
| --- | --- |
| 1254 | Pause |
| 1284 | TREMOR |
| 1329 | PLAN PAUSE  ·  draw and build freely |
| 1376 | Remove  + |
| 1390 | Scanner recharging |
| 1399 | Normal speed during a wave |
| 1411 | Hold to lift off |

### `_device_button`

| Line | Text |
| --- | --- |
| 1480 | Seismic  |
| 1480 | Blast  |
| 1480 | Arc  |

### `_pick_device` — Tap a tile then a device, or a device then a tile. Both orders work.

| Line | Text |
| --- | --- |
| 1650 | %s: tap a tunnel tile |

### `_pointer_up`

| Line | Text |
| --- | --- |
| 1735 | Tap a dotted tile to call it off |

### `_start_stroke`

| Line | Text |
| --- | --- |
| 1767 | Start from a tunnel |

### `_tap`

| Line | Text |
| --- | --- |
| 1813 | Hold a device to take it back, power and all |
| 1816 | Needs an open tunnel |
| 1819 | Needs an open tunnel |

### `_hold` — A finger held still. On a device, a ring fills round it and the device comes off once it is full; let go early and nothing happens. Elsewhere, a long press asks the drill to backfill the tunnel.

| Line | Text |
| --- | --- |
| 1869 | Removed. Power refunded |

### `_long_press_fill` — Backfill: a long press on a tunnel has the drill fill it with rubble.

| Line | Text |
| --- | --- |
| 1881 | Needs an open tunnel |
| 1886 | Needs an open tunnel |
| 1890 | The drill will fill it with rubble |

### `_show_home` — The home screen: the picture, the name, and what to do next.

| Line | Text |
| --- | --- |
| 1951 | Settings |
| 1961 | Game Center |
| 1970 | How to play |
| 1976 | DRILLBOT |
| 1997 | Resume run |
| 2003 | New drop |
| 2009 | Start run |
| 2017 | Daily rock |
| 2017 | Daily rock  ·  done |
| 2019 | Daily rock  ·  full game |
| 2028 | Dig for ore. Lift off before the rock wakes up. |
| 2030 | {ore}%d banked over %d %s  ·  best haul {ore}%d |
| 2032 | The save file was changed outside the game, so progress starts again. |
| 2034 | This update changed the rocks, so your unfinished run was called off. Any stakes are back. |

### `_show_settings` — Settings: the switches, purchases, test switches in debug builds, and a fresh start.

| Line | Text |
| --- | --- |
| 2054 | Settings |
| 2058 | What each one does is under ? on the home screen. |
| 2061 | Purchases |
| 2065 | Full game  ·  %s |
| 2072 | Restore purchases |
| 2084 | Testing (not in the App Store build) |
| 2086 | Test: %s |
| 2086 | lock again |
| 2086 | unlock everything |
| 2099 | Test: %s the full game |
| 2112 | Progress |
| 2113 | Reset progress |
| 2122 | Back |

### `_confirm_reset`

| Line | Text |
| --- | --- |
| 2160 | Start over? |
| 2162 | This erases your banked ore, everything bought in the workshop, unlocked rocks and hazard levels, contracts and any run in progress. Settings and the full game stay. It cannot be undone. |
| 2164 | Erase all progress |
| 2171 | Keep my progress |

### `_show_help` — How to play, in short sections. Long enough to scroll on a phone.

| Line | Text |
| --- | --- |
| 2195 | How to play |
| 2205 | The job |
| 2206 | Dig ore out of the asteroid and [color=#ffd23f]lift off[/color] with it before the window closes. Ore counts once a hauler carries it into the rig's hold. |
| 2208 | The daily rock |
| 2209 | Each day brings one rock, rig and twist, the same for everyone, flown with every device and no workshop parts. You get one try; the ore banks as usual. Fly it on days in a row to build a streak. A new rock arrives at midnight UTC, the same moment everywhere. |
| 2210 | Signed in to Game Center, your haul goes on that day's leaderboard. The trophy on the home screen opens it. |
| 2212 | Digging |
| 2213 | [color=#ffd23f]Drag[/color] from the shaft or any tunnel to plan a tunnel. The drill digs it, and the hauler fetches the ore behind it. |
| 2214 | Drag back along a plan to erase it. Hard rock is slow. [color=#ffd23f]Scan[/color] shows the ore, gas and nests around your tunnels. |
| 2216 | Tremor and nests |
| 2217 | Every tile dug shakes the rock. At each mark on the [color=#5ff0c0]tremor[/color] meter the nest nearest your drill wakes, and its brood climbs your tunnels to the rig. |
| 2218 | Sleepers walk only where you dug, so your tunnels are their roads. Make the roads long, and make them pass your devices. |
| 2219 | Sleepers run 50% faster down long straight tunnels. A bend in the road slows them again. |
| 2220 | Borers dig their own way in. A brood guard stays in its nest unless you go near it. |
| 2221 | The broken ring marks the core, which holds the boss. It wakes last, or when you dig into it. On a Hollow rock it is a [color=#ff8cc6]bore worm[/color]: it digs wide loops before it comes up, and a pink line shows its way. Put devices on that line. |
| 2222 | On an [color=#cfe4ff]Ice[/color] rock it is the [color=#8af7ea]rime queen[/color]: every tunnel she walks freezes shut behind her. Bots cut off from the rig are lost, so give your far tunnels a second way back. |
| 2223 | On a [color=#ff8a4a]Lava[/color] rock it is the [color=#ff7a3a]cinder mother[/color]: every few seconds she bursts a lava pocket beside a tunnel near her, and the tunnels below it flood. Lava does not burn her. Scan, keep bots and devices out from under pockets on her way, or open those pockets yourself before she comes. |
| 2224 | On a [color=#ff8a4a]Lava[/color] rock, scan before you dig. Opening a lava pocket floods a few tiles of tunnel below it: loose ore there is lost, a bot there is lost, sleepers there burn. The lava cools after 12 seconds. |
| 2225 | On a [color=#a9d4ff]Tide[/color] rock, water rises from the bottom a row at a time and surges at every tremor mark. Bots and devices it reaches are lost, and rock under it cannot be dug, so mine deep first and climb. Sleepers wade through it at half speed. |
| 2226 | Its core holds the [color=#4fc8ff]undertow[/color]: slow on rock, fast in water, and the water heals it. Meet it high, on dry rock. |
| 2227 | A [color=#ffd27a]Hive[/color] rock has one giant nest. It wakes a stage at every tremor mark and goes back to sleep when that brood is dead; its boss comes out in the last stage. |
| 2229 | Devices |
| 2230 | [color=#ffd23f]Tap a tunnel tile, then a device.[/color] Each device costs power. Tap a placed device to remove it and get its power back. |
| 2231 | Your own bots pass through a [color=#ffd23f]blast door[/color]; most sleepers have to chew through it. |
| 2233 | Waves and upgrades |
| 2234 | Clear a nest's wave to pick an upgrade. Amber from cleared nests rerolls the offer or takes two. |
| 2235 | [color=#d59cff]Relics[/color] are rare and change a rule; at most one turns up in a hand. With [color=#ffd23f]Backfill[/color], long-press a tunnel and the drill fills it with rubble; tap the mark to call it off. |
| 2237 | Leaving |
| 2238 | [color=#ffd23f]Hold Lift off[/color]. The rig needs %d seconds to launch and must survive them. |
| 2239 | If the hull breaks, the escape pod keeps a quarter of the hold. If the window closes, an emergency launch keeps the same. |
| 2241 | Buttons |
| 2242 | [color=#ffd23f]Recall[/color] calls the bots home. [color=#ffd23f]2×[/color] speeds up quiet stretches. [color=#ffd23f]Plan[/color] stops time so you can draw and build. |
| 2244 | Between drops |
| 2245 | Spend banked ore in the [color=#ffd23f]workshop[/color]. Take a [color=#ffd23f]contract[/color] by staking ore or amber; meet it and win back more. Clear a core nest to open the next hazard level; hazard 2 also opens if you clear 3 nests and lift off. |
| 2247 | Rigs |
| 2248 | Settings |
| 2249 | [color=#ffd23f]Magnifier[/color] shows the tiles under your finger while you draw. [color=#ffd23f]Slower game[/color] runs the rock at three quarters of its speed, so the window lasts longer in real time; double speed then runs at one and a half. [color=#ffd23f]Left-handed[/color] puts Lift off and the pause button on the left. |
| 2250 | [color=#ffd23f]Steady routes[/color] keeps a waking nest's road on screen instead of flashing it. [color=#ffd23f]Less motion[/color] stops the shaking and skips the flight off the rock. [color=#ffd23f]High contrast[/color] draws plain dark rock, hatched hard rock, brighter tunnels, ringed ore and a pale halo under every sleeper. [color=#ffd23f]Larger text[/color] makes the cards' small text bigger. |
| 2257 | The devices |
| 2264 |  [color=#a79fc9](in the workshop)[/color] |
| 2268 | Play the guided drop |
| 2274 | Back |

### `_rig_help` — One help line per rig, from the data, and how the others open.

| Line | Text |
| --- | --- |
| 2339 | Every rig after the Prospector opens in the workshop once you have done its feat, then costs ore. Once you own two, pick one on the drop card. |

### `SETTING_NAMES` — Switches for the player's settings, two to a row, each a whole button with its name on the left and a switch on the right. `redraw` rebuilds the card they sit on.

| Line | Text |
| --- | --- |
| 2434 (`sound`) | Sound |
| 2434 (`sound`) | Haptics |
| 2434 (`sound`) | Magnifier |
| 2434 (`sound`) | Slower game |
| 2434 (`sound`) | Left-handed |
| 2435 (`sticky`) | Steady routes |
| 2435 (`sticky`) | Less motion |
| 2435 (`sticky`) | High contrast |
| 2435 (`sticky`) | Larger text |

### `SETTING_GROUPS` — How the settings card groups them.

| Line | Text |
| --- | --- |
| 2439 | Play |
| 2440 | Seeing |

### `_show_menu` — Stops everything until the player resumes. Unlike plan pause, nothing can be drawn or placed.

| Line | Text |
| --- | --- |
| 2542 | Paused |
| 2544 | %d:%02d left in the window  ·  {ore}%d in the hold |
| 2547 | Resume |
| 2553 | Quit to home |
| 2556 | The run is saved. Resume it from the home screen. |

### `_show_pick`

| Line | Text |
| --- | --- |
| 2582 | Wave cleared |
| 2583 | Pick one upgrade%s  ·  {amber}%d |
| 2583 | , then a second |
| 2636 | Reroll   |
| 2642 | Take two   |
| 2652 | Skip, take nothing |

### `_show_results`

| Line | Text |
| --- | --- |
| 2715 | Window closed |
| 2716 | The rock drifted out of range. Emergency launch kept %d%%. |
| 2718 | Lifted off |
| 2719 | The whole hold made it out. |
| 2721 | Rig ejected |
| 2722 | Hull gone. The escape pod kept %d%% of the hold. |
| 2734 | Next: %s, {ore}%d more |
| 2739 | Daily rock done  ·  %d-day streak |
| 2739 | Daily rock done |
| 2742 | Contracts |
| 2750 | %s Hazard %d is open: %s. |
| 2750 | Core cleared. |
| 2750 | %d nests cleared. |
| 2752 | New in range: Ice asteroids. Fast to dig, and quiet tunnels freeze shut. |
| 2756 | Feat done: %s. The %s is in the workshop. |
| 2767 | nests cleared |
| 2767 | tiles dug |
| 2785 | Drop again |
| 2794 | Other rocks |
| 2805 | Home |

### `_show_unlock`

| Line | Text |
| --- | --- |
| 2831 | Full game |
| 2833 | You own the full game. Thank you! |
| 2835 | One purchase. No ads, no timers, nothing else to buy. |
| 2847 | The %s rock, ready to fly |
| 2848 | The daily rock, with a streak |
| 2849 | Hazards 3 to 5 and rock modifiers, as you clear cores |
| 2853 | Mole, Bastion and Ghost rigs, each after its feat |
| 2855 | Yours |
| 2855 | Yours at once |
| 2855 | In the workshop, for ore |
| 2855 | Then bought with ore you dig |
| 2884 | Waiting for the App Store… |
| 2884 | Unlock for %s |
| 2898 | Restore purchases |
| 2911 | The App Store is not available on this device. |
| 2912 | Back |

### `_show_daily` — Today's daily rock: the same rock, rig and twist for everyone, one try, and a streak for days in a row.

| Line | Text |
| --- | --- |
| 2968 | Daily rock |
| 2969 | The same for everyone today. One try. |
| 2979 | Hazard %d. Every device, no workshop parts. %s. |
| 2983 | Streak: %d %s  ·  best %d |
| 2985 | Unlock the full game |
| 2991 | Drop on it |
| 2997 | Dropping gives up the run you left. |
| 2999 | Lifted off with |
| 2999 | Ejected with |
| 2999 | Window closed with |
| 3000 (`abandoned`) | Given up with |
| 3000 (`abandoned`) | Still on the rock with |
| 3001 | Done with |
| 3005 | A new rock in %d h %02d min. |
| 3006 | Back |

### `_show_center` — What Game Center adds, and a way in. Signed in, the button on the home screen goes straight to Apple's own screen instead.

| Line | Text |
| --- | --- |
| 3054 | Game Center |
| 3056 | Signed in |
| 3058 | Optional. The game plays the same without it. |
| 3062 | A new daily rock leaderboard every day. |
| 3063 | A leaderboard for the best haul from a single drop. |
| 3065 | Drops you fly offline or signed out count when you sign in. A daily rock counts only on its own day. |
| 3072 | Open Game Center |
| 3072 | Signing in… |
| 3072 | Sign in |
| 3082 | Back |

### `_workshop_button`

| Line | Text |
| --- | --- |
| 3098 | Workshop  ·   |

### `_show_workshop` — Spend banked ore: new devices, and small rig bonuses. `back` redraws the card the player came from.

| Line | Text |
| --- | --- |
| 3110 | Workshop |
| 3114 | %d to spend |
| 3126 | Devices |
| 3132 | Rocks |
| 3138 | Rigs |
| 3145 | Feat: %s. |
| 3148 | Fittings |
| 3157 | %s. Fully fitted |
| 3159 | %s now. Next: %s |
| 3163 | Upgrade pool: %d of %d. Contracts add the rest. |
| 3174 | Back |

### `_shop_row`

| Line | Text |
| --- | --- |
| 3204 | Full game |
| 3209 | Full game |
| 3222 | Owned |

### `_check_contracts` — Latches newly met contracts; with `say`, tells the player.

| Line | Text |
| --- | --- |
| 3271 | Contract done: %s |

### `_show_jobs` — Shows the run's contracts in the status strip, or hides the line when there are none. The line is there for the whole run, so the board keeps its size.

| Line | Text |
| --- | --- |
| 3293 | Done: %s |
| 3293 | Lost: %s |
| 3293 | Ready: %s |

### `_show_contracts` — The card at the start of a run: contracts to take or leave. A tap ticks one; Start digging stakes the ticked ones.

| Line | Text |
| --- | --- |
| 3314 | Contracts |
| 3318 | Tap to take one. Left to stake:   |
| 3323 | {amber}%d won last drop is in the hold |
| 3324 | Start digging |

### `_contract_row` — One contract. On the offer card (`ticked` given) it is a button with a tick box, dimmed when its stake cannot be covered; with a status it shows progress; with a payout, what it paid.

| Line | Text |
| --- | --- |
| 3417 | Done |
| 3417 | Missed |
| 3417 | On lift-off |
| 3427 | Won %s%d |
| 3432 | Lost the stake: %s%d |
| 3435 | Stake %s%d  ·  wins %s%d |
| 3437 |  and an upgrade |

<a id="code-game-voice"></a>
## The rig's spoken lines and the guided first drop

`game/voice.gd`

### `LINES`

| Line | Text |
| --- | --- |
| 10 (`start`) | DrillBot down. The rock is yours for ten minutes. Try not to wake it. |
| 11 (`first_ore`) | Deposit received. |
| 12 (`wake`) | Something is stirring. |
| 13 (`breached`) | You dug into a nest. Bold move. |
| 14 (`core`) | The core is awake. |
| 15 (`connect`) | They’re in your tunnels now. |
| 16 (`cleared`) | Nest is quiet. Amber in the chamber, if you want it. |
| 17 (`hull_half`) | Hull at half strength. |
| 18 (`hull_low`) | Hull critical. Lift off now!! |
| 19 (`late`) | Sixty seconds left. The rock will be gone soon. |
| 20 (`gas`) | That was a gas pocket. Scans are free, you know. |
| 21 (`lava`) | Lava scorches everything it touches. |
| 22 (`rig_mole`) | Mole rig. Two drills, one thin hull. Every tile still shakes the rock, and now twice as often. |
| 23 (`rig_bastion`) | Bastion rig. Thick hull, big gun, and a slow drill that shakes the rock like a dropped toolbox. |
| 24 (`rig_ghost`) | Ghost rig. Quiet digging, a thin skin, and no gun. If anything reaches us, it is just us and our feelings. |
| 25 (`start_tide`) | Tide rock. Water comes up from below, a row at a time, and jumps at every mark. Dig the deep ore first, then climb. |
| 26 (`surge`) | The tide jumped. Anything we left down there is drowning. |
| 27 (`drown`) | The water took one of ours. Keep everything above the line. |
| 28 (`undertow`) | Undertow. Slow on rock, fast in water, and the water heals it. |
| 29 (`start_lava`) | Lava rock. Scan before you dig. The orange seams are lava, and lava does not care whose tunnel it is. |
| 30 (`drill`) | Drill destroyed. Revives in ten seconds. |
| 31 (`hauler`) | Hauler down! |
| 32 (`tremor`) | Tremor is climbing. Be prepared! |
| 33 (`liftoff`) | Liftoff sequence initiated. |
| 34 (`collapse`) | Tunnel collapsed. On purpose, I assume. |
| 35 (`shock`) | Shockwave. Everything near the rig is seeing stars. Use the next three seconds well. |
| 36 (`lull`) | That mark passed and nothing woke. The lullaby worked. |
| 37 (`fill`) | Tunnel filled. Rubble is a door that nobody can open, including us. |
| 38 (`devlost`) | Defender down! |
| 39 (`start_ice`) | Ice rock. Digs like butter. Unused tunnels freeze over. |
| 40 (`freeze`) | A tunnel froze shut. |
| 41 (`borer`) | That one is digging its own way in. |
| 42 (`guard`) | Something big is sleeping in that nest. |
| 43 (`roused`) | The brood guard is up. You went near its nest. |
| 44 (`start_hive`) | Hive rock. One nest, the size of a house. It wakes a bit more at every mark. |
| 45 (`hive_first`) | The hive’s awake. That was the first stage. There are four more. |
| 46 (`hive_stage`) | The hive’s stirring again. Bigger brood this time. |
| 47 (`hive_last`) | Last stage. Whatever runs that hive is coming out. |
| 48 (`hive_rest`) | The hive is settling. For now… |
| 49 (`start_hollow`) | Hollow rock. The caverns already join every nest. Less digging, more company. |
| 50 (`queen`) | Rime queen. Every tunnel she walks freezes shut behind her. |
| 51 (`worm`) | Bore worm. It loops before it comes for us. |
| 52 (`mother`) | Cinder mother. She bursts every lava pocket she walks past. |

### `STEPS` — The prompts of the guided drop, which runs until the first lift-off. The sentry comes before the first tremor mark, and the wake stops time.

| Line | Text |
| --- | --- |
| 58 | Drag from the glowing shaft to draw a tunnel |
| 59 | Dig through ore. The hauler carries it home |
| 60 | Tap a tunnel tile, then tap Sentry to defend |
| 61 | Each mark on the tremor meter wakes a nest |
| 62 | Sleepers coming! Put a sentry on their route |
| 63 | Hold LIFT OFF to leave with your haul |

### `RESUME` — Shown in the wake's pause once the new sentry is down.

| Line | Text |
| --- | --- |
| 66 | Tap Resume to start the clock again |

### `reset`

| Line | Text |
| --- | --- |
| 96 | Hazard %d %s rock%s. %d minutes on the clock. |

<a id="code-game-board"></a>
## Words drawn on the board during play

`game/board.gd`

### `handle`

| Line | Text |
| --- | --- |
| 604 | BREACHED! |
| 604 | AWAKE! |
| 606 | STAGE %d OF %d |
| 615 | Nest cleared |
| 621 | Stage %d of %d cleared |
| 648 | Lit! |
| 678 | GAS! |
| 685 | SURGE! |
| 693 | LOST |
| 698 | LAVA! |
| 725 | SHOCKWAVE |
| 732 | Lullaby: the rock sleeps on |

<a id="code-game-progress"></a>
## Lock reasons on the drop card and workshop

`game/progress.gd`

### `rig_lock` — Why a rig cannot be bought yet, or "" if it can (or is owned): the full game, then its feat.

| Line | Text |
| --- | --- |
| 396 | Full game |
| 398 | Feat first |

### `level_lock` — Why a hazard level cannot be picked, or "" if it can.

| Line | Text |
| --- | --- |
| 552 | Clear a core, or %d nests and lift off, at hazard %d |
| 553 | Clear a core at hazard %d |
| 555 | Full game |

<a id="code-game-store"></a>
## Purchase and restore messages

`game/store.gd`

### `buy`

| Line | Text |
| --- | --- |
| 99 | Full game unlocked (simulated store). |

### `restore`

| Line | Text |
| --- | --- |
| 110 | Nothing to restore (simulated store). |
| 113 | Purchases cannot be restored on this device. |

### `_why_not_for_sale`

| Line | Text |
| --- | --- |
| 125 | The App Store does not offer the full game yet. Try again later. |
| 127 |  (No product %s for this app's bundle ID.) |
| 130 | Could not reach the App Store. Check the connection and try again. |
| 131 | Still asking the App Store. Try again in a moment. |

### `_on_purchase`

| Line | Text |
| --- | --- |
| 179 | Full game unlocked. Thank you! |
| 185 | Waiting for approval. The game unlocks when it comes through. |
| 187 | The purchase did not go through. |

### `_on_entitlements`

| Line | Text |
| --- | --- |
| 210 | Full game restored. |
| 212 | No full-game purchase on this Apple Account. |

### `_on_restore`

| Line | Text |
| --- | --- |
| 220 | Restore did not finish. |

<a id="code-game-center"></a>
## How a daily score stands on its leaderboard, and sign-in trouble

`game/center.gd`

### `_on_signed`

| Line | Text |
| --- | --- |
| 138 | Not signed in. Game Center can be turned on in the Settings app. |

### `daily_line` — One line about today's daily score, or "" when there is nothing to say.

| Line | Text |
| --- | --- |
| 409 | Rank %d of %d today |
| 412 | Sending to today's leaderboard… |
| 414 | Sent. Your rank shows once Game Center has it. |
| 416 | Not sent yet. It goes when Game Center answers. |
| 418 | Finished after midnight UTC, so it is not ranked. |

<a id="code-sim-world"></a>
## Why a tap was refused, shown as a toast

`sim/world.gd`

### `place_error` — Why a device cannot be placed on a tile, or "" if it can.

| Line | Text |
| --- | --- |
| 687 | Not now |
| 689 | Not unlocked |
| 691 | Needs an open tunnel |
| 693 | Not connected to the rig |
| 695 | Under water |
| 697 | Tile already has a device |
| 699 | Not inside a nest |
| 702 | Too close to the rig |
| 704 | Not enough power |

### `fill_error` — Why the drill cannot fill a tile with rubble, or "" if it can.

| Line | Text |
| --- | --- |
| 711 | Needs the backfill upgrade |
| 713 | Needs an open tunnel |
| 715 | Not connected to the rig |
| 717 | Too close to the rig |
| 719 | Under water |
| 721 | Not inside a nest |
| 723 | Tile has a device |
| 725 | Ore on that tile |
