extends ProjectTest

## Exercises grapple selection, input and collision outcomes with the normal player scene

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const BAR_SCENE: PackedScene = preload("uid://dtfr7m08cgo0y") # grapple_bar.tscn
const DASH: SkillDefinition = preload("uid://dq338q84ai7to") # dash.tres
const START_POSITION: Vector3 = Vector3(0.0, 0.06, 0.0)
const CAMERA_POSITION: Vector3 = Vector3(0.0, 2.15, 4.0)
const UNPOINTED_VIEW: Vector3 = Vector3(0.0, 3.0, -4.0)
const FADE_PROGRESS_TIME: float = 0.75
const FADE_BEFORE_END: float = 2.7
const FADE_AFTER_END: float = 0.45

var _world: SubViewport
var _player: PlayerEntity
var _camera: Camera3D
var _controller: GrappleController
var _movement: PlayerMovementComponent
var _skills: SkillsController
var _prompt: Sprite3D
var _rope: MeshInstance3D
var _landed: Array[GrappleBar] = []


func run_tests() -> void:
	_build_world()
	var near_bar: GrappleBar = _add_bar(Vector3(1.8, 1.65, -2.9))
	var far_bar: GrappleBar = _add_bar(Vector3(0.0, 2.2, -14.0))
	_look_at(far_bar.global_position)
	await _wait_ticks(6)
	var prompt_viewport: SubViewport = _controller.visual.get_node(^"%PromptViewport")
	assert(
		_prompt.texture == prompt_viewport.get_texture() and _prompt.texture.get_size() == Vector2(prompt_viewport.size),
		"Grapple sprite is missing its viewport texture in " + name,
	)
	var badge: Panel = _controller.visual.get_node(^"%Badge")
	var icon: PromptIcon = badge.get_node(^"%PromptIcon")
	assert(
		icon.is_visible_in_tree() and icon.texture != null and icon.size.x > 0.0 and icon.size.y > 0.0,
		"Default grapple glyph has no visible layout in " + name,
	)
	assert(
		_prompt.visible and _prompt.modulate.r < 1.0 and is_zero_approx(_prompt.global_position.x),
		"Distant aimed bar did not take priority with a disabled prompt in " + name,
	)
	await _press_interact()
	assert(not _rope.visible and not _movement.traversal_active, "Disabled prompt started a grapple in " + name)
	_look_at(far_bar.global_position + Vector3(-4.0, 4.0, 0.0))
	await _wait_ticks(4)
	assert(
		_prompt.visible and _prompt.modulate.r < 1.0 and is_equal_approx(_prompt.global_position.z, far_bar.global_position.z),
		"Off-center distant bar lost its disabled prompt in " + name,
	)
	far_bar.queue_free()
	await _test_preview_reach()
	await _test_screen_targeting()

	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(2)
	assert(
		_prompt.visible and _prompt.modulate.r == 1.0 and is_equal_approx(_prompt.global_position.x, near_bar.global_position.x),
		"Nearby prompt did not appear without aiming in " + name,
	)
	await _test_prompt_fade()
	await _test_obstructions(near_bar)
	await _test_landings(near_bar)
	await _test_movement_lock()
	await _test_knockback_interruptions()
	await _test_interruptions(near_bar)
	await _test_controller_removal()
	_world.queue_free()


#region Traversal cases
func _test_screen_targeting() -> void:
	var bar: GrappleBar = _add_bar(Vector3(-4.0, 2.15, -7.5))
	_look_at(bar.global_position + Vector3.UP * 3.2)
	await _wait_ticks(4)
	assert(
		_prompt.visible and _prompt.modulate.r == 1.0 and is_equal_approx(_prompt.global_position.z, bar.global_position.z),
		"Visible bar far from center was missed in " + name,
	)

	var other_bar: GrappleBar = _add_bar(bar.global_position + Vector3.RIGHT * 3.2)
	_look_at(bar.global_position + Vector3(1.35, 0.8, 0.0))
	await _wait_ticks(3)
	var kept_bar: bool = _prompt.visible and is_equal_approx(_prompt.global_position.x, bar.global_position.x)
	_look_at(bar.global_position + Vector3(1.95, 0.8, 0.0))
	await _wait_ticks(3)
	var switched_bar: bool = _prompt.visible and is_equal_approx(_prompt.global_position.x, other_bar.global_position.x)
	other_bar.queue_free()
	bar.queue_free()
	assert(kept_bar and switched_bar, "Highlight did not follow the closest bar on screen in " + name)


