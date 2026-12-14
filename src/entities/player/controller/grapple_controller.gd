class_name GrappleController
extends Node

## Selects aimed or nearby grapple bars, casts hook, guides player to bar through collision checked route
## Responds to control changes and requests exclusive movement from [PlayerMovementComponent] once hook attaches

signal landed_on_bar(bar: GrappleBar)

enum Phase {
	IDLE = 0,
	CASTING = 1,
	PULLING = 2,
	LANDING = 3,
}

enum Offer {
	HIDDEN = 0,
	DISABLED = 1,
	ENABLED = 2,
}

const AIM_CONE_SIDES: int = 16
const AIM_SWITCH_MARGIN_DEGREES: float = 1.5

@export_category("Targeting")
@export_range(1.0, 40.0, 0.5, "suffix:m") var max_reach: float = 11.0
@export_range(1.0, 80.0, 0.5, "suffix:m") var aim_distance: float = 30.0:
	set(distance):
		aim_distance = distance
		if is_node_ready():
			_update_aim_cone()
## Angle from camera aim to edge of aim assist cone
@export_range(1.0, 20.0, 0.5, "suffix:°") var aim_half_angle: float = 9.0:
	set(angle):
		aim_half_angle = angle
		if is_node_ready():
			_update_aim_cone()
## Layers that block aim and hook travel (World and World Object in player scene)
@export_flags_3d_physics var obstruction_mask: int
@export var proximity: Area3D

@export_category("Traversal")
@export_range(1.0, 100.0, 0.5, "suffix:m/s") var cast_speed: float = 30.0
@export_range(1.0, 40.0, 0.5, "suffix:m/s") var pull_speed: float = 12.0
@export_range(1.0, 15.0, 0.5, "suffix:m/s") var landing_speed: float = 4.0
@export_range(0.1, 2.0, 0.05, "suffix:m") var landing_clearance: float = 0.4
@export var hand: Marker3D
@export var visual: GrappleVisual

var _phase: Phase = Phase.IDLE
var _nearby_bars: Dictionary[Area3D, GrappleBar] = { }
var _takeoff_bar: GrappleBar
var _aimed_bar: GrappleBar
var _offered_bar: GrappleBar
var _offer: Offer = Offer.HIDDEN
var _requested_bar: GrappleBar
var _target: GrappleBar
var _hook_position: Vector3
var _route: PackedVector3Array
var _waypoint: int = 0
var _reached_step_goal: bool = false
var _floor_contact: KinematicCollision3D = KinematicCollision3D.new()
var _aim_cone_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _aim_cone_result: PhysicsIntersectShapeResult3D = PhysicsIntersectShapeResult3D.new()
var _ray_result: PhysicsIntersectRayResult3D = PhysicsIntersectRayResult3D.new()

@onready var _player: PlayerEntity = owner
@onready var _camera: Camera3D = %Camera3D
@onready var _movement: PlayerMovementComponent = %PlayerMovementComponent
@onready var _input: InputController = %InputController
@onready var _state: PlayerStateController = %PlayerStateController


#region Lifecycle and input
func _ready() -> void:
	assert(_player and proximity and hand and visual, "Grapple dependencies missing in " + name)
	assert(obstruction_mask != 0 and proximity.collision_mask != 0, "Grapple collision masks missing in " + name)
	_aim_cone_query.collide_with_areas = true
	_aim_cone_query.collide_with_bodies = false
	_update_aim_cone()

	proximity.area_entered.connect(_on_proximity_entered)
	proximity.area_exited.connect(_on_proximity_exited)

	_input.interact_pressed.connect(_queue_grapple)

	_state.local_control_changed.connect(_on_local_control_changed)
	_movement.movement_locked.connect(cancel)
	_movement.knockback_started.connect(cancel)
	_movement.jumped.connect(_on_jumped)
	_movement.landed.connect(_clear_takeoff_bar)

	_player.motion_preparing.connect(_on_motion_preparing)
	_player.motion_resolving.connect(_on_motion_resolving)
	_player.motion_resolved.connect(_on_motion_resolved)

	tree_exiting.connect(cancel)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and is_node_ready():
		cancel()


func _on_local_control_changed(enabled: bool) -> void:
	if not enabled:
		_clear_takeoff_bar()
		cancel()


