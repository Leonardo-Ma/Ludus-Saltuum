extends SaveController

## Stores world state independently of which placements are currently loaded

var _entity_states: Dictionary[StringName, Dictionary] = { }
var _registered_entities: Dictionary[StringName, PersistentState] = { }


func _child_ready() -> void:
	ApplicationStateManager.main_menu_requested.connect(initialize_new_save_data)


func _on_save_requested(data: SaveData) -> void:
	data.world.entity_states = _entity_states.duplicate(true)


#region Save & Load & Reset
func initialize_new_save_data() -> void:
	_entity_states.clear()
	_restore_registered_entities()


func apply_save_data(data: WorldSaveData) -> void:
	_entity_states = data.entity_states.duplicate(true)
	_restore_registered_entities()


func _restore_registered_entities() -> void:
	for entity: PersistentState in _registered_entities.values():
		if not entity.owner.is_queued_for_deletion():
			prune_and_restore_entity_state(entity)


## Restores registered placement, pruning default-valued fields before gameplay callbacks run and preserving unknown fields
func prune_and_restore_entity_state(entity: PersistentState, restore_defaults: bool = true) -> void:
	var id: StringName = entity.entity_id
	var state: Dictionary = get_entity_state(id)
	if state.is_empty() and not restore_defaults:
		_entity_states.erase(id)
		return
	var current: Dictionary = { }
	for field: Variant in state:
		if not entity.defaults.has(field) or state[field] != entity.defaults[field]:
			current[field] = state[field]
	if current.is_empty():
		_entity_states.erase(id)
	else:
		_entity_states[id] = current.duplicate(true)
	entity.restore_state(state)


## Drops saved states of every placement in a permanently discarded instance, so endless runs keep saves bounded
func discard_instance_states(instance_id: StringName) -> void:
	var prefix: String = String(instance_id) + PersistentState.INSTANCE_ID_SEPARATOR
	for id: StringName in _entity_states.keys():
		if String(id).begins_with(prefix):
			_entity_states.erase(id)

#endregion


#region Placement Validation
## Checks authored and staged entities together before adding regenerated content to the scene
func can_apply_save_data(data: WorldSaveData, staged: Array[Node], outgoing: Array[Node]) -> bool:
	if data.entity_states.has(&""):
		return false
	var ids: Dictionary[StringName, bool] = { }
	for entity: PersistentState in _registered_entities.values():
		if entity.owner.is_queued_for_deletion() or _belongs_to_any(entity, outgoing):
			continue
		if not _validate_entity(entity, data, ids):
			return false
	for root: Node in staged:
		for node: Node in root.find_children("*", "", true, false):
			if node is PersistentState and not _validate_entity(node, data, ids):
				return false
	return true


func _belongs_to_any(entity: PersistentState, roots: Array[Node]) -> bool:
	for root: Node in roots:
		if root.is_ancestor_of(entity):
			return true
	return false


func _validate_entity(entity: PersistentState, data: WorldSaveData, ids: Dictionary[StringName, bool]) -> bool:
	var id: StringName = entity.entity_id
	if id.is_empty() or ids.has(id) or not entity.accepts_state(data.entity_states.get(id, { })):
		return false
	ids[id] = true
	return true
#endregion


#region Registration and state access
func register_entity(entity: PersistentState) -> bool:
	var id: StringName = entity.entity_id
	var existing: PersistentState = _registered_entities.get(id)
	var valid: bool = (existing == null or existing.owner.is_queued_for_deletion()) and entity.accepts_state(_entity_states.get(id, { }))
	if not valid:
		get_tree().quit(1)
		assert(false, "Duplicate entity ID or incompatible saved state for %s in %s" % [entity.owner.name, name])
		return false
	_registered_entities[id] = entity
	return true


func unregister_entity(entity: PersistentState) -> void:
	if _registered_entities.get(entity.entity_id) == entity:
		_registered_entities.erase(entity.entity_id)


func get_entity_state(id: StringName) -> Dictionary:
	var state: Dictionary = _entity_states.get(id, { })
	return state.duplicate(true)


func set_entity_value(entity: PersistentState, field: StringName, value: Variant) -> void:
	var id: StringName = entity.entity_id
	assert(_registered_entities.get(id) == entity, "Unregistered placement %s in %s" % [entity.owner.name, name])
	var state: Dictionary = _entity_states.get(id, { })
	if value == entity.defaults[field]:
		state.erase(field)
	else:
		state[field] = value
	if state.is_empty():
		_entity_states.erase(id)
	else:
		_entity_states[id] = state.duplicate(true)
#endregion