func _test_preview_reach() -> void:
	var preview_reach: float = _controller.max_reach * GrappleController.PREVIEW_REACH_MULTIPLIER
	var bar: GrappleBar = _add_bar(Vector3(0.0, 2.2, -preview_reach - 3.0))
	_look_at(bar.global_position)
	await _wait_ticks(4)
	var previewed_beyond_reach: bool = _controller._offered_bar == bar
	bar.queue_free()
	assert(not previewed_beyond_reach, "Bar beyond preview reach showed a disabled prompt in " + name)


func _test_prompt_fade() -> void:
	await _wait_ticks(12)
	_look_at(CAMERA_POSITION + Vector3.BACK)
	await _wait_ticks(2)
	await get_tree().create_timer(FADE_PROGRESS_TIME).timeout
	assert(_prompt.visible and _prompt.modulate.a > 0.0 and _prompt.modulate.a < 1.0, "Lost prompt did not fade in " + name)
	await _press_interact()
	assert(not _rope.visible, "Fading prompt started a grapple in " + name)
	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(14)
	assert(_prompt.visible and is_equal_approx(_prompt.modulate.a, 1.0), "Reselected prompt did not recover opacity in " + name)

	_look_at(CAMERA_POSITION + Vector3.BACK)
	await _wait_ticks(2)
	await get_tree().create_timer(FADE_BEFORE_END).timeout
	assert(_prompt.visible and _prompt.modulate.a > 0.0, "Prompt disappeared before three seconds in " + name)
	await get_tree().create_timer(FADE_AFTER_END).timeout
	assert(not _prompt.visible, "Prompt remained after its fade in " + name)
	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(3)


func _test_obstructions(bar: GrappleBar) -> void:
	var wall: StaticBody3D = _add_box(Vector3(1.0, 1.4, -1.6), Vector3(4.0, 2.8, 0.3))
	await _wait_ticks(2)
	assert(_controller._offered_bar == null, "Wall did not occlude a nearby bar in " + name)
	var original_mask: int = _controller.obstruction_mask
	_controller.obstruction_mask = bar.collision_layer
	await _wait_ticks(2)
	_controller.obstruction_mask = original_mask
	assert(_prompt.visible, "Grapple did not use the configured obstruction mask in " + name)
	wall.queue_free()
	await _wait_ticks(3)

	var ceiling: StaticBody3D = _add_box(bar.global_position + Vector3.UP * 0.86, Vector3(2.7, 0.18, 1.1))
	await _wait_ticks(2)
	await _press_interact()
	await _wait_ticks(20)
	assert(not _rope.visible and _landed.is_empty(), "Grapple accepted a landing with low overhead clearance in " + name)
	ceiling.queue_free()
	await _wait_ticks(3)


func _test_landings(bar: GrappleBar) -> void:
	await _press_interact()
	assert(_rope.visible, "Valid interaction did not throw the grapple in " + name)
	await _wait_for_pull()
	await get_tree().process_frame
	_send_key(KEY_SPACE, true)
	await _press_dash()
	_send_key(KEY_SPACE, false)
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	assert(_movement.traversal_active and not dash.is_dashing(), "Locomotion skill took control during pull in " + name)
	await _wait_for_landing(bar, 1)
	await _test_occupied_bar(bar)
	await _test_jump_targeting(bar)

	_reset_position(Vector3(bar.position.x, START_POSITION.y, bar.position.z))
	_look_at(bar.global_position)
	await _movement.landed
	await _wait_ticks(2)
	assert(_prompt.visible, "Takeoff bar did not become available after landing elsewhere in " + name)
	# Interact can be rebound to analog input
	var binding: InputEventJoypadMotion = _create_trigger(1.0)
	binding.device = -1
	InputMap.action_add_event(InputActions.INTERACT, binding)
	await get_tree().process_frame
	_send_trigger(0.8)
	await _wait_for_landing(bar, 2)
	await get_tree().process_frame
	_send_trigger(1.0)
	await _wait_ticks(4)
	assert(not _rope.visible, "An already held trigger repeated the grapple in " + name)
	await get_tree().process_frame
	_send_trigger(0.0)
	InputMap.action_erase_event(InputActions.INTERACT, binding)


