extends ProjectTest

## Exercises action rules, layers and signals of AnimationController through authored entities

const PLAYER: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const ENEMY: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BARBARIAN: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const STEP: float = 1.0 / 60.0
## Covers fade-out of every layer
const SETTLE_STEPS: int = 30
## Longer than any single action
const MAX_ACTION_STEPS: int = 300

var _entity: AggressiveEntity
var _tree: AnimationTree
var _animation: AnimationController
var _finished: Array[AnimKeys.Action] = []
var _interrupted: Array[AnimKeys.Action] = []


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false

	_add_entity(PLAYER.instantiate())
	_test_rules()
	_test_airborne_rules()
	_test_leaving_ground_interrupts()
	_test_timed_action_repeats()
	_test_held_action()
	_test_dodge_interrupts_in_order()
	_test_coyote_jump()
	_test_death_rejects_actions()
	_test_respawn_rules()
	_entity.free()

	var player: PlayerEntity = PLAYER.instantiate()
	_move_melee_to_upper_body(player.get_node(^"%AnimationController"))
	_add_entity(player)
	_test_upper_body_while_moving()
	_entity.free()

	var enemy: HumanoidEnemy = ENEMY.instantiate()
	enemy.definition = BARBARIAN
	_add_entity(enemy)
	_animation.set_airborne(true)
	assert(not _animation.request_action(AnimKeys.Action.MELEE), "Enemy without airborne state attacked in air in " + name)
	_entity.free()

	get_tree().paused = was_paused
	print("Animation controller test completed")


#region Rules
func _test_rules() -> void:
	_expect(AnimKeys.Action.UNDEFINED, [AnimKeys.Action.BLOCK_ATTACK, AnimKeys.Action.BLOCK_HIT], [AnimKeys.Action.MELEE])
	_expect(AnimKeys.Action.UNDEFINED, [], [AnimKeys.Action.MAGIC, AnimKeys.Action.HIT])
	_expect(
		AnimKeys.Action.MELEE,
		[AnimKeys.Action.MELEE, AnimKeys.Action.MAGIC, AnimKeys.Action.GUARD, AnimKeys.Action.BLOCK_ATTACK],
		[AnimKeys.Action.HIT, AnimKeys.Action.DODGE],
	)
	_expect(AnimKeys.Action.MAGIC, [AnimKeys.Action.MELEE, AnimKeys.Action.GUARD], [AnimKeys.Action.HIT, AnimKeys.Action.DODGE])
	_expect(
		AnimKeys.Action.GUARD,
		[AnimKeys.Action.MELEE, AnimKeys.Action.MAGIC, AnimKeys.Action.GUARD],
		[AnimKeys.Action.BLOCK_ATTACK, AnimKeys.Action.BLOCK_HIT],
	)
	_expect(AnimKeys.Action.DODGE, [AnimKeys.Action.MELEE, AnimKeys.Action.GUARD], [AnimKeys.Action.DODGE])
	_expect(AnimKeys.Action.HIT, [AnimKeys.Action.HIT], [AnimKeys.Action.MELEE])


func _test_airborne_rules() -> void:
	_animation.set_airborne(true)
	_expect(AnimKeys.Action.UNDEFINED, [AnimKeys.Action.MAGIC, AnimKeys.Action.GUARD], [AnimKeys.Action.MELEE])
	_animation.set_airborne(false)


func _test_leaving_ground_interrupts() -> void:
	assert(_animation.request_action(AnimKeys.Action.MELEE), "Melee refused on ground in " + name)
	_animation.set_airborne(true)
	assert(_interrupted == [AnimKeys.Action.MELEE], "Leaving ground kept melee in " + name)
	_animation.set_airborne(false)
	_stop_all()

	assert(_animation.request_action(AnimKeys.Action.GUARD) and _animation.request_action(AnimKeys.Action.BLOCK_ATTACK), "Setup refused in " + name)
	_animation.set_airborne(true)
	assert(_interrupted == [AnimKeys.Action.BLOCK_ATTACK], "Leaving ground did not interrupt only block attack in " + name)
	_animation.set_airborne(false)
	_stop_all()

	assert(_animation.request_action(AnimKeys.Action.MAGIC), "Magic refused on ground in " + name)
	_animation.set_airborne(true)
	assert(_animation.is_action_running(AnimKeys.Action.MAGIC) and _interrupted.is_empty(), "Leaving ground interrupted magic in " + name)
	_animation.set_airborne(false)
	_stop_all()