func _queue_grapple() -> void:
	if _offer == Offer.ENABLED and _is_live_bar(_offered_bar):
		_requested_bar = _offered_bar
		get_viewport().set_input_as_handled()


## Clears traversal and releases movement ownership on interruption or completion
func cancel() -> void:
	if _movement.release_traversal(self):
		_player.velocity = Vector3.ZERO
	_phase = Phase.IDLE
	_requested_bar = null
	_target = null
	_set_offer(null, false)
	visual.hide_line()
#endregion


#region Targeting
func _on_proximity_entered(area: Area3D) -> void:
	if area.owner is GrappleBar:
		_nearby_bars[area] = area.owner


func _on_proximity_exited(area: Area3D) -> void:
	if _nearby_bars.get(area) == _takeoff_bar:
		_clear_takeoff_bar()
	_nearby_bars.erase(area)


func _on_jumped() -> void:
	var contact: KinematicCollision3D = _get_floor_contact()
	if contact == null:
		return
	for index: int in contact.get_collision_count():
		var collider: Object = contact.get_collider(index)
		if collider is GrappleBar and contact.get_angle(index, _player.up_direction) <= _player.floor_max_angle:
			_takeoff_bar = collider
			return


func _clear_takeoff_bar() -> void:
	_takeoff_bar = null


func _is_live_bar(bar: GrappleBar) -> bool:
	return is_instance_valid(bar) and bar.is_inside_tree() and not bar.is_queued_for_deletion()


func _can_target_bar(bar: GrappleBar, floor_contact: KinematicCollision3D) -> bool:
	return _is_live_bar(bar) and bar != _takeoff_bar and not _has_bar_floor_contact(floor_contact, bar)


func _update_aim_cone() -> void:
	var radius: float = tan(deg_to_rad(aim_half_angle)) * aim_distance
	var points: PackedVector3Array = PackedVector3Array([Vector3.ZERO])
	for side: int in range(AIM_CONE_SIDES):
		var angle: float = TAU * float(side) / float(AIM_CONE_SIDES)
		points.append(Vector3(cos(angle) * radius, sin(angle) * radius, -aim_distance))
	var cone: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	cone.points = points
	_aim_cone_query.shape = cone


func _get_aimed_bar(floor_contact: KinematicCollision3D) -> GrappleBar:
	var center: Vector2 = _camera.get_viewport().get_visible_rect().get_center()
	var origin: Vector3 = _camera.project_ray_origin(center)
	var direction: Vector3 = _camera.project_ray_normal(center)
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin,
		origin + direction * aim_distance,
		obstruction_mask,
		[_player.get_rid()],
	)
	ray.hit_from_inside = true
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	# Prefer a direct hit on a visible beam, including out-of-reach previews
	if space.intersect_ray_into(ray, _ray_result):
		var collider: Object = _ray_result.collider
		if collider is GrappleBar and _can_target_bar(collider, floor_contact):
			return collider
	return _get_assisted_bar(space, origin, direction, floor_contact)


func _get_assisted_bar(space: PhysicsDirectSpaceState3D, origin: Vector3, direction: Vector3, floor_contact: KinematicCollision3D) -> GrappleBar:
	_aim_cone_query.transform = Transform3D(Basis.looking_at(direction, _camera.global_basis.y), origin)
	_aim_cone_query.collision_mask = proximity.collision_mask
	if not space.intersect_shape_into(_aim_cone_query, _aim_cone_result):
		return null
	var best_bar: GrappleBar
	var best_angle: float = INF
	var retained_angle: float = INF
	for index: int in _aim_cone_result.get_intersection_count():
		var collider: Object = _aim_cone_result.get_collider(index)
		if not (collider is Area3D and collider.owner is GrappleBar):
			continue
		var bar: GrappleBar = collider.owner
		if not _can_target_bar(bar, floor_contact) or not _camera.is_position_in_frustum(bar.prompt_point.global_position):
			continue
		var aim_point: Vector3 = bar.landing_point.global_position
		var angle: float = rad_to_deg(direction.angle_to(aim_point - origin))
		if angle >= best_angle and bar != _aimed_bar:
			continue
		if not _clear_hook_path(origin, aim_point, bar) or not _can_reach(bar):
			continue
		if bar == _aimed_bar:
			retained_angle = angle
		if angle < best_angle:
			best_bar = bar
			best_angle = angle
	# Keep current aim until another target is clearly better aligned
	if best_bar != null and retained_angle <= best_angle + AIM_SWITCH_MARGIN_DEGREES:
		return _aimed_bar
	return best_bar