func _test_occupied_bar(bar: GrappleBar) -> void:
	_look_at(bar.global_position)
	await _wait_ticks(4)
	assert(_player.is_on_floor() and not _prompt.visible, "Aimed bar still offered a prompt while supporting player in " + name)
	await _press_interact()
	assert(not _rope.visible and not _movement.traversal_active, "Player could grapple to their own floor in " + name)

	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(2)
	assert(not _prompt.visible, "Nearby selection offered bar supporting player in " + name)

	var next_bar: GrappleBar = _add_bar(bar.global_position + Vector3(-3.1, 0.45, -1.0))
	_look_at(next_bar.global_position)
	await _wait_ticks(3)
	assert(
		_prompt.visible and _prompt.modulate.r == 1.0 and is_equal_approx(_prompt.global_position.x, next_bar.global_position.x),
		"Standing on a bar blocked an offer from another bar in " + name,
	)
	next_bar.queue_free()


func _test_jump_targeting(bar: GrappleBar) -> void:
	var next_bar: GrappleBar = _add_bar(bar.global_position + Vector3.FORWARD * 5.0)
	var camera_position: Vector3 = bar.global_position + Vector3(0.0, 0.28, 3.0)
	_camera.look_at_from_position(camera_position, next_bar.global_position + Vector3.UP * 0.22)
	await _wait_ticks(3)
	var acquired_with_assist: bool = _prompt.visible and is_equal_approx(_prompt.global_position.z, next_bar.global_position.z)
	await get_tree().process_frame
	_send_key(KEY_SPACE, true)
	await _wait_ticks(3)
	_send_key(KEY_SPACE, false)
	var selected_next_bar: bool = (
		_prompt.visible and _prompt.modulate.r == 1.0 and is_equal_approx(_prompt.global_position.z, next_bar.global_position.z)
	)
	var was_airborne: bool = not _player.is_on_floor()
	var kept_next_bar: bool = true
	for aim_height: float in [0.22, 0.0, 0.22, 0.0]:
		_camera.look_at_from_position(camera_position, next_bar.global_position + Vector3.UP * aim_height)
		await _wait_ticks(2)
		kept_next_bar = kept_next_bar and _prompt.visible and is_equal_approx(_prompt.global_position.z, next_bar.global_position.z)
	_camera.look_at(bar.global_position)
	await _wait_ticks(2)
	var offered_departure_bar: bool = _prompt.visible and is_equal_approx(_prompt.global_position.z, bar.global_position.z)
	_camera.look_at(next_bar.global_position)
	await _wait_ticks(2)
	var wall: StaticBody3D = _add_box(bar.global_position + Vector3(0.0, 0.2, -2.0), Vector3(1.6, 1.0, 0.2))
	await _wait_ticks(3)
	var selected_through_wall: bool = _controller._offered_bar == next_bar
	wall.queue_free()
	next_bar.queue_free()
	var nearby_bar: GrappleBar = _add_bar(bar.global_position + Vector3(-2.7, 0.55, -0.5))
	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(3)
	var selected_by_proximity: bool = _prompt.visible and is_equal_approx(_prompt.global_position.x, nearby_bar.global_position.x)
	nearby_bar.queue_free()
	assert(acquired_with_assist, "Grapple required a direct beam hit while standing on a bar in " + name)
	assert(was_airborne and selected_next_bar, "Bar below player intercepted aim at next bar during jump in " + name)
	assert(kept_next_bar, "Grapple prompt switched bars when aim moved between beam and target volume in " + name)
	assert(not selected_through_wall, "Grapple aim reached next bar through a wall in " + name)
	assert(not offered_departure_bar, "Grapple immediately offered the takeoff bar again in " + name)
	assert(selected_by_proximity, "Jumping blocked nearby targeting without direct aim in " + name)


