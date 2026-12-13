class_name WorldSaveData
extends Resource

## Saved fields keyed by persistent entity ID
@export var entity_states: Dictionary[StringName, Dictionary] = { }

## Version of collected and defeated entity keys in v1 and v2 saves
@export_storage var entity_id_version: int = 0
@export_storage var collected_collectible_ids: Dictionary[StringName, bool] = { }
@export_storage var killed_enemy_ids: Dictionary[StringName, bool] = { }
@export_storage var broken_prop_ids: Dictionary[StringName, bool] = { }
