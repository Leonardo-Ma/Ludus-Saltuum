class_name SaveMigration
extends RefCounted

## Upgrades deserialized snapshots one schema version at a time


## Mutates snapshot in memory and returns whether its schema is supported
static func upgrade(data: SaveData) -> bool:
	if data.save_version == 1 and not _migrate_v1_to_v2(data):
		return false
	if data.save_version == 2:
		_migrate_v2_to_v3(data.world)
		data.save_version = 3
	if data.save_version == 3:
		data.save_version = 4
	return data.save_version == SaveData.CURRENT_VERSION


## v1 stored skills as resource references, v2 stores SkillDefinition.id
static func _migrate_v1_to_v2(data: SaveData) -> bool:
	for definition: SkillDefinition in data.player.unlocked_skills:
		if definition == null:
			return false
	for definition: SkillDefinition in data.player.unlocked_skills:
		data.player.unlocked_skill_ids.append(definition.id)
	data.player.unlocked_skills.clear()
	data.save_version = 2
	return true


## Imports placements with stable IDs. Earlier path-based keys reset world object state
static func _migrate_v2_to_v3(world: WorldSaveData) -> void:
	if world.entity_id_version == 1:
		_import_legacy_flags(world, world.collected_collectible_ids, &"collected")
		_import_legacy_flags(world, world.killed_enemy_ids, &"killed")
		_import_legacy_flags(world, world.broken_prop_ids, &"broken")
	world.entity_id_version = 0
	world.collected_collectible_ids.clear()
	world.killed_enemy_ids.clear()
	world.broken_prop_ids.clear()


static func _import_legacy_flags(world: WorldSaveData, ids: Dictionary[StringName, bool], field: StringName) -> void:
	for id: StringName in ids:
		var state: Dictionary = world.entity_states.get(id, { })
		state[field] = true
		world.entity_states[id] = state