func _test_movement_lock() -> void:
	_reset_position(START_POSITION)
	_look_at(UNPOINTED_VIEW)
	await _wait_ticks(4)
	await _press_interact()
	assert(_rope.visible and not _movement.traversal_active, "Movement lock test did not start casting in " + name)
	_movement.disable_movement(INF)
	assert(not _rope.visible, "Movement lock did not interrupt the cast in " + name)
	await _wait_ticks(2)
	assert(not _prompt.visible, "Movement lock offered a new grapple in " + name)
	_movement.enable_movement()

	await _wait_ticks(3)
	await _press_interact()
	await _wait_for_pull()
	var launch_velocity: Vector3 = Vector3.UP * 10.0
	_player.velocity = launch_velocity
	_movement.disable_movement(INF)
	assert(
		not _movement.traversal_active and not _rope.visible and _player.velocity == launch_velocity,
		"Movement lock lost the replacement velocity in " + name,
	)
	_movement.enable_movement()


func _test_knockback_interruptions() -> void:
	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	assert(_rope.visible and not _movement.traversal_active, "Knockback fixture did not start casting in " + name)
	_movement.apply_knockback(Vector3.LEFT * 8.0)
	assert(not _rope.visible and not _prompt.visible, "Knockback left grapple casting in " + name)
	_movement.clear_knockback()

	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	_movement.apply_knockback(Vector3.LEFT * 8.0)
	assert(not _movement.traversal_active and not _rope.visible, "Knockback did not release grapple pull in " + name)
	await _player.motion_resolved
	assert(is_equal_approx(_player.velocity.x, -8.0), "Grapple overrode knockback velocity in " + name)
	_movement.clear_knockback()

	_reset_position(START_POSITION)
	var dash: PlayerDashSkill = _skills.get_skill(DASH)
	var cooldowns: Array[float] = []
	var record_cooldown: Callable = cooldowns.append
	dash.get_cooldown().started.connect(record_cooldown)
	await _press_dash()
	assert(dash.is_dashing() and cooldowns == [dash.dash_cooldown], "Knockback fixture did not start a dash in " + name)
	_movement.apply_knockback(Vector3.LEFT * 8.0)
	assert(not dash.is_dashing(), "Knockback left dash active in " + name)
	await _player.motion_resolved
	assert(is_equal_approx(_player.velocity.x, -8.0), "Dash overrode knockback velocity in " + name)
	await _wait_ticks(18)
	assert(_movement.allows_movement_input(), "Interrupted dash retained movement lock in " + name)
	await _press_dash()
	assert(not dash.is_dashing() and cooldowns.size() == 1, "Knockback reset dash cooldown in " + name)
	await dash.get_cooldown().finished
	dash.get_cooldown().started.disconnect(record_cooldown)


func _test_interruptions(bar: GrappleBar) -> void:
	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	var push: Vector3 = Vector3.LEFT * 3.0
	_movement.add_push_velocity(push)
	await _wait_ticks(1)
	assert(
		not _movement.traversal_active and not _rope.visible and absf(_player.get_real_velocity().x - push.x) < 0.01,
		"External push did not interrupt and replace pull velocity in " + name,
	)

	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	PossessionManager.set_controlled_player(null)
	assert(
		_player.state == PlayerEntity.PlayerState.ACTIVE and not _movement.traversal_active and not _rope.visible,
		"Control handoff did not interrupt active grapple in " + name,
	)
	PossessionManager.set_controlled_player(_player)

	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	_player.set_state(PlayerEntity.PlayerState.IN_VEHICLE)
	assert(not _movement.traversal_active and not _rope.visible and not _prompt.visible, "Loss of control did not clear traversal in " + name)
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)
	_reset_position(START_POSITION)
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	bar.queue_free()
	await _wait_ticks(3)
	assert(not _movement.traversal_active and not _rope.visible and _landed.size() == 2, "Removed bar left grapple traversal active in " + name)
	var replacement: GrappleBar = _add_bar(Vector3(1.8, 1.65, -2.9))
	await _wait_ticks(3)
	assert(_prompt.visible, "Grapple did not recover targeting after a bar was removed in " + name)
	replacement.queue_free()
	await _wait_ticks(3)
	assert(_controller._offered_bar == null, "Removed bar remained selectable in " + name)


