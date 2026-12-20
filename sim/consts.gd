extends RefCounted
## Shared constants for the deterministic simulation.
##
## Everything under res://sim uses integer math only, so a replay of a seed plus
## its input log gives the same result on every device.

const W := 36
const H := 56
const N := W * H

## Simulation ticks per second. Drawing runs separately.
const TPS := 30

## Sub-tile units in one tile. A speed of 1.00 tiles/s is 100 units per tick.
const UNIT := 3000

const INF := 32767

# Tile types.
const VOID := 0
const REGOLITH := 1
const ROCK := 2
const HARD := 3
const IRON := 4
const COBALT := 5
const LUMEN := 6
const GAS := 7
const OPEN := 8
const NEST := 9
const AMBER := 10
## A tunnel on an Ice asteroid that froze shut. Thin ice: quick to dig again.
const FROST := 11
## A lava pocket in the rock. Hidden until scanned; opening it floods the
## tunnels below.
const MAGMA := 12
## Molten lava in a tunnel: passable to no one until it cools back to tunnel.
const LAVA := 13

## Ore kinds, also used for loose ore lying in tunnels. 0 means none.
const ORE_NONE := 0
const ORE_IRON := 1
const ORE_COBALT := 2
const ORE_LUMEN := 3
const ORE_VALUE: Array[int] = [0, 1, 3, 8]
const ORE_NAME: Array[String] = ["", "iron", "cobalt", "lumen"]

# Neighbor order is fixed (N, E, S, W) so searches are deterministic.
const DX: Array[int] = [0, 1, 0, -1]
const DY: Array[int] = [-1, 0, 1, 0]

## Base dig time in ticks for each tile type (0 where it does not apply).
const DIG_TICKS: Array[int] = [0, 9, 24, 75, 24, 24, 24, 0, 0, 0, 45, 9, 24, 0]


static func idx(x: int, y: int) -> int:
	return y * W + x


static func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H


## Neighbor of tile i in direction d, or -1 when it falls off the grid.
static func nb(i: int, d: int) -> int:
	var x := (i % W) + DX[d]
	var y := (i / W) + DY[d]
	if x < 0 or y < 0 or x >= W or y >= H:
		return -1
	return y * W + x


static func secs(s: float) -> int:
	return roundi(s * TPS)


static func is_solid_diggable(t: int) -> bool:
	return (t >= REGOLITH and t <= GAS) or t == AMBER or t == FROST or t == MAGMA


static func ore_of_tile(t: int) -> int:
	return t - 3 if t >= IRON and t <= LUMEN else 0


static func manhattan(a: int, b: int) -> int:
	return absi(a % W - b % W) + absi(a / W - b / W)
