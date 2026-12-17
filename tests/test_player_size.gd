extends ProjectTest

## Verifies player size always lands on base scale * active factor, even when changed mid-growth

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const GIGANTIFY: StatusEffect = preload("uid://bfr78paglfbvw") # gigantify.tres
const SHRINK: StatusEffect = preload("uid://b86rvjt6lasya") # shrink.tres
const JUMP_UP: StatusEffect = preload("uid://c83km0rbkiout") # jump_up.tres
const SPEED_UP: StatusEffect = preload("uid://62y38laatth2") # speed_up.tres
const MID_GROWTH: float = 0.3
const SPAWN_POSITION: Vector3 = Vector3(0.0, 400.0, 0.0)

var _player: PlayerEntity
var _movement: PlayerMovementComponent


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	_player = PLAYER_SCENE.instantiate()
	_player.position = SPAWN_POSITION
	add_child(_player)
	_movement = _player.get_node(^"%PlayerMovementComponent")
	var base_scale: Vector3 = _player.scale
	var base_speed: float = _movement.get_speed()

	await _test_removal_mid_growth(base_scale, base_speed)
	await _test_resize_blinks_overlay(base_scale)
	await _test_shrink_replaces_gigantify(base_scale, base_speed)
	await _test_spawn_snap_starts_no_tween()
	await _test_spawn_revert_restores_base()

	_player.free()
	get_tree().paused = was_paused
	print("Player size test completed.")


func _test_removal_mid_growth(base_scale: Vector3, base_speed: float) -> void:
	_apply(GIGANTIFY)
	await _wait(MID_GROWTH)
	assert(_player.scale.x > base_scale.x, "Gigantify did not start growing in " + name)

	_player.status_manager.remove_status(_find(GIGANTIFY))
	await _wait(BodySizeController.RESIZE_DURATION + 0.1)
	assert(_player.scale.is_equal_approx(base_scale), "Removal mid-growth left scale %s in %s" % [_player.scale, name])
	assert(is_equal_approx(_movement.get_speed(), base_speed), "Removal did not restore speed in " + name)


func _test_resize_blinks_overlay(base_scale: Vector3) -> void:
	var feedback: EntityDamageFeedback = _player.get_node(^"%EntityDamageFeedback")
	var blink_window: float = BodySizeController.RESIZE_DURATION + EntityDamageFeedback.SIZE_BLINK_LINGER
	_apply(GIGANTIFY)
	await get_tree().physics_frame
	var blink: Color = feedback._material.albedo_color
	assert(blink.is_equal_approx(Color(EntityDamageFeedback.SIZE_BLINK_COLOR, blink.a)), "Size change did not blink yellow in " + name)
	await _wait(blink_window - 0.2)
	assert(feedback._tween.is_running(), "Size blink stopped before linger ended in " + name)

	_player.status_manager.remove_status(_find(GIGANTIFY))
	await _wait(blink_window + EntityDamageFeedback.SIZE_BLINK_HALF_PERIOD * 2.0 + 0.1)
	assert(not feedback._tween.is_running(), "Size blink never ended in " + name)
	assert(is_zero_approx(feedback._material.albedo_color.a), "Size blink did not end transparent in " + name)
	assert(_player.scale.is_equal_approx(base_scale), "Blink test left scale %s in %s" % [_player.scale, name])


func _test_shrink_replaces_gigantify(base_scale: Vector3, base_speed: float) -> void:
	_apply(JUMP_UP)
	_apply(SPEED_UP)
	_apply(GIGANTIFY)
	await _wait(MID_GROWTH)
	_apply(SHRINK)
	await _wait(BodySizeController.RESIZE_DURATION + 0.1)

	assert(_find(SHRINK) != null and _find(GIGANTIFY) == null, "Shrink only refreshed gigantify in " + name)
	var shrink_scale: float = _multiplier(SHRINK, StatModifier.Stat.BODY_SCALE)
	assert(_player.scale.is_equal_approx(base_scale * shrink_scale), "Shrink over gigantify left scale %s in %s" % [_player.scale, name])
	var boosted_speed: float = (base_speed + _flat_bonus(SPEED_UP, StatModifier.Stat.MOVE_SPEED)) * _multiplier(SHRINK, StatModifier.Stat.MOVE_SPEED)
	assert(is_equal_approx(_movement.get_speed(), boosted_speed), "Replacement mixed speed multipliers in " + name)
	_check_boost_trail_settings()

	_player.status_manager.remove_status(_find(SHRINK))
	_player.status_manager.remove_status(_find(SPEED_UP))
	_player.status_manager.remove_status(_find(JUMP_UP))
	await _wait(BodySizeController.RESIZE_DURATION + 0.1)
	assert(_player.scale.is_equal_approx(base_scale), "Removing shrink left scale %s in %s" % [_player.scale, name])
	assert(is_equal_approx(_movement.get_speed(), base_speed), "Removing statuses did not restore speed in " + name)