func _get_nearby_bar(floor_contact: KinematicCollision3D) -> GrappleBar:
	var nearest: GrappleBar
	var nearest_distance: float = INF
	for area: Area3D in _nearby_bars:
		var bar: GrappleBar = _nearby_bars[area]
		if not _can_target_bar(bar, floor_contact) or not _camera.is_position_in_frustum(bar.prompt_point.global_position):
			continue
		var distance: float = _player.global_position.distance_squared_to(bar.hook_point.global_position)
		if (
			(bar == _offered_bar or distance < nearest_distance) and _can_reach(bar)
			and _clear_hook_path(_camera.global_position, bar.prompt_point.global_position, bar)
		):
			if bar == _offered_bar:
				return bar
			nearest = bar
			nearest_distance = distance
	return nearest


func _can_reach(bar: GrappleBar) -> bool:
	var origin: Vector3 = hand.global_position
	var hook_point: Vector3 = bar.hook_point.global_position
	return origin.distance_squared_to(hook_point) <= max_reach * max_reach and _clear_hook_path(origin, hook_point, bar)


func _clear_hook_path(origin: Vector3, endpoint: Vector3, bar: GrappleBar) -> bool:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, endpoint, obstruction_mask, [_player.get_rid()])
	ray.hit_from_inside = true
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	return not space.intersect_ray_into(ray, _ray_result) or _ray_result.collider == bar


func _set_offer(bar: GrappleBar, enabled: bool) -> void:
	var offer: Offer = Offer.HIDDEN
	if bar != null:
		offer = Offer.ENABLED if enabled else Offer.DISABLED
	else:
		_aimed_bar = null
	if _offered_bar == bar and _offer == offer:
		return
	var new_bar: bool = _offer == Offer.HIDDEN or _offered_bar != bar
	_offered_bar = bar
	_offer = offer
	if bar != null:
		visual.show_prompt(bar.prompt_point.global_position, enabled, new_bar)
	else:
		visual.hide_prompt()
#endregion


#region Cast and route validation
# Updates targeting and attachment before normal movement is sampled
func _on_motion_preparing(delta: float) -> void:
	if not _state.has_local_control():
		return
	if _phase != Phase.IDLE and not _is_live_bar(_target):
		cancel()
		return
	if _phase == Phase.CASTING:
		_advance_cast(delta)
		return
	if _phase != Phase.IDLE:
		return
	if not _movement.allows_movement_input():
		if _offer != Offer.HIDDEN:
			cancel()
		return

	var floor_contact: KinematicCollision3D
	if not _nearby_bars.is_empty():
		floor_contact = _get_floor_contact()
	var bar: GrappleBar = _get_aimed_bar(floor_contact)
	var enabled: bool
	if bar != null:
		_aimed_bar = bar
		enabled = _can_reach(bar)
	else:
		_aimed_bar = null
		bar = _get_nearby_bar(floor_contact)
		enabled = bar != null
	var requested: GrappleBar = _requested_bar
	_requested_bar = null
	_set_offer(bar, enabled)
	if enabled and is_instance_valid(requested) and requested == bar and not _find_route(bar).is_empty():
		_start_cast(bar)


func _start_cast(bar: GrappleBar) -> void:
	_target = bar
	_hook_position = hand.global_position
	_phase = Phase.CASTING
	_set_offer(null, false)


func _advance_cast(delta: float) -> void:
	var hook_goal: Vector3 = _target.hook_point.global_position
	var next: Vector3 = _hook_position.move_toward(hook_goal, cast_speed * delta)
	if not _clear_hook_path(_hook_position, next, _target):
		cancel()
		return
	_hook_position = next
	if _hook_position != hook_goal:
		return
	if not _can_reach(_target) or not _can_target_bar(_target, _get_floor_contact()):
		cancel()
		return
	_route = _find_route(_target)
	if _route.is_empty() or not _movement.try_begin_traversal(self):
		cancel()
		return
	_waypoint = 0
	_phase = Phase.PULLING


