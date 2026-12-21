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
- [Contracts: the contract card and results](#data-contracts) (`data/contracts.json`, 68)
- [Workshop items and rig feats](#data-unlocks) (`data/unlocks.json`, 13)
- [Every screen and card: home, settings, help, drop, workshop, results, toasts](#code-game-game) (`game/game.gd`, 215)
- [The rig's spoken lines and the guided first drop](#code-game-voice) (`game/voice.gd`, 49)
- [Words drawn on the board during play](#code-game-board) (`game/board.gd`, 12)
- [Lock reasons on the drop card and workshop](#code-game-progress) (`game/progress.gd`, 4)
- [Purchase and restore messages](#code-game-store) (`game/store.gd`, 13)
- [Why a tap was refused, shown as a toast](#code-sim-world) (`sim/world.gd`, 17)

<a id="data-asteroids"></a>
## Rocks: the drop card, workshop and help

`data/asteroids.json`

| Entry | Field | Text |
| --- | --- | --- |
| iron | name | Iron |
| iron | twist | Balanced rock. The one to learn on. |
| ice | name | Ice |
| ice | twist | Fast to dig. A tunnel nobody uses for 90 seconds freezes shut, for both sides. |
| hollow | name | Hollow |
| hollow | twist | Caverns link every nest. Little digging, many routes, early trouble. |
| hive | name | Hive |
| hive | twist | One giant nest that wakes a stage at every mark. Hard rock, the richest ore. |
| lava | name | Lava |
| lava | twist | Scan for lava pockets. Open one and it floods the tunnels below. |
| tide | name | Tide |
| tide | twist | Water rises from below and surges at every mark. What it covers is lost. |

<a id="data-rigs"></a>
## Rigs: the drop card and workshop

`data/rigs.json`

| Entry | Field | Text |
| --- | --- | --- |
| prospector | name | Prospector |
| prospector | strength | Balanced: one drill bot, one hauler, a standard gun |
| prospector | weakness | No tricks |
| mole | name | Mole |
| mole | strength | Two drill bots dig two plans at once |
| mole | weakness | Weak hull; tremor builds twice as fast |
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
| armored_drill | text | Drill bot health doubled |
| spare_bot | name | Spare bot |
| spare_bot | text | Drill bot returns in 3 seconds |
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
| clients.halvorsen | name | Ida Halvorsen |
| clients.halvorsen | firm | Halvorsen Smelting |
| clients.okafor | name | Dr. Ama Okafor |
| clients.okafor | firm | Okafor Survey |
| clients.pell | name | Bram Pell |
| clients.pell | firm | Pell & Daughters Salvage |
| clients.lumen | name | Sela Moreno |
| clients.lumen | firm | Lumen Cooperative |
| clients.quiet | name | Brother Tamsin |
| clients.quiet | firm | The Quiet Order |
| clients.corvane | name | Account 7 |
| clients.corvane | firm | Corvane Holdings |
| iron_bank | line | Furnace eats forty tons a shift. Feed it. |
| iron_bank | goal | Lift off with {n} iron |
| big_dig | line | Rock is rock. Move a lot of it. |
| big_dig | goal | Dig {n} tiles |
| haulers_home | line | Haulers cost money. Bring every one home. |
| haulers_home | goal | Clear {n} nests and lift off without losing a hauler |
| hull_proud | line | I lease that rig. Return it the way you found it. |
| hull_proud | goal | Lift off with {n}% hull |
| core_job | line | The good ore sits under the queen. Go and get it. |
| core_job | goal | Clear the core nest |
| shell_samples | line | I need shell samples. Intact would be nice. It won't be. |
| shell_samples | goal | Kill {n} shellbacks |
| spit_glands | line | Spitter glands, please. Gloves recommended. |
| spit_glands | goal | Kill {n} spitters |
| swarm_count | line | A census of the swarm. Count them as they fall. |
| swarm_count | goal | Kill {n} swarmlings |
| stalker_study | line | Stalkers hunt machines. I would like to know why. Bring two. |
| stalker_study | goal | Kill {n} stalkers |
| field_notes | line | Population data. The more the better, unfortunately for them. |
| field_notes | goal | Kill {n} sleepers |
| open_nest | line | I want a nest opened from outside. Then I want you alive to describe it. |
| open_nest | goal | Dig into a sleeping nest and lift off |
| core_ice | line | Refrozen ice keeps a record of who passed. Cut through some. |
| core_ice | goal | Dig through {n} frozen tiles |
| no_write_offs | line | Every bolt you leave behind is a bolt I have to buy. |
| no_write_offs | goal | Clear {n} nests without losing a device |
| drill_home | line | That drill was my father's. Mind it. |
| drill_home | goal | Clear {n} nests and lift off without losing the drill |
| light_touch | line | Small holes, full pockets. That is the whole trade. |
| light_touch | goal | Lift off with {m} ore having dug no more than {n} tiles |
| use_charges | line | I have a crate of old charges. Use them before they use us. |
| use_charges | goal | Set off {n} seismic charges and lift off |
| cobalt_run | line | Cobalt for the co-op batteries. Fair price, honest weight. |
| cobalt_run | goal | Lift off with {n} cobalt |
| lumen_run | line | Lumen lights a whole village. Bring us a little. |
| lumen_run | goal | Lift off with {n} lumen |
| amber_tithe | line | Amber from the old chambers, for the winter fund. |
| amber_tithe | goal | Gather {n} amber |
| full_hold | line | One good haul feeds everyone for a month. |
| full_hold | goal | Bank {n} ore |
| no_doors | line | Doors are a kind of shouting. Do without. |
| no_doors | goal | Clear {n} nests without placing a blast door |
| no_sentries | line | The Order does not care for guns. Find another way. |
| no_sentries | goal | Clear {n} nests without placing a sentry |
| few_devices | line | Possess little. Keep no more than three machines at once. |
| few_devices | goal | Clear {n} nests with never more than 3 devices |
| dig_blind | line | Trust the rock. Do not look into it. |
| dig_blind | goal | Lift off with {m} ore without scanning |
| early_out | line | Time is a cost centre. Leave early, leave full. |
| early_out | goal | Lift off with {m} ore and {n} seconds to spare |
| last_minute | line | Maximize window utilization. Lift in the final 45 seconds. |
| last_minute | goal | Lift off with under {n} seconds left |
| three_nests | line | Clear the asset of liabilities. Three of them. |
| three_nests | goal | Clear {n} nests |
| big_bank | line | Quarterly targets are not suggestions. |
| big_bank | goal | Bank {n} ore |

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
| 266 (`iron`) | Balanced. Learn here. |
| 267 (`ice`) | Fast digging. Idle tunnels refreeze. |
| 268 (`hollow`) | Caverns link every nest. |
| 269 (`hive`) | One giant nest, five stages. |
| 270 (`lava`) | Pockets flood the tunnels below. |
| 271 (`tide`) | Water rises. Mine deep first. |

### `_show_drop` — The drop: pick a hazard level, a rig and one of the open rocks. A player's very first drop skips the choice and goes to the guided Iron rock.

| Line | Text |
| --- | --- |
| 292 | Pick a rock |
| 296 | Hazard |
| 299 | Full game |
| 320 | . %s to open hazard %d. |
| 324 | Picking a rock gives up the run you left. |
| 329 | Rig |
| 359 | More rocks in the full game |
| 366 | %d more %s in the workshop. |
| 367 | Back |

### `_rock_row` — One rock on the drop card: its outline, name, nests and richness on one line, a few words under it, and any hazard modifiers on a line of their own. Words and modifiers wrap rather than end in an ellipsis; the list scrolls when the rows get too tall for the screen.

| Line | Text |
| --- | --- |
| 453 | Lean |
| 453 | Fair |
| 453 | Rich |

### `_finish`

| Line | Text |
| --- | --- |
| 728 | Eject! |
| 728 | Lift off! |
| 728 | Launch! |

### `_update_hud`

| Line | Text |
| --- | --- |
| 780 | Remove %s  + |
| 791 | free ×%d |
| 794 | Scan |
| 795 | Resume |
| 795 | Recall |
| 797 | Resume |
| 797 | Plan |
| 800 | Lift %d |
| 800 | Lift off |

### `_build`

| Line | Text |
| --- | --- |
| 1048 | Pause |
| 1078 | TREMOR |
| 1127 | PLAN PAUSE  ·  draw and build freely |
| 1174 | Remove  + |
| 1188 | Scanner recharging |
| 1197 | Normal speed during a wave |
| 1209 | Hold to lift off |

### `_device_button`

| Line | Text |
| --- | --- |
| 1277 | Seismic  |
| 1277 | Blast  |
| 1277 | Arc  |

### `_pick_device` — Tap a tile then a device, or a device then a tile. Both orders work.

| Line | Text |
| --- | --- |
| 1416 | %s: tap a tunnel tile |

### `_pointer_up`

| Line | Text |
| --- | --- |
| 1501 | Tap a dotted tile to call it off |

### `_start_stroke`

| Line | Text |
| --- | --- |
| 1533 | Start from a tunnel |

### `_tap`

| Line | Text |
| --- | --- |
| 1579 | Hold a device to take it back, power and all |
| 1582 | Needs an open tunnel |
| 1585 | Needs an open tunnel |

### `_hold` — A finger held still. On a device, a ring fills round it and the device comes off once it is full; let go early and nothing happens. Elsewhere, a long press asks the drill to backfill the tunnel.

| Line | Text |
| --- | --- |
| 1635 | Removed. Power refunded |

### `_long_press_fill` — Backfill: a long press on a tunnel has the drill fill it with rubble.

| Line | Text |
| --- | --- |
| 1647 | Needs an open tunnel |
| 1652 | Needs an open tunnel |
| 1656 | The drill will fill it with rubble |

### `_show_home` — The home screen: the picture, the name, and what to do next.

| Line | Text |
| --- | --- |
| 1717 | Settings |
| 1726 | How to play |
| 1732 | DRILLBOT |
| 1753 | Resume run |
| 1761 | New drop |
| 1767 | Start run |
| 1775 | Daily rock |
| 1775 | Daily rock  ·  done |
| 1777 | Daily rock  ·  full game |
| 1786 | Prototype build. %s rig. |
| 1788 | {ore}%d banked over %d %s  ·  best haul {ore}%d |
| 1790 | The save file was changed outside the game, so progress starts again. |

### `_show_settings` — Settings: the switches, purchases, test switches in debug builds, and a fresh start.

| Line | Text |
| --- | --- |
| 1810 | Settings |
| 1814 | What each one does is under ? on the home screen. |
| 1817 | Purchases |
| 1821 | Full game  ·  %s |
| 1828 | Restore purchases |
| 1840 | Testing (not in the App Store build) |
| 1842 | Test: %s |
| 1842 | lock again |
| 1842 | unlock everything |
| 1855 | Test: %s the full game |
| 1868 | Progress |
| 1869 | Reset progress |
| 1878 | Back |

### `_confirm_reset`

| Line | Text |
| --- | --- |
| 1916 | Start over? |
| 1918 | This erases your banked ore, everything bought in the workshop, unlocked rocks and hazard levels, contracts and any run in progress. Settings and the full game stay. It cannot be undone. |
| 1920 | Erase all progress |
| 1927 | Keep my progress |

### `_show_help` — How to play, in short sections. Long enough to scroll on a phone.

| Line | Text |
| --- | --- |
| 1951 | How to play |
| 1961 | The job |
| 1962 | Dig ore out of the asteroid and [color=#ffd23f]lift off[/color] with it before the window closes. Ore counts once a hauler carries it into the rig's hold. |
| 1964 | The daily rock |
| 1965 | Each day brings one rock, rig and twist, the same for everyone, flown with every device and no workshop parts. You get one try; the ore banks as usual. Fly it on days in a row to build a streak. |
| 1967 | Digging |
| 1968 | [color=#ffd23f]Drag[/color] from the shaft or any tunnel to plan a tunnel. The drill bot digs it, and the hauler fetches the ore behind it. |
| 1969 | Drag back along a plan to erase it. Hard rock is slow. [color=#ffd23f]Scan[/color] shows the ore, gas and nests around your tunnels. |
| 1971 | Tremor and nests |
| 1972 | Every tile dug shakes the rock. At each mark on the [color=#5ff0c0]tremor[/color] meter a nest wakes, and its brood climbs your tunnels to the rig. |
| 1973 | Sleepers walk only where you dug, so your tunnels are their roads. Make the roads long, and make them pass your devices. |
| 1974 | Borers dig their own way in. A brood guard stays in its nest unless you go near it. |
| 1975 | The core holds the boss. On a Hollow rock it is a [color=#ff8cc6]bore worm[/color]: it digs wide loops before it comes up, and a pink line shows its way. Put devices on that line. |
| 1976 | On an [color=#cfe4ff]Ice[/color] rock it is the [color=#8af7ea]rime queen[/color]: every tunnel she walks freezes shut behind her. Bots cut off from the rig are lost, so give your far tunnels a second way back. |
| 1977 | On a [color=#ff8a4a]Lava[/color] rock it is the [color=#ff7a3a]cinder mother[/color]: every few seconds she bursts a lava pocket beside a tunnel near her, and the tunnels below it flood. Lava does not burn her. Scan, keep bots and devices out from under pockets on her way, or open those pockets yourself before she comes. |
| 1978 | On a [color=#ff8a4a]Lava[/color] rock, scan before you dig. Opening a lava pocket floods a few tiles of tunnel below it: loose ore there is lost, a bot there is lost, sleepers there burn. The lava cools after 12 seconds. |
| 1979 | On a [color=#a9d4ff]Tide[/color] rock, water rises from the bottom a row at a time and surges at every tremor mark. Bots and devices it reaches are lost, and rock under it cannot be dug, so mine deep first and climb. Sleepers wade through it at half speed. |
| 1980 | Its core holds the [color=#4fc8ff]undertow[/color]: slow on rock, fast in water, and the water heals it. Meet it high, on dry rock. |
| 1981 | A [color=#ffd27a]Hive[/color] rock has one giant nest. It wakes a stage at every tremor mark and goes back to sleep when that brood is dead; its boss comes out in the last stage. |
| 1983 | Devices |
| 1984 | [color=#ffd23f]Tap a tunnel tile, then a device.[/color] Each device costs power. Tap a placed device to remove it and get its power back. |
| 1986 | Waves and upgrades |
| 1987 | Clear a nest's wave to pick an upgrade. Amber from cleared nests rerolls the offer or takes two. |
| 1988 | [color=#d59cff]Relics[/color] are rare and change a rule; at most one turns up in a hand. With [color=#ffd23f]Backfill[/color], long-press a tunnel and the drill fills it with rubble; tap the mark to call it off. |
| 1990 | Leaving |
| 1991 | [color=#ffd23f]Hold Lift off[/color]. The rig needs %d seconds to launch and must survive them. |
| 1992 | If the hull breaks, the escape pod keeps a quarter of the hold. If the window closes, an emergency launch keeps the same. |
| 1994 | Buttons |
| 1995 | [color=#ffd23f]Recall[/color] calls the bots home. [color=#ffd23f]2×[/color] speeds up quiet stretches. [color=#ffd23f]Plan[/color] stops time so you can draw and build. |
| 1997 | Between drops |
| 1998 | Spend banked ore in the [color=#ffd23f]workshop[/color]. Contracts pay upgrades and amber. Clear a core nest to open the next hazard level. |
| 2000 | Rigs |
| 2001 | Settings |
| 2002 | [color=#ffd23f]Magnifier[/color] shows the tiles under your finger while you draw. [color=#ffd23f]Slower game[/color] runs the rock at three quarters of its speed, so the window lasts longer in real time; double speed then runs at one and a half. [color=#ffd23f]Left-handed[/color] puts Lift off and the pause button on the left. |
| 2003 | [color=#ffd23f]Steady routes[/color] keeps a waking nest's road on screen instead of flashing it. [color=#ffd23f]Less motion[/color] stops the shaking and skips the flight off the rock. [color=#ffd23f]High contrast[/color] draws plain dark rock, hatched hard rock, brighter tunnels, ringed ore and a pale halo under every sleeper. [color=#ffd23f]Larger text[/color] makes the cards' small text bigger. |
| 2010 | The devices |
| 2017 |  [color=#a79fc9](in the workshop)[/color] |
| 2021 | Play the guided drop |
| 2027 | Back |

### `_rig_help` — One help line per rig, from the data, and how the others open.

| Line | Text |
| --- | --- |
| 2092 | Every rig after the Prospector opens in the workshop once you have done its feat, then costs ore. Once you own two, pick one on the drop card. |

### `SETTING_NAMES` — Switches for the player's settings, two to a row, each a whole button with its name on the left and a switch on the right. `redraw` rebuilds the card they sit on.

| Line | Text |
| --- | --- |
| 2187 (`sound`) | Sound |
| 2187 (`sound`) | Haptics |
| 2187 (`sound`) | Magnifier |
| 2187 (`sound`) | Slower game |
| 2187 (`sound`) | Left-handed |
| 2188 (`sticky`) | Steady routes |
| 2188 (`sticky`) | Less motion |
| 2188 (`sticky`) | High contrast |
| 2188 (`sticky`) | Larger text |

### `SETTING_GROUPS` — How the settings card groups them.

| Line | Text |
| --- | --- |
| 2192 | Play |
| 2193 | Seeing |

### `_show_menu` — Stops everything until the player resumes. Unlike plan pause, nothing can be drawn or placed.

| Line | Text |
| --- | --- |
| 2294 | Paused |
| 2296 | %d:%02d left in the window  ·  {ore}%d in the hold |
| 2299 | Resume |
| 2305 | Quit to home |
| 2308 | The run is saved. Resume it from the home screen. |

### `_show_pick`

| Line | Text |
| --- | --- |
| 2328 | Wave cleared |
| 2329 | Pick one upgrade%s  ·  {amber}%d |
| 2329 | , then a second |
| 2375 | Reroll   |
| 2381 | Take two   |
| 2391 | Skip, take nothing |

### `_show_results`

| Line | Text |
| --- | --- |
| 2413 | Window closed |
| 2414 | The rock drifted out of range. Emergency launch kept %d%%. |
| 2416 | Lifted off |
| 2417 | The whole hold made it out. |
| 2419 | Rig ejected |
| 2420 | Hull gone. The escape pod kept %d%% of the hold. |
| 2432 | Daily rock done  ·  %d-day streak |
| 2432 | Daily rock done |
| 2434 | Contracts |
| 2442 | Core cleared. Hazard %d is open: %s. |
| 2444 | New in range: Ice asteroids. Fast to dig, and quiet tunnels freeze shut. |
| 2448 | Feat done: %s. The %s is in the workshop. |
| 2459 | nests cleared |
| 2459 | tiles dug |
| 2472 | Drop again |
| 2482 | Home |

### `_show_unlock`

| Line | Text |
| --- | --- |
| 2506 | Full game |
| 2508 | You own the full game. Thank you! |
| 2510 | One purchase. No ads, no timers, nothing else to buy. |
| 2522 | The %s rock, ready to fly |
| 2523 | The daily rock, with a streak |
| 2524 | Hazards 3 to 5 and rock modifiers, as you clear cores |
| 2528 | Mole, Bastion and Ghost rigs, each after its feat |
| 2530 | Yours |
| 2530 | Yours at once |
| 2530 | In the workshop, for ore |
| 2530 | Then bought with ore you dig |
| 2561 | Waiting for the App Store… |
| 2561 | Unlock for %s |
| 2575 | Restore purchases |
| 2588 | The App Store is not available on this device. |
| 2589 | Back |

### `_show_daily` — Today's daily rock: the same rock, rig and twist for everyone, one try, and a streak for days in a row.

| Line | Text |
| --- | --- |
| 2645 | Daily rock |
| 2646 | The same for everyone today. One try. |
| 2656 | Hazard %d. Every device, no workshop parts. %s. |
| 2660 | Streak: %d %s  ·  best %d |
| 2662 | Unlock the full game |
| 2668 | Drop on it |
| 2674 | Dropping gives up the run you left. |
| 2676 | Lifted off with |
| 2676 | Ejected with |
| 2676 | Window closed with |
| 2677 (`abandoned`) | Given up with |
| 2677 (`abandoned`) | Still on the rock with |
| 2678 | Done with |
| 2680 | A new rock in %d h %02d min. |
| 2681 | Back |

### `_workshop_button`

| Line | Text |
| --- | --- |
| 2703 | Workshop  ·   |

### `_show_workshop` — Spend banked ore: new devices, and small rig bonuses. `back` redraws the card the player came from.

| Line | Text |
| --- | --- |
| 2715 | Workshop |
| 2719 | %d to spend |
| 2731 | Devices |
| 2737 | Rocks |
| 2744 | Rigs |
| 2751 | Feat: %s. |
| 2754 | Fittings |
| 2763 | %s. Fully fitted |
| 2765 | %s now. Next: %s |
| 2769 | Upgrade pool: %d of %d. Contracts add the rest. |
| 2780 | Back |

### `_shop_row`

| Line | Text |
| --- | --- |
| 2810 | Full game |
| 2815 | Full game |
| 2828 | Owned |

### `_check_contracts` — Latches newly met contracts; with `say`, tells the player.

| Line | Text |
| --- | --- |
| 2876 | Contract done: %s |

### `_show_contracts` — The card at the start of a run: three optional jobs.

| Line | Text |
| --- | --- |
| 2883 | Contracts |
| 2884 | Optional jobs for this drop. Do any, all or none. |
| 2888 | Last drop's contracts paid {amber}%d. It is in the hold. |
| 2889 | Start digging |

### `_contract_row` — One contract. With a status it shows progress; with a payout, what it paid.

| Line | Text |
| --- | --- |
| 2915 | Done |
| 2915 | Missed |
| 2915 | On lift-off |
| 2928 | Paid: %s joins your upgrades |
| 2930 | Paid: {amber}%d at the start of the next drop |
| 2932 | Pays: a new upgrade for your pool |
| 2934 | Pays: {amber}%d at the start of the next drop |

<a id="code-game-voice"></a>
## The rig's spoken lines and the guided first drop

`game/voice.gd`

### `LINES`

| Line | Text |
| --- | --- |
| 10 (`start`) | Rig down. The rock is yours for ten minutes. Try not to wake it. |
| 11 (`first_ore`) | Ore in the hold. That is the whole job, really. |
| 12 (`wake`) | Something woke up. It heard the drilling. So did I. |
| 13 (`breached`) | You dug into a nest. Bold. Wrong, but bold. |
| 14 (`core`) | The core is awake. That is the big one. |
| 15 (`connect`) | They are in your tunnels now. Technically, you built them a road. |
| 16 (`cleared`) | Nest is quiet. There is amber in the chamber, if you want it. |
| 17 (`hull_half`) | Hull at half. I would like to file a complaint. |
| 18 (`hull_low`) | Hull critical. I am pointing at the lift-off button. |
| 19 (`late`) | Sixty seconds of window left. The rock does not wait. |
| 20 (`gas`) | That was a gas pocket. Scans are free, you know. |
| 21 (`lava`) | Lava. It runs downhill, and so does everything it lands on. |
| 22 (`rig_mole`) | Mole rig. Two drills, one thin hull. Every tile still shakes the rock, and now twice as often. |
| 23 (`rig_bastion`) | Bastion rig. Thick hull, big gun, and a slow drill that shakes the rock like a dropped toolbox. |
| 24 (`rig_ghost`) | Ghost rig. Quiet digging, a thin skin, and no gun. If anything reaches us, it is just us and our feelings. |
| 25 (`start_tide`) | Tide rock. Water comes up from below, a row at a time, and jumps at every mark. Dig the deep ore first, then climb. |
| 26 (`surge`) | The tide jumped. Anything we left down there is swimming now. |
| 27 (`drown`) | The water took one of ours. Keep everything above the line. |
| 28 (`undertow`) | Undertow. Slow on rock, fast in water, and the water heals it. Meet it high, on dry rock. |
| 29 (`start_lava`) | Lava rock. Scan before you dig. The orange seams are lava, and lava does not care whose tunnel it is. |
| 30 (`drill`) | Drill bot is gone. A new one in ten seconds. Be nicer to it. |
| 31 (`hauler`) | We lost a hauler. And whatever it was carrying. |
| 32 (`tremor`) | Tremor is climbing. The next nest is a light sleeper. |
| 33 (`liftoff`) | Lift-off sequence started. Anything still in the tunnels stays there. |
| 34 (`collapse`) | Tunnel collapsed. On purpose, I assume. |
| 35 (`shock`) | Shockwave. Everything near the rig is seeing stars. Use the next three seconds well. |
| 36 (`lull`) | That mark passed and nothing woke. The lullaby worked. Do not get used to it. |
| 37 (`fill`) | Tunnel filled. Rubble is a door that nobody can open, including us. |
| 38 (`devlost`) | They ate one of your devices. It was not cheap. |
| 39 (`start_ice`) | Ice rock. Digs like butter. Unused tunnels freeze over, so keep traffic moving. |
| 40 (`freeze`) | A tunnel froze shut. Nothing gets through there now. Nothing. |
| 41 (`borer`) | That one is digging its own way in. Straight at us. A sentry likes a straight line. |
| 42 (`guard`) | Something big is sitting in that nest. It has not moved. Let us keep it that way for now. |
| 43 (`roused`) | The brood guard is up. You went near its nest. |
| 44 (`start_hive`) | Hive rock. One nest, and it is the size of a house. It wakes a bit more at every mark. |
| 45 (`hive_first`) | The hive is awake. That was the first stage. There are four more. |
| 46 (`hive_stage`) | The hive is stirring again. Bigger brood this time. |
| 47 (`hive_last`) | Last stage. Whatever runs that hive is coming out. |
| 48 (`hive_rest`) | The hive is settling. It will not stay settled. |
| 49 (`start_hollow`) | Hollow rock. The caverns already join every nest. Less digging, more company. |
| 50 (`queen`) | Rime queen. Every tunnel she walks freezes shut behind her. Give everything down there a second way home. |
| 51 (`worm`) | Bore worm. It loops before it comes for us. The pink line is where it is going. Be there first. |
| 52 (`mother`) | Cinder mother. She bursts every lava pocket she walks past. Keep our things out from under them, or pop them first. |

### `STEPS` — The five prompts of the guided first drop.

| Line | Text |
| --- | --- |
| 57 | Drag from the glowing shaft to draw a tunnel |
| 58 | Dig through ore. The hauler carries it home |
| 59 | Each mark on the tremor meter wakes a nest |
| 60 | Tap a tunnel tile, then tap Sentry to defend |
| 61 | Hold LIFT OFF to leave with your haul |

### `reset`

| Line | Text |
| --- | --- |
| 87 | Hazard %d %s rock%s. %d minutes on the clock. |

<a id="code-game-board"></a>
## Words drawn on the board during play

`game/board.gd`

### `handle`

| Line | Text |
| --- | --- |
| 599 | BREACHED! |
| 599 | AWAKE! |
| 601 | STAGE %d OF %d |
| 610 | Nest cleared |
| 616 | Stage %d of %d cleared |
| 643 | Lit! |
| 673 | GAS! |
| 680 | SURGE! |
| 688 | LOST |
| 693 | LAVA! |
| 720 | SHOCKWAVE |
| 727 | Lullaby: the rock sleeps on |

<a id="code-game-progress"></a>
## Lock reasons on the drop card and workshop

`game/progress.gd`

### `rig_lock` — Why a rig cannot be bought yet, or "" if it can (or is owned): the full game, then its feat.

| Line | Text |
| --- | --- |
| 325 | Full game |
| 327 | Feat first |

### `level_lock` — Why a hazard level cannot be picked, or "" if it can.

| Line | Text |
| --- | --- |
| 479 | Clear a core at hazard %d |
| 481 | Full game |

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

<a id="code-sim-world"></a>
## Why a tap was refused, shown as a toast

`sim/world.gd`

### `place_error` — Why a device cannot be placed on a tile, or "" if it can.

| Line | Text |
| --- | --- |
| 665 | Not now |
| 667 | Not unlocked |
| 669 | Needs an open tunnel |
| 671 | Not connected to the rig |
| 673 | Under water |
| 675 | Tile already has a device |
| 677 | Not inside a nest |
| 680 | Too close to the rig |
| 682 | Not enough power |

### `fill_error` — Why the drill cannot fill a tile with rubble, or "" if it can.

| Line | Text |
| --- | --- |
| 689 | Needs the backfill upgrade |
| 691 | Needs an open tunnel |
| 693 | Not connected to the rig |
| 695 | Too close to the rig |
| 697 | Under water |
| 699 | Not inside a nest |
| 701 | Tile has a device |
| 703 | Ore on that tile |
