# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where the party stands in each period, as a function of the session's seed and nothing else: the seeded schedule
## of layers/vsekaiCommons/design/party.md and core.json's `event`. Integers only, so every program that follows
## this page gets the same micrometres. No authority announces a party yet; what is written here is this client's
## reading of the rule, and layers/vsekaiCommons/design/party_vectors.json, outside this project, is what another program has to agree with.
##
##   draw(seed, k)       the k-th output of splitmix64 started at seed, k from 0, with its lowest bit dropped
##                       (63 bits, never negative)
##   point 0             x and z each -bound + draw % (2 * bound + 1): draws 0 and 1
##   point n, n >= 1     the point before it, moved jump_micrometres along (dx, dz), then reflected into the
##                       bound; dx = draw(2n) % 65536 - 32768, dz = draw(2n + 1) % 65536 - 32768, and (1, 0) when
##                       both are 0; each component is sign * (|d| * jump_micrometres * 1024) / isqrt((dx*dx +
##                       dz*dz) << 20), divisions rounding down
##   reflection          per axis, while past +bound: 2 * bound - v; while past -bound: -2 * bound - v
##   bound               region_half_micrometres - margin_micrometres
## The party stands on the ground, y = 0. The period is every_ticks of the island's tick.

const GAMMA := -7046029254386353131 # 0x9E3779B97F4A7C15
const MIX_1 := -4658895280553007687 # 0xBF58476D1CE4E5B9
const MIX_2 := -7723592293110705685 # 0x94D049BB133111EB
const MICROMETRES_PER_METRE := 1000000

## core.json `event`.
const EVERY_TICKS := 1920
const RADIUS_METRES := 50
const MAX_JUMP_METRES := 500
const MARGIN_METRES := 100
## Not in core.json: the half-width of the square the party may reach. Provisional.
const REGION_HALF_METRES := 1000


## The k-th output of splitmix64 from p_seed, as 64 bits.
static func splitmix64(p_seed: int, p_index: int) -> int:
	var z := p_seed + (p_index + 1) * GAMMA
	z = (z ^ ((z >> 30) & 0x3ffffffff)) * MIX_1
	z = (z ^ ((z >> 27) & 0x1fffffffff)) * MIX_2
	return z ^ ((z >> 31) & 0x1ffffffff)


static func draw(p_seed: int, p_index: int) -> int:
	return (splitmix64(p_seed, p_index) >> 1) & 0x7fffffffffffffff


static func integer_square_root(p_value: int) -> int:
	var root := int(sqrt(float(p_value)))
	while root * root > p_value:
		root -= 1
	while (root + 1) * (root + 1) <= p_value:
		root += 1
	return root


static func reflected(p_value: int, p_bound: int) -> int:
	var value := p_value
	while value > p_bound or value < -p_bound:
		value = 2 * p_bound - value if value > p_bound else -2 * p_bound - value
	return value


## The jump of period p_period (1 or later), before reflection: [x, z] micrometres.
static func jump(p_seed: int, p_period: int, p_jump_micrometres: int) -> PackedInt64Array:
	var dx := draw(p_seed, 2 * p_period) % 65536 - 32768
	var dz := draw(p_seed, 2 * p_period + 1) % 65536 - 32768
	if dx == 0 and dz == 0:
		dx = 1
	var length := integer_square_root((dx * dx + dz * dz) << 20)
	return PackedInt64Array([signi(dx) * ((absi(dx) * p_jump_micrometres * 1024) / length),
			signi(dz) * ((absi(dz) * p_jump_micrometres * 1024) / length)])


## The point of period p_period from the point of the period before it ([x, z] micrometres; unread for period 0).
static func step(p_seed: int, p_period: int, p_previous: PackedInt64Array, p_jump_micrometres: int,
		p_bound_micrometres: int) -> PackedInt64Array:
	if p_period == 0:
		return PackedInt64Array([draw(p_seed, 0) % (2 * p_bound_micrometres + 1) - p_bound_micrometres,
				draw(p_seed, 1) % (2 * p_bound_micrometres + 1) - p_bound_micrometres])
	var by := jump(p_seed, p_period, p_jump_micrometres)
	return PackedInt64Array([reflected(p_previous[0] + by[0], p_bound_micrometres),
			reflected(p_previous[1] + by[1], p_bound_micrometres)])


## The point of period p_period with core.json's numbers, stepping from period 0.
static func point(p_seed: int, p_period: int) -> PackedInt64Array:
	var bound := (REGION_HALF_METRES - MARGIN_METRES) * MICROMETRES_PER_METRE
	var at := step(p_seed, 0, PackedInt64Array([0, 0]), 0, bound)
	for period in range(1, p_period + 1):
		at = step(p_seed, period, at, MAX_JUMP_METRES * MICROMETRES_PER_METRE, bound)
	return at


static func period_of_tick(p_tick: int) -> int:
	return p_tick / EVERY_TICKS


static func ticks_to_next_move(p_tick: int) -> int:
	return EVERY_TICKS - p_tick % EVERY_TICKS
