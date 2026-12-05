class_name ProceduralId
extends RefCounted

## Derives chunk seeds and persistent identities for regenerated placements


static func chunk_seed(world_seed: int, chunk_key: int) -> int:
	return hash(PackedInt64Array([world_seed, chunk_key]))


static func instance_id(world_seed: int, chunk_key: int) -> StringName:
	return StringName("%d:%d" % [world_seed, chunk_key])
