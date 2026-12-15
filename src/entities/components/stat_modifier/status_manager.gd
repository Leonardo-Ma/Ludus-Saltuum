@icon("uid://8oobpjog6je2") #five_pointed_star.png
class_name StatusManager
extends Node

signal statuses_changed
signal status_removed(status_id: StringName)

@export_category("Statuses")
## Statuses that are permanent/innate (like passives or racial bonuses)
@export var permanent_statuses: Array[StatusEffect] = []
## Statuses applied at startup that remain until removed or cleared with temporary statuses
@export var initial_statuses: Array[StatusEffect] = []

var _active_statuses: Dictionary[StringName, ActiveStatusEffect] = { }

var _target: AggressiveEntity


func _ready() -> void:
	_target = get_owner() as AggressiveEntity
	assert(_target != null, "StatusManager target is not AggressiveEntity: " + self.name)
	# Effects reach into owner components, so startup statuses wait until whole owner scene is ready
	assert(not _target.is_node_ready(), "Owner already ready, startup statuses would never apply in " + name)
	_target.ready.connect(_apply_startup_statuses, CONNECT_ONE_SHOT)


func _apply_startup_statuses() -> void:
	for status: StatusEffect in permanent_statuses:
		if status:
			assert(
				status.resource_path.get_extension() == "tres",
				"status " + name + " must be external .tres attached, not edited in editor inspector",
			)
			apply_status(status)
	for status: StatusEffect in initial_statuses:
		if status:
			assert(
				status.resource_path.get_extension() == "tres",
				"status " + name + " must be external .tres attached, not edited in editor inspector",
			)
			apply_status(status)


func _process(delta: float) -> void:
	assert(_target, "StatusManager target missing in " + name)
	for active: ActiveStatusEffect in _active_statuses.values():
		active.process_time(delta)


## Current effects in application order for status displays and other consumers
func get_active_statuses() -> Array[ActiveStatusEffect]:
	return _active_statuses.values()


func apply_status(
	status: StatusEffect,
	duration: float = -1.0,
	stack_mode: StatusEffect.StackMode = StatusEffect.StackMode.REPLACE,
	max_stacks: int = 1,
	tick_interval: float = 1.0,
) -> void:
	# Same ID from different resource (shrink over gigantify) replaces instead of refreshing
	if _active_statuses.has(status.get_id()) and _active_statuses[status.get_id()].status != status:
		remove_status(status.get_id())

	if _active_statuses.has(status.get_id()):
		var active_status: ActiveStatusEffect = _active_statuses[status.get_id()]
		active_status.duration = duration
		active_status.stack_mode = stack_mode
		active_status.max_stacks = max_stacks
		active_status.tick_interval = tick_interval
		active_status.handle_reapplication()
	else:
		var new_active: ActiveStatusEffect = ActiveStatusEffect.new(status, _target, duration, stack_mode, max_stacks, tick_interval)
		new_active.expired.connect(_on_status_expired)
		_active_statuses[status.get_id()] = new_active

	statuses_changed.emit()


func remove_status(status_id: StringName) -> void:
	if _active_statuses.has(status_id):
		var active: ActiveStatusEffect = _active_statuses[status_id]
		active.expired.disconnect(_on_status_expired)
		active.remove()
		_active_statuses.erase(status_id)
		status_removed.emit(status_id)
		statuses_changed.emit()


func _on_status_expired(active_status: ActiveStatusEffect) -> void:
	remove_status(active_status.status.get_id())


func clear_temporary_statuses() -> void:
	var keys_to_remove: Array[StringName] = []
	for key: StringName in _active_statuses:
		var active: ActiveStatusEffect = _active_statuses[key]
		if active.status not in permanent_statuses:
			keys_to_remove.append(key)

	for key: StringName in keys_to_remove:
		remove_status(key)
