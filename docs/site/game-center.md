# DrillBot in Game Center

What to enter in App Store Connect, under the app's **Game Center** section
in the sidebar. The IDs must match exactly: they can't be changed
afterwards, and the game finds each item by its ID (`data/center.json`). The
pictures are 1024 × 1024 PNGs in the [game-center](game-center) folder.

## Leaderboards

### 1. Daily rock

| Field | Value |
| --- | --- |
| Type | **Recurring** |
| Reference name | Daily rock |
| Leaderboard ID | `com.helix.drillbot.daily` |
| Start date and time | The next midnight, **00:00 UTC** |
| Duration | 1 day |
| Restarts interval | 1 day |
| Score format | Integer |
| Score submission type | Best score |
| Sort order | High to low |
| Score range | Leave empty |
| Display name (English) | Daily Rock |
| Description | Ore banked on today's rock. One try, the same rock for everyone. |
| Score suffix | ore (singular and plural) |
| Image | `game-center/daily.png` |

The start time matters. The daily rock changes at midnight UTC, and the game
sends a score only to the board that started on the same UTC day.

### 2. Best haul

| Field | Value |
| --- | --- |
| Type | **Classic** |
| Reference name | Best haul |
| Leaderboard ID | `com.helix.drillbot.best` |
| Score format | Integer |
| Score submission type | Best score |
| Sort order | High to low |
| Score range | Leave empty |
| Display name (English) | Best Haul |
| Description | The most ore banked in one drop. |
| Score suffix | ore (singular and plural) |
| Image | `game-center/best.png` |

## Achievements

For all of them: **Hidden** No, **Achievable more than once** No. They add up
to 900 of the 1,000 points an app may give, so there is room for more later.

### 1. Off the Rock

| Field | Value |
| --- | --- |
| Reference name | Off the Rock |
| Achievement ID | `com.helix.drillbot.first_liftoff` |
| Point value | 40 |
| Display name (English) | Off the Rock |
| Pre-earned description | Lift off with your hold. |
| Earned description | You lifted off with your hold. |
| Image | `game-center/first_liftoff.png` |

### 2. Cored

| Field | Value |
| --- | --- |
| Reference name | Cored |
| Achievement ID | `com.helix.drillbot.first_core` |
| Point value | 60 |
| Display name (English) | Cored |
| Pre-earned description | Clear a rock's core nest. |
| Earned description | You cleared a core nest. |
| Image | `game-center/first_core.png` |

### 3. Family Trouble

| Field | Value |
| --- | --- |
| Reference name | Family Trouble |
| Achievement ID | `com.helix.drillbot.matriarch` |
| Point value | 100 |
| Display name (English) | Family Trouble |
| Pre-earned description | Beat the matriarch in an Iron or Hive core. |
| Earned description | You beat the matriarch. |
| Image | `game-center/matriarch.png` |

### 4. The Big Thaw

| Field | Value |
| --- | --- |
| Reference name | The Big Thaw |
| Achievement ID | `com.helix.drillbot.rime_queen` |
| Point value | 100 |
| Display name (English) | The Big Thaw |
| Pre-earned description | Beat the rime queen in an Ice core. |
| Earned description | You beat the rime queen. |
| Image | `game-center/rime_queen.png` |

### 5. Bored Stiff

| Field | Value |
| --- | --- |
| Reference name | Bored Stiff |
| Achievement ID | `com.helix.drillbot.bore_worm` |
| Point value | 100 |
| Display name (English) | Bored Stiff |
| Pre-earned description | Beat the bore worm in a Hollow core. |
| Earned description | You beat the bore worm. |
| Image | `game-center/bore_worm.png` |

### 6. Fire Drill

| Field | Value |
| --- | --- |
| Reference name | Fire Drill |
| Achievement ID | `com.helix.drillbot.cinder_mother` |
| Point value | 100 |
| Display name (English) | Fire Drill |
| Pre-earned description | Beat the cinder mother in a Lava core. |
| Earned description | You beat the cinder mother. |
| Image | `game-center/cinder_mother.png` |

### 7. Turning the Tide

| Field | Value |
| --- | --- |
| Reference name | Turning the Tide |
| Achievement ID | `com.helix.drillbot.undertow` |
| Point value | 100 |
| Display name (English) | Turning the Tide |
| Pre-earned description | Beat the undertow in a Tide core. |
| Earned description | You beat the undertow. |
| Image | `game-center/undertow.png` |

### 8. Hazard Pay

| Field | Value |
| --- | --- |
| Reference name | Hazard Pay |
| Achievement ID | `com.helix.drillbot.hazard_five` |
| Point value | 100 |
| Display name (English) | Hazard Pay |
| Pre-earned description | Lift off at hazard 5. |
| Earned description | You lifted off at hazard 5. |
| Image | `game-center/hazard_five.png` |

### 9. Heavy Lifting

| Field | Value |
| --- | --- |
| Reference name | Heavy Lifting |
| Achievement ID | `com.helix.drillbot.big_haul` |
| Point value | 100 |
| Display name (English) | Heavy Lifting |
| Pre-earned description | Bank 250 ore in one drop. |
| Earned description | You banked 250 ore in one drop. |
| Image | `game-center/big_haul.png` |

### 10. Seven Straight

| Field | Value |
| --- | --- |
| Reference name | Seven Straight |
| Achievement ID | `com.helix.drillbot.daily_week` |
| Point value | 100 |
| Display name (English) | Seven Straight |
| Pre-earned description | Fly the daily rock seven days in a row. |
| Earned description | You flew the daily rock seven days in a row. |
| Image | `game-center/daily_week.png` |

## Before release

- Turn on Game Center for the app version, and add both leaderboards and all
  the achievements to it. The first time, Apple reviews them together with
  the app version.
- Once an achievement is live it can't be deleted and its points can't
  change.
- Apple's testing uses the same servers as released games, and friends can
  see scores and achievements from testing. Remove the test scores from the
  leaderboards before release.

The pictures are drawn from the game's own art by
`tools/make_achievements.gd`.
