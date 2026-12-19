extends RefCounted
## Seeded 32-bit generator (mulberry32). One instance drives a whole run.
##
## GDScript integers are 64-bit, so every step masks back to 32 bits. The
## sequence is identical on every platform.

const M := 0xFFFFFFFF

var s: int


func _init(seed_value: int) -> void:
	s = seed_value & M


## 32-bit wrapping multiply of two unsigned 32-bit values.
static func imul(a: int, b: int) -> int:
	return ((a & 0xFFFF) * b + ((((a >> 16) * b) & 0xFFFF) << 16)) & M


## Next unsigned 32-bit integer.
func next() -> int:
	s = (s + 0x6D2B79F5) & M
	var a := s
	var t := imul(a ^ (a >> 15), a | 1)
	t = t ^ ((t + imul(t ^ (t >> 7), t | 61)) & M)
	return (t ^ (t >> 14)) & M


## Integer in [0, n).
func below(n: int) -> int:
	return 0 if n <= 1 else next() % n


## Integer in [a, b], inclusive.
func between(a: int, b: int) -> int:
	return a + below(b - a + 1)


## True pct times out of 100.
func chance(pct: int) -> bool:
	return below(100) < pct


## Mixes two integers into a new seed.
static func mix_seed(a: int, b: int) -> int:
	var h := (a ^ 0x9E3779B9) & M
	h = imul(h ^ ((b + 0x7F4A7C15) & M), 0x85EBCA6B)
	h ^= h >> 13
	h = imul(h, 0xC2B2AE35)
	return (h ^ (h >> 16)) & M
