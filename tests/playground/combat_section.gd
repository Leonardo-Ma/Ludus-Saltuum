class_name CombatSection
extends Node3D

## Spawns its encounter when plate is pressed and replaces it on every later press

@export var encounter: PackedScene
@export var plate: GroundButton

var _active_encounter: Node3D


func _ready() -> void:
	assert(encounter != null and plate != null, "Encounter or plate missing in " + name)
	# Plate reports from a physics callback, where bodies cannot be added or removed
	plate.button_toggled_on.connect(restart, CONNECT_DEFERRED)


func restart() -> void:
	if _active_encounter != null:
		remove_child(_active_encounter)
		_active_encounter.queue_free()
	# New instance ID keeps kills recorded by previous encounter from applying to this one
	_active_encounter = WorldInstance.instantiate(encounter, AuthoredEntityId.generate())
	assert(_active_encounter != null, "Encounter placements are invalid in " + name)
	for node: Node in _active_encounter.find_children("*", "", true, false):
		if node is ProjectileAttackComponent:
			node.projectile_parent = _active_encounter
	add_child(_active_encounter)


func has_started() -> bool:
	return _active_encounter != null