func _find_route(bar: GrappleBar) -> PackedVector3Array:
	var start: Vector3 = _player.global_position
	var above_landing: Vector3 = bar.landing_point.global_position + _player.up_direction * landing_clearance
	var landing_pose: Transform3D = Transform3D(_player.global_basis, above_landing)
	if not _player.test_move(landing_pose, _landing_goal(bar) - above_landing, _floor_contact, _player.safe_margin):
		return PackedVector3Array()
	if not _has_bar_floor_contact(_floor_contact, bar):
		return PackedVector3Array()
	if _segment_is_clear(start, above_landing):
		return PackedVector3Array([above_landing])

	var rise: Vector3 = start + _player.up_direction * maxf(0.0, (above_landing - start).dot(_player.up_direction))
	if _segment_is_clear(start, rise) and _segment_is_clear(rise, above_landing):
		return PackedVector3Array([rise, above_landing])

	for approach: Marker3D in bar.approach_points:
		var approach_top: Vector3 = approach.global_position + _player.up_direction * landing_clearance
		var approach_base: Vector3 = approach_top + _player.up_direction * (start - approach_top).dot(_player.up_direction)
		if (
			_segment_is_clear(start, approach_base) and _segment_is_clear(approach_base, approach_top)
			and _segment_is_clear(approach_top, above_landing)
		):
			return PackedVector3Array([approach_base, approach_top, above_landing])
	return PackedVector3Array()


func _segment_is_clear(from: Vector3, to: Vector3) -> bool:
	return from.is_equal_approx(to) or not _player.test_move(Transform3D(_player.global_basis, from), to - from, null, _player.safe_margin)


func _landing_goal(bar: GrappleBar) -> Vector3:
	return bar.landing_point.global_position - _player.up_direction * landing_clearance
#endregion


#region Pull and landing
# Supplies grapple velocity immediately before the player's single collision movement step
func _on_motion_resolving(delta: float, external_force: Vector3) -> void:
	if _phase != Phase.IDLE and not external_force.is_zero_approx():
		var owned_movement: bool = _phase == Phase.PULLING or _phase == Phase.LANDING
		cancel()
		if owned_movement:
			_player.velocity = external_force
		return
	if _phase != Phase.PULLING and _phase != Phase.LANDING:
		return

	var start: Vector3 = _player.global_position
	var goal: Vector3 = _route[_waypoint] if _phase == Phase.PULLING else _landing_goal(_target)
	var speed: float = pull_speed if _phase == Phase.PULLING else landing_speed
	var next: Vector3 = start.move_toward(goal, speed * delta)
	if _phase == Phase.PULLING and not _segment_is_clear(start, next):
		cancel()
		return
	_reached_step_goal = next == goal
	_player.velocity = (next - start) / delta


# Confirms actual collision results and updates the hook line from the moved body
func _on_motion_resolved() -> void:
	match _phase:
		Phase.PULLING:
			if _player.is_on_wall() or _player.is_on_ceiling():
				cancel()
				return
			if _reached_step_goal:
				_waypoint += 1
				if _waypoint == _route.size():
					_phase = Phase.LANDING
		Phase.LANDING:
			if _player.is_on_floor():
				var bar: GrappleBar = _target
				var landed: bool = _has_bar_floor_contact(_get_floor_contact(), bar)
				cancel()
				if landed:
					landed_on_bar.emit(bar)
				return
			if _player.is_on_wall() or _player.is_on_ceiling() or _reached_step_goal:
				cancel()
				return

	if _phase != Phase.IDLE:
		visual.show_line(hand.global_position, _hook_position)
#endregion


#region Floor contact
func _get_floor_contact() -> KinematicCollision3D:
	if not _player.is_on_floor():
		return null
	var snap_length: float = maxf(_player.floor_snap_length, _player.safe_margin)
	# Match Godot's floor snap, including recovery contacts at edges
	if _player.test_move(_player.global_transform, -_player.up_direction * snap_length, _floor_contact, _player.safe_margin, true, 4):
		return _floor_contact
	return null


func _has_bar_floor_contact(collision: KinematicCollision3D, bar: GrappleBar) -> bool:
	if collision == null:
		return false
	for index: int in collision.get_collision_count():
		if collision.get_collider(index) == bar and collision.get_angle(index, _player.up_direction) <= _player.floor_max_angle:
			return true
	return false
#endregion