func _test_spawn_snap_starts_no_tween() -> void:
	var body: CharacterBody3D = _spawn_sized_body()
	var spawn_scale: Vector3 = Vector3.ONE * _multiplier(GIGANTIFY, StatModifier.Stat.BODY_SCALE)
	assert(body.scale.is_equal_approx(spawn_scale), "Startup size status did not snap on spawn in " + name)

	await get_tree().process_frame
	# Running resize tween would overwrite this marker on its next physics steps
	var marker_scale: Vector3 = spawn_scale * 2.0
	body.scale = marker_scale
	await _wait(MID_GROWTH)
	assert(body.scale.is_equal_approx(marker_scale), "Spawn snap started redundant resize tween in " + name)
	body.free()


## Startup status cleared after snap but before deferred stat notification, value ends where notification started
func _test_spawn_revert_restores_base() -> void:
	var body: CharacterBody3D = _spawn_sized_body()
	var manager: StatusManager = body.get_node(^"StatusManager")
	manager.clear_temporary_statuses()
	await _wait(BodySizeController.RESIZE_DURATION + 0.1)
	assert(body.scale.is_equal_approx(Vector3.ONE), "Spawn-frame revert left snapped scale %s in %s" % [body.scale, name])
	body.free()


## Size controller ready before startup statuses, like player scene, so deferred stat notification lands after spawn snap
func _spawn_sized_body() -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	var stats: StatsComponent = StatsComponent.new()
	var size: BodySizeController = BodySizeController.new()
	var manager: StatusManager = StatusManager.new()
	manager.name = &"StatusManager"
	size.body = body
	size.stats = stats
	manager.stats = stats
	manager.initial_statuses = [GIGANTIFY]
	body.add_child(stats)
	body.add_child(size)
	body.add_child(manager)
	add_child(body)
	return body


func _check_boost_trail_settings() -> void:
	var trail_count: int = 0
	for child: Node in _player.get_children():
		if child is GPUParticles3D:
			trail_count += 1
			assert(child.emitting and not child.local_coords, "Boost particles stopped trailing in world space in " + name)
			var process_material: ParticleProcessMaterial = child.process_material
			assert(process_material.particle_flag_inherit_emitter_scale, "Boost particles ignore emitter scale in " + name)
			var quad: QuadMesh = child.draw_pass_1
			var draw_material: StandardMaterial3D = quad.material
			assert(draw_material.billboard_keep_scale, "Boost billboards discard particle scale in " + name)
	assert(trail_count == 2, "Expected jump and speed boost trails in " + name)


func _apply(effect: StatusEffect) -> void:
	_player.status_manager.apply_status(StatusSpec.new(effect))


func _find(effect: StatusEffect) -> ActiveStatusEffect:
	for active: ActiveStatusEffect in _player.status_manager.get_active_statuses():
		if active.effect == effect:
			return active
	return null


func _multiplier(effect: StatusEffect, stat: StatModifier.Stat) -> float:
	for modifier: StatModifier in effect.modifiers:
		if modifier.stat == stat and modifier.operation == StatModifier.Operation.MULTIPLY:
			return modifier.value
	return 1.0


func _flat_bonus(effect: StatusEffect, stat: StatModifier.Stat) -> float:
	for modifier: StatModifier in effect.modifiers:
		if modifier.stat == stat and modifier.operation == StatModifier.Operation.ADD:
			return modifier.value
	return 0.0


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, false).timeout