func _test_controller_removal() -> void:
	_reset_position(START_POSITION)
	_add_bar(Vector3(1.8, 1.65, -2.9))
	await _wait_ticks(4)
	await _press_interact()
	await _wait_for_pull()
	_controller.queue_free()
	await _wait_ticks(3)
	assert(
		not is_instance_valid(_controller) and _movement.allows_movement_input() and not _rope.visible,
		"Removing the controller left movement locked in " + name,
	)

	_reset_position(Vector3.UP * 2.0)
	await _wait_ticks(3)
	assert(_player.global_position.y < 2.0, "Player physics stopped after the grapple controller was removed in " + name)


func _wait_for_pull() -> void:
	for tick: int in range(45):
		if _movement.traversal_active:
			return
		await get_tree().physics_frame
	assert(false, "Hook never started pulling in " + name)


func _wait_for_landing(bar: GrappleBar, expected: int) -> void:
	for tick: int in range(100):
		if _landed.size() == expected:
			break
		await get_tree().physics_frame
	assert(_landed.size() == expected and _landed.back() == bar and _player.is_on_floor(), "Grapple did not land on the intended bar in " + name)
	assert(_movement.allows_movement_input() and not _rope.visible, "Grapple did not restore movement and clear its line in " + name)
#endregion


#region Fixture and input
func _build_world() -> void:
	_world = SubViewport.new()
	_world.size = Vector2i(960, 540)
	_world.own_world_3d = true
	add_child(_world)
	_add_box(Vector3(0.0, -0.25, -7.0), Vector3(32.0, 0.5, 32.0))

	_player = PLAYER_SCENE.instantiate()
	_player.position = START_POSITION
	_skills = _player.get_node(^"%SkillsController")
	_skills.startup_skills = [DASH]
	_controller = _player.get_node(^"%GrappleController")
	_controller.landed_on_bar.connect(_landed.append)
	_world.add_child(_player)
	_player.set_state(PlayerEntity.PlayerState.ACTIVE)

	var spring_arm: SpringArm3D = _player.get_node(^"CamRoot/SpringArm3D")
	spring_arm.process_mode = Node.PROCESS_MODE_DISABLED
	_camera = _player.get_node(^"%Camera3D")
	_camera.top_level = true
	_camera.fov = 70.0
	_movement = _player.get_node(^"%MovementComponent")
	_prompt = _controller.visual.get_node(^"%Prompt")
	_rope = _controller.visual.get_node(^"%Rope")


func _add_bar(at: Vector3) -> GrappleBar:
	var bar: GrappleBar = BAR_SCENE.instantiate()
	bar.position = at
	_world.add_child(bar)
	return bar


func _add_box(at: Vector3, dimensions: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collider: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	body.position = at
	shape.size = dimensions
	collider.shape = shape
	body.add_child(collider)
	_world.add_child(body)
	return body


func _look_at(point: Vector3) -> void:
	_camera.look_at_from_position(CAMERA_POSITION, point)


func _reset_position(at: Vector3) -> void:
	_player.global_position = at
	_player.velocity = Vector3.ZERO


func _press_interact() -> void:
	await get_tree().process_frame
	_send_interact(true)
	await _wait_ticks(3)
	await get_tree().process_frame
	_send_interact(false)


func _send_interact(pressed: bool) -> void:
	_send_key(KEY_E, pressed)


func _press_dash() -> void:
	await get_tree().process_frame
	_send_key(KEY_CTRL, true)
	await _wait_ticks(2)
	_send_key(KEY_CTRL, false)


func _send_key(key: Key, pressed: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	_send_input(event)


func _send_trigger(strength: float) -> void:
	_send_input(_create_trigger(strength))


## Left trigger guards by default and would consume press
func _create_trigger(strength: float) -> InputEventJoypadMotion:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_TRIGGER_RIGHT
	event.axis_value = strength
	return event


func _send_input(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	_world.push_input(event, true)


func _wait_ticks(count: int) -> void:
	for tick: int in range(count):
		await get_tree().physics_frame
#endregion