func _test_respawn_rules() -> void:
	_animation.set_dead(true)
	_advance(2)
	_animation.set_dead(false)
	_expect(AnimKeys.Action.UNDEFINED, [AnimKeys.Action.MELEE, AnimKeys.Action.GUARD], [AnimKeys.Action.MAGIC])


func _test_death_rejects_actions() -> void:
	assert(_animation.request_action(AnimKeys.Action.GUARD), "Guard rejected before death in " + name)
	_animation.set_dead(true)
	assert(_interrupted == [AnimKeys.Action.GUARD], "Death kept held guard in " + name)
	_expect(
		AnimKeys.Action.UNDEFINED,
		[AnimKeys.Action.MELEE, AnimKeys.Action.MAGIC, AnimKeys.Action.HIT, AnimKeys.Action.DODGE, AnimKeys.Action.GUARD],
		[],
	)
	_animation.set_dead(false)


func _expect(running: AnimKeys.Action, refused: Array[AnimKeys.Action], accepted: Array[AnimKeys.Action]) -> void:
	if running != AnimKeys.Action.UNDEFINED:
		assert(_animation.request_action(running), "Could not start %s in %s" % [AnimKeys.Action.find_key(running), name])
	_advance(2)
	for action: AnimKeys.Action in refused:
		assert(
			not _animation.request_action(action),
			"%s accepted during %s in %s" % [AnimKeys.Action.find_key(action), AnimKeys.Action.find_key(running), name],
		)
	for action: AnimKeys.Action in accepted:
		assert(
			_animation.request_action(action),
			"%s refused during %s in %s" % [AnimKeys.Action.find_key(action), AnimKeys.Action.find_key(running), name],
		)
	_stop_all()
#endregion


#region Playback and signals
func _test_timed_action_repeats() -> void:
	for attempt: int in 3:
		assert(_animation.request_action(AnimKeys.Action.MELEE, 0.5, &"stab"), "Timed action refused on attempt %d in %s" % [attempt + 1, name])
		_advance(27)
		assert(_finished.is_empty(), "Timed action ended early on attempt %d in %s" % [attempt + 1, name])
		_advance(6)
		assert(_finished == [AnimKeys.Action.MELEE], "Timed action did not finish once on attempt %d in %s" % [attempt + 1, name])
		assert(not _animation.is_action_running(AnimKeys.Action.MELEE), "Finished action still runs in " + name)
		_stop_all()


func _test_held_action() -> void:
	assert(_animation.request_action(AnimKeys.Action.GUARD), "Guard refused in " + name)
	_advance(300)
	assert(_animation.is_action_running(AnimKeys.Action.GUARD) and _finished.is_empty(), "Held action ended by itself in " + name)
	_animation.abort_action(AnimKeys.Action.GUARD)
	assert(_interrupted == [AnimKeys.Action.GUARD] and _finished.is_empty(), "Abort did not report one interruption in " + name)
	assert(_animation.request_action(AnimKeys.Action.GUARD), "Guard refused right after release in " + name)
	_advance(60)
	assert(_is_layer_active(AnimationActionDefinition.Layer.UPPER_BODY), "Same-frame restart lost guard pose in " + name)
	_stop_all()


func _test_dodge_interrupts_in_order() -> void:
	assert(_animation.request_action(AnimKeys.Action.GUARD) and _animation.request_action(AnimKeys.Action.BLOCK_ATTACK), "Setup refused in " + name)
	_advance(5)
	var dodge_seen: Array[bool] = []
	var record_dodge: Callable = func(_action: AnimKeys.Action) -> void:
		dodge_seen.append(_animation.is_action_running(AnimKeys.Action.DODGE))
	_animation.action_interrupted.connect(record_dodge)
	assert(_animation.request_action(AnimKeys.Action.DODGE, 0.3, &"dodge_left"), "Dodge refused during block attack in " + name)
	_animation.action_interrupted.disconnect(record_dodge)
	assert(_interrupted == [AnimKeys.Action.GUARD, AnimKeys.Action.BLOCK_ATTACK], "Dodge interrupted in wrong order in " + name)
	assert(dodge_seen == [true, true], "Interruption reported before dodge started in " + name)
	_stop_all()


