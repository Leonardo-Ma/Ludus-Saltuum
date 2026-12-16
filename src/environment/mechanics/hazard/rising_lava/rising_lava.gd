class_name RisingLava
extends Hazard

## Awaits if someone in activation area. Rises if not [br]
## Returns to authored height on player respawn, so each attempt restarts from its own area [br]
## Origin marks lava surface. Heights are parent space, chunks are unscaled

const CATCH_UP_SPEED_MULTIPLIER: float = 15.0

@export_range(0.1, 10.0, 0.1, "suffix:m/s") var rise_speed: float = 1.0
## Departure starts rising or increases speed if lava lags behind
@export var activation_areas: Array[Area3D] = []
## Surface returns to normal speed this far below departed area origin
@export_range(0.0, 50.0, 0.5, "suffix:m") var start_depth: float = 6.0
## Rising stops this far above authored height
@export_range(0.0, 500.0, 0.5, "suffix:m") var max_rise: float = 30.0

var _authored_position: Vector3
var _catch_up_height: float
var _is_respawning: bool = false


func _child_ready() -> void:
	assert(attack and attack.hitkill, "RisingLava: attack must be hitkill in " + name)
	assert(not activation_areas.is_empty() and not activation_areas.has(null), "Activation areas missing in " + name)
	_authored_position = position
	_catch_up_height = _authored_position.y
	set_physics_process(false)
	for area: Area3D in activation_areas:
		area.body_entered.connect(_on_activation_area_entered)
		area.body_exited.connect(_on_activation_area_exited.bind(area))
	ControlledEntityEvents.player_respawning.connect(_on_player_respawning)
	ControlledEntityEvents.player_finished_respawning.connect(_on_player_finished_respawning)


#region Lava movement
func _physics_process(delta: float) -> void:
	var rise_limit: float = _get_rise_limit()
	var catch_up_limit: float = minf(_catch_up_height, rise_limit)
	var next_height: float
	if position.y < catch_up_limit:
		next_height = move_toward(position.y, catch_up_limit, rise_speed * CATCH_UP_SPEED_MULTIPLIER * delta)
		if next_height >= catch_up_limit:
			_catch_up_height = _authored_position.y
	else:
		next_height = move_toward(position.y, rise_limit, rise_speed * delta)
	position.y = next_height
	if next_height >= rise_limit:
		set_physics_process(false)


func _get_rise_limit() -> float:
	return _authored_position.y + max_rise
#endregion


#region Activation and respawn
func _on_activation_area_entered(body: Node3D) -> void:
	if body.is_in_group(Groups.CONTROLLED):
		set_physics_process(false)


func _on_activation_area_exited(body: Node3D, area: Area3D) -> void:
	if _is_respawning or not body.is_in_group(Groups.CONTROLLED) or body.is_queued_for_deletion():
		return
	for other_area: Area3D in activation_areas:
		if other_area != area and other_area.overlaps_body(body):
			return
	var height_difference: float = area.global_position.y - global_position.y - start_depth
	_catch_up_height = maxf(_catch_up_height, position.y + height_difference)
	set_physics_process(position.y < _get_rise_limit())


func _on_player_respawning(_duration: float) -> void:
	_is_respawning = true
	set_physics_process(false)
	position = _authored_position
	_catch_up_height = _authored_position.y


func _on_player_finished_respawning() -> void:
	_is_respawning = false
#endregion
