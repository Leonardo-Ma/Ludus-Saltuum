class_name WorldSaveData
extends Resource

## Saved fields keyed by persistent entity ID
@export var entity_states: Dictionary[StringName, Dictionary] = { }

## Version of collected and defeated entity keys in v1 and v2 saves
@export_storage var entity_id_version: int = 0
@export_storage var collected_collectible_ids: Dictionary[StringName, bool] = { }
@export_storage var killed_enemy_ids: Dictionary[StringName, bool] = { }
@export_storage var broken_prop_ids: Dictionary[StringName, bool] = { }


#region Save migration
## Imports placements with stable IDs. Earlier path-based keys reset world object state
func migrate_legacy_entity_states() -> void:
	if entity_id_version == 1:
		_import_legacy_flags(collected_collectible_ids, &"collected")
		_import_legacy_flags(killed_enemy_ids, &"killed")
		_import_legacy_flags(broken_prop_ids, &"broken")
	entity_id_version = 0
	collected_collectible_ids.clear()
	killed_enemy_ids.clear()
	broken_prop_ids.clear()


func _import_legacy_flags(ids: Dictionary[StringName, bool], field: StringName) -> void:
	for id: StringName in ids:
		var state: Dictionary = entity_states.get(id, { })
		state[field] = true
		entity_states[id] = state
#endregion
