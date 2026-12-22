class_name WorldSaveData
extends Resource

## Saved fields keyed by persistent entity ID
@export var entity_states: Dictionary[StringName, Dictionary] = { }
