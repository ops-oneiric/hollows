extends SceneTree
## Prints one line per seed: a hash of the generated rock, then the final
## state hash of each bot policy's run. Used to check that the simulation
## still plays out exactly as recorded in tests/golden.txt.
##
##   godot --headless --path . --script res://tools/hashes.gd -- --seeds 20 --from 1

const C = preload("res://sim/consts.gd")
const Content = preload("res://sim/content.gd")
const Gen = preload("res://sim/gen.gd")
const Bots = preload("res://sim/bots.gd")
const Rng = preload("res://sim/rng.gd")


static func rock_hash(seed_value: int) -> int:
	var a := Gen.generate(seed_value, Content.asteroid("iron"))
	var h := 0x811C9DC5
	for i in C.N:
		h = Rng.imul(h ^ a.tiles[i], 0x01000193)
	for n in a.nests:
		h = Rng.imul(h ^ n.center, 0x01000193)
	return h


static func line(seed_value: int) -> String:
	var parts: Array[String] = [str(seed_value), str(rock_hash(seed_value))]
	for p in Bots.POLICIES:
		var r := Bots.run_bot(seed_value, p)
		parts.append("%s:%s:%d:%d:%d" % [p, r.result, r.banked, r.seconds, r.hash])
	return " ".join(parts)


func _init() -> void:
	var seeds := 10
	var from := 1
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--seeds":
			seeds = int(args[i + 1])
		elif args[i] == "--from":
			from = int(args[i + 1])
	Content.ensure()
	for s in range(from, from + seeds):
		print(line(s))
	quit()
