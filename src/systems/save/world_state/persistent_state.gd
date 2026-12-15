class_name PersistentState
extends Node

## Connects one authored placement's saved fields to its gameplay state

## Field names and types owned by this scene. Missing fields use these defaults
@export var defaults: Dictionary[StringName, Variant] = { }

## Editor-assigned ID for placements without an existing ID on their scene root
@export_storage var placement_id: StringName

## Unique across authored and procedural placements
var entity_id: StringName

var _restore: Callable
var _is_generated: bool = false


#region Placement identity
## Assigns chunk-qualified placement ID before entering tree
func assign_instance_id(instance_id: StringName, instance_root: Node) -> bool:
	assert(not is_inside_tree() and entity_id.is_empty(), "Invalid placement assignment in " + name)
	if owner == null:
		return false
	var local_id: StringName = _resolve_id(instance_root)
	if local_id.is_empty():
		return false
	entity_id = StringName("%s:%s" % [instance_id, local_id])
	_is_generated = true
	return true


func is_generated() -> bool:
	return _is_generated


func _resolve_id(instance_root: Node = null) -> StringName:
	var existing_id: Variant = owner.get(&"placement_id")
	if existing_id is StringName:
		return AuthoredEntityId.resolve(owner, existing_id, instance_root)
	return AuthoredEntityId.resolve(self, placement_id, instance_root)
#endregion


#region Lifecycle
## Call after gameplay dependencies are initialized
func bind(restore: Callable) -> void:
	assert(not _restore.is_valid() and owner != null and not defaults.is_empty(), "Invalid state binding in " + name)
	_restore = restore
	if entity_id.is_empty():
		entity_id = _resolve_id()
		assert(owner.owner == null or not entity_id.is_empty(), "Placement ID or enclosing scope missing in " + owner.name)
	if not entity_id.is_empty() and WorldSaveController.register_entity(self):
		var state: Dictionary = WorldSaveController.get_entity_state(entity_id)
		if not state.is_empty():
			restore_state(state)


func _enter_tree() -> void:
	if _restore.is_valid() and not entity_id.is_empty():
		WorldSaveController.register_entity(self)


func _exit_tree() -> void:
	WorldSaveController.unregister_entity(self)
#endregion


#region State
func accepts_state(state: Dictionary) -> bool:
	for field: Variant in state:
		if not defaults.has(field) or typeof(state[field]) != typeof(defaults[field]):
			return false
	return true


## Applies state silently, including defaults for missing fields
func restore_state(state: Dictionary) -> void:
	var restored: Dictionary[StringName, Variant] = defaults.duplicate(true)
	restored.merge(state, true)
	_restore.call(restored)


## Records a gameplay change before its scene can unload
func set_value(field: StringName, value: Variant) -> void:
	assert(defaults.has(field) and typeof(value) == typeof(defaults[field]), "Invalid saved field in " + name)
	if not entity_id.is_empty():
		WorldSaveController.set_entity_value(self, field, value)
#endregion