func _test_coyote_jump() -> void:
	_animation.set_airborne(true)
	_advance(2)
	assert(_animation.request_action(AnimKeys.Action.MELEE), "Airborne melee refused in " + name)
	_advance(2)
	var playback: AnimationNodeStateMachinePlayback = _tree.get(AnimParams.action_playback(AnimationActionDefinition.Layer.FULL_BODY, &"combat"))
	assert(playback.get_current_node() == &"jump_chop", "Airborne melee played ground state in " + name)
	_animation.jump()
	assert(_interrupted == [AnimKeys.Action.MELEE], "Jump in air kept earlier melee in " + name)
	_animation.set_airborne(false)
	_stop_all()
#endregion


#region Upper body while moving
func _move_melee_to_upper_body(animation: AnimationController) -> void:
	animation.profile = animation.profile.duplicate()
	var actions: Array[AnimationActionDefinition] = animation.profile.actions.duplicate()
	for index: int in actions.size():
		if actions[index].id == AnimKeys.Action.MELEE:
			actions[index] = actions[index].duplicate()
			actions[index].upper_body_while_moving = true
	animation.profile.actions = actions


func _test_upper_body_while_moving() -> void:
	var attack_component: AttackComponent = _entity.get_node(^"%AttackComponent")
	var melee: MeleeCombatController = _entity.get_node(^"%MeleeCombatController")
	assert(melee.try_attack(), "Standing melee refused in " + name)
	_advance(5)
	assert(_is_layer_active(AnimationActionDefinition.Layer.FULL_BODY), "Standing melee left full body in " + name)
	_stop_all()

	attack_component.reset_cooldown()
	_animation.set_movement(Vector2(0.0, 1.0))
	assert(melee.try_attack(), "Moving melee refused in " + name)
	assert(not _animation.request_action(AnimKeys.Action.MAGIC), "Cast shared body with moving melee in " + name)
	var contact_opened: bool = false
	for _step: int in MAX_ACTION_STEPS:
		if not _animation.is_action_running(AnimKeys.Action.MELEE):
			break
		_advance(1)
		contact_opened = contact_opened or _entity.hitbox.attack != null
		assert(not _is_layer_active(AnimationActionDefinition.Layer.FULL_BODY), "Moving melee stopped legs in " + name)
	assert(not _animation.is_action_running(AnimKeys.Action.MELEE), "Moving melee never finished in " + name)
	assert(contact_opened and _entity.hitbox.attack == null, "Moving melee missed its contact window in " + name)

	attack_component.reset_cooldown()
	_interrupted.clear()
	assert(melee.try_attack(), "Repeated moving melee refused in " + name)
	_advance(5)
	assert(_animation.request_action(AnimKeys.Action.DODGE, 0.3, &"dodge_forward"), "Dodge refused during moving melee in " + name)
	assert(_interrupted == [AnimKeys.Action.MELEE], "Dodge kept moving melee in " + name)
	_advance(5)
	assert(not _is_layer_active(AnimationActionDefinition.Layer.UPPER_BODY), "Dodge left upper body playing in " + name)
	_stop_all()
#endregion


#region Fixture
## Tree advances only by hand, so results do not depend on frame rate
func _add_entity(entity: AggressiveEntity) -> void:
	_entity = entity
	_tree = entity.get_node(^"%AnimationTree")
	_animation = entity.get_node(^"%AnimationController")
	_animation.action_finished.connect(_finished.append)
	_animation.action_interrupted.connect(_interrupted.append)
	add_child(entity)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_advance(5)


func _advance(steps: int) -> void:
	for _step: int in steps:
		_tree.advance(STEP)


func _stop_all() -> void:
	for action: AnimKeys.Action in AnimKeys.Action.values():
		_animation.abort_action(action)
	_advance(SETTLE_STEPS)
	_finished.clear()
	_interrupted.clear()


func _is_layer_active(layer: AnimationActionDefinition.Layer) -> bool:
	return _tree.get(StringName("parameters/%s/active" % AnimParams.LAYER_NAMES[layer]))
#endregion
