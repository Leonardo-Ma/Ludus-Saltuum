class_name AnimationController
extends Node

## Plays editor-authored AnimationTree through its declared profile [br]
## Fed by AnimationBridge nodes

signal action_finished(action_id: StringName)
signal action_interrupted(action_id: StringName)
signal action_cue_reached(action_id: StringName)

const GUARD_BLEND_DURATION: float = 0.05

@export var profile: AnimationProfile

var _is_dead: bool = false
var _is_airborne: bool = false
var _stance: StringName
var _move_direction: Vector2 = Vector2.ZERO
var _locomotion_speed: float = 1.0
var _playback: AnimationNodeStateMachinePlayback
var _player: AnimationPlayer
var _definitions: Dictionary[StringName, AnimationActionDefinition] = { }
var _running: Dictionary[AnimationActionDefinition.Layer, StringName] = { }
var _combo_index: Dictionary[StringName, int] = { }
var _finished_at: Dictionary[StringName, float] = { }
var _guard_blend: Tween

@onready var _tree: AnimationTree = %AnimationTree


func _ready() -> void:
	assert(profile, "AnimationProfile missing in " + name)
	_player = _tree.get_node(_tree.anim_player)
	profile.validate(name)
	_validate_graph()

	var observed_layers: Array[AnimationActionDefinition.Layer] = []
	for definition: AnimationActionDefinition in profile.actions:
		_definitions[definition.id] = definition
		if observed_layers.has(definition.layer):
			continue
		var observer: AnimationNodeObserverOneShot = AnimationNodeObserverOneShot.new()
		_tree.set(AnimParams.layer_observer(definition.layer), observer)
		observer.finished.connect(_on_layer_finished.bind(definition.layer))
		observed_layers.append(definition.layer)

	_playback = _tree.get(AnimParams.playback())
	assert(_playback, "Body playback missing in " + name)
	set_stance(profile.default_stance)
	_tree.active = true
	_playback.start(_stance)


func _on_layer_finished(layer: AnimationActionDefinition.Layer) -> void:
	if _running.has(layer):
		action_finished.emit(_clear_layer(layer))


#region Public API
# BUG If player uses shift + movement, strafe animation gets stuck if: shift + a/d + w then releasing w
# removed strafe left and right on animation tree movement
## Blend space position, x left (-1) to right (1), y backward (-1) to forward (1)
func set_movement(direction: Vector2) -> void:
	if direction == _move_direction:
		return
	_move_direction = direction
	_tree.set(AnimParams.blend_position(_stance), direction)


## Playback rate of moving clips, ignored by profiles without locomotion speed [br]
## Separate from set_movement, so speed changes apply while direction stays same
func set_locomotion_speed(speed_scale: float) -> void:
	if not profile.has_locomotion_speed or speed_scale == _locomotion_speed:
		return
	_locomotion_speed = speed_scale
	for stance: StringName in profile.stances:
		_tree.set(AnimParams.locomotion_speed(stance), speed_scale)


func set_stance(stance: StringName) -> void:
	assert(profile.stances.has(stance), "Stance '%s' missing in AnimationProfile of %s" % [stance, name])
	if stance == _stance:
		return
	_stance = stance
	_tree.set(AnimParams.blend_position(stance), _move_direction)
	for state: StringName in profile.stances:
		_tree.set(AnimParams.stance_condition(state), state == stance)


## Ground jump start, restarts jump state
func jump() -> void:
	assert(profile.has_air_states, "Air states missing in AnimationProfile of " + name)
	_is_airborne = true
	if _is_dead:
		return
	abort_action(AnimKeys.MELEE)
	abort_action(AnimKeys.BLOCK_ATTACK)
	_playback.start(AnimParams.JUMP)


func set_airborne(airborne: bool) -> void:
	if airborne == _is_airborne:
		return
	_is_airborne = airborne
	if not profile.has_air_states or _is_dead:
		return
	if airborne:
		abort_action(AnimKeys.MELEE)
		abort_action(AnimKeys.BLOCK_ATTACK)
	_playback.travel(AnimParams.FALL if airborne else _stance)


func set_dead(dead: bool) -> void:
	if dead == _is_dead:
		return
	_is_dead = dead
	if dead:
		for layer: AnimationActionDefinition.Layer in _running.keys():
			_stop_layer(layer)
		_combo_index.clear()
		_finished_at.clear()
		if profile.has_death:
			if not profile.death_inputs.is_empty():
				_tree.set(AnimParams.death_select(), profile.death_inputs.pick_random())
			_playback.start(AnimParams.DEAD)
		return

	_is_airborne = false
	_playback.start(AnimParams.RESPAWN if profile.has_respawn else _stance)


## Optional duration scales selected clip and its event tracks together
## Optional variant selects a named input from this action
## Hit reactions play on their own layer alongside other actions
func request_action(action_id: StringName, duration: float = 0.0, variant: StringName = &"") -> bool:
	if action_id == AnimKeys.GUARD:
		return _try_start_guard()
	var definition: AnimationActionDefinition = _definitions.get(action_id)
	assert(definition, "Action '%s' missing in AnimationProfile of %s" % [action_id, name])
	assert(variant == &"" or definition.inputs.has(variant), "Variant '%s' missing for action '%s' in %s" % [variant, action_id, name])

	var airborne_melee: bool = action_id == AnimKeys.MELEE and _is_airborne and profile.airborne_melee_input != &""
	# TODO Consider input buffering, so if you attack when about to hit ground, it triggers attack
	if _is_dead or (definition.ground_only and _is_airborne and not airborne_melee):
		return false
	if action_id == AnimKeys.MELEE and _playback.get_current_node() == AnimParams.RESPAWN:
		return false
	var guarding: bool = is_action_running(AnimKeys.GUARD)
	if (action_id == AnimKeys.MELEE or action_id == AnimKeys.MAGIC) and guarding:
		return false
	if (action_id == AnimKeys.BLOCK_ATTACK or action_id == AnimKeys.BLOCK_HIT) and not guarding:
		return false
	var previous_action: StringName = _running.get(definition.layer, &"")
	if previous_action != &"" and not definition.interrupt_active:
		return false

	if not definition.inputs.is_empty():
		if airborne_melee:
			variant = profile.airborne_melee_input
		elif variant == &"":
			variant = _pick_variant(definition)
		_tree.set(AnimParams.layer_select(definition.layer), variant)
	_set_action_speed(definition.layer, variant, duration)
	_running[definition.layer] = action_id
	_tree.set(AnimParams.layer_request(definition.layer), AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	if action_id == AnimKeys.DODGE:
		abort_action(AnimKeys.GUARD)
	if previous_action != &"":
		_finished_at[previous_action] = GameplayClock.now()
		action_interrupted.emit(previous_action)
	return true


## No action_finished emitted, used for held actions (block, bow hold)
func abort_action(action_id: StringName) -> void:
	if action_id == AnimKeys.GUARD and is_action_running(action_id):
		_stop_layer(AnimationActionDefinition.Layer.UPPER_BODY)
		return
	var definition: AnimationActionDefinition = _definitions.get(action_id)
	if definition != null and _running.get(definition.layer) == action_id:
		_stop_layer(definition.layer)


## Whether the animation profile declares this action
func has_action(action_id: StringName) -> bool:
	if action_id == AnimKeys.GUARD:
		return profile.has_guard
	return _definitions.has(action_id)


func is_action_running(action_id: StringName) -> bool:
	return _running.values().has(action_id)


## Whether body action layers are free and respawn is over
func can_start_exclusive_action() -> bool:
	return (
		not _is_dead and _playback.get_current_node() != AnimParams.RESPAWN
		and not _running.has(AnimationActionDefinition.Layer.UPPER_BODY) and not _running.has(AnimationActionDefinition.Layer.FULL_BODY)
	)


## Called by animation method keys to report gameplay cues for active actions
func notify_action_cue(action_id: StringName) -> void:
	if is_action_running(action_id):
		action_cue_reached.emit(action_id)
#endregion


# Blends to the held pose while locomotion continues underneath
func _try_start_guard() -> bool:
	assert(profile.has_guard, "Guard pose missing in " + name)
	if _is_airborne or not can_start_exclusive_action():
		return false
	_running[AnimationActionDefinition.Layer.UPPER_BODY] = AnimKeys.GUARD
	_guard_blend = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_guard_blend.tween_property(_tree, NodePath(AnimParams.GUARD_BLEND_AMOUNT), 1.0, GUARD_BLEND_DURATION)
	return true


func _set_action_speed(layer: AnimationActionDefinition.Layer, variant: StringName, duration: float) -> void:
	var root: AnimationNodeBlendTree = _tree.tree_root
	var speed_node: StringName = AnimParams.speed_name(layer)
	var speed: float = 1.0
	if duration > 0.0:
		# Timed variants use matching selector input and clip node names
		assert(root.has_node(speed_node) and root.get_node(speed_node) is AnimationNodeTimeScale, "Action TimeScale missing in " + name)
		assert(root.has_node(variant) and root.get_node(variant) is AnimationNodeAnimation, "Action clip '%s' missing in %s" % [variant, name])
		var clip: AnimationNodeAnimation = root.get_node(variant)
		assert(_player.has_animation(clip.animation), "Animation '%s' missing in %s" % [clip.animation, name])
		speed = _player.get_animation(clip.animation).length / duration
	if root.has_node(speed_node):
		_tree.set(AnimParams.layer_speed(layer), speed)


func _pick_variant(definition: AnimationActionDefinition) -> StringName:
	if definition.variant_mode == AnimationActionDefinition.VariantMode.RANDOM:
		return definition.inputs.pick_random()

	var index: int = _combo_index.get(definition.id, 0)
	if _is_combo_expired(definition):
		index = 0
	_combo_index[definition.id] = (index + 1) % definition.inputs.size()
	return definition.inputs[index]


func _is_combo_expired(definition: AnimationActionDefinition) -> bool:
	if definition.combo_window <= 0.0:
		return false
	var finished_at: float = _finished_at.get(definition.id, -INF)
	return GameplayClock.now() - finished_at > definition.combo_window


func _stop_layer(layer: AnimationActionDefinition.Layer) -> void:
	if _running[layer] == AnimKeys.GUARD:
		_guard_blend.kill()
		_tree.set(AnimParams.GUARD_BLEND_AMOUNT, 0.0)
	else:
		_tree.set(AnimParams.layer_request(layer), AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	action_interrupted.emit(_clear_layer(layer))


func _clear_layer(layer: AnimationActionDefinition.Layer) -> StringName:
	var action_id: StringName = _running[layer]
	_running.erase(layer)
	_finished_at[action_id] = GameplayClock.now()
	return action_id


func _validate_graph() -> void:
	assert(_tree.tree_root is AnimationNodeBlendTree, "BlendTree root missing in " + name)
	var root: AnimationNodeBlendTree = _tree.tree_root
	assert(root.has_node(AnimParams.BODY) and root.get_node(AnimParams.BODY) is AnimationNodeStateMachine, "Body state machine missing in " + name)
	var body: AnimationNodeStateMachine = root.get_node(AnimParams.BODY)
	for stance: StringName in profile.stances:
		assert(
			body.has_node(stance) and body.get_node(stance) is AnimationNodeBlendSpace2D,
			"Expected BlendSpace2D '%s' in %s for %s/%s" % [stance, root.resource_path, owner.name, name],
		)
		assert(
			_tree.get(AnimParams.stance_condition(stance)) is bool,
			"Condition for '%s' missing in %s for %s/%s" % [stance, root.resource_path, owner.name, name],
		)
	if profile.has_locomotion_speed:
		_validate_locomotion_speed(body)
	assert(not profile.has_air_states or (body.has_node(AnimParams.JUMP) and body.has_node(AnimParams.FALL)), "Air states missing in " + name)
	assert(not profile.has_death or body.has_node(AnimParams.DEAD), "Dead state missing in " + name)
	assert(not profile.has_respawn or body.has_node(AnimParams.RESPAWN), "Respawn state missing in " + name)
	if profile.has_guard:
		assert(root.has_node(AnimParams.GUARD_BLEND), "Guard blend missing in " + name)
		var guard_blend: AnimationNodeBlend2 = root.get_node(AnimParams.GUARD_BLEND)
		assert(guard_blend.filter_enabled, "Guard blend filter disabled in " + name)
	if not profile.death_inputs.is_empty():
		assert(body.get_node(AnimParams.DEAD) is AnimationNodeBlendTree, "Death BlendTree missing in " + name)
		var death: AnimationNodeBlendTree = body.get_node(AnimParams.DEAD)
		_validate_inputs(death, AnimParams.DEATH_SELECT, profile.death_inputs)

	var direct_layers: Array[AnimationActionDefinition.Layer] = []
	for action: AnimationActionDefinition in profile.actions:
		var layer_name: StringName = AnimParams.LAYER_NAMES[action.layer]
		assert(root.has_node(layer_name) and root.get_node(layer_name) is AnimationNodeOneShot, "OneShot '%s' missing in %s" % [layer_name, name])
		if action.layer == AnimationActionDefinition.Layer.UPPER_BODY:
			var one_shot: AnimationNodeOneShot = root.get_node(layer_name)
			assert(one_shot.filter_enabled, "Upper-body OneShot filter disabled in " + name)
		var selector_name: StringName = AnimParams.selector_name(action.layer)
		if action.inputs.is_empty():
			assert(
				not root.has_node(selector_name) and not direct_layers.has(action.layer),
				"Layer '%s' needs named inputs in %s" % [layer_name, name],
			)
			direct_layers.append(action.layer)
		else:
			_validate_inputs(root, selector_name, action.inputs)
		if action.id == AnimKeys.MELEE and profile.airborne_melee_input != &"":
			assert(not action.inputs.is_empty(), "Airborne melee requires named melee inputs in " + name)
			_validate_inputs(root, selector_name, [profile.airborne_melee_input])


## Validates TimeScale of every stance, writes to missing parameters fail silently
func _validate_locomotion_speed(body: AnimationNodeStateMachine) -> void:
	for stance: StringName in profile.stances:
		var blend_space: AnimationNodeBlendSpace2D = body.get_node(stance)
		var point: int = blend_space.find_blend_point_by_name(AnimParams.MOVE)
		assert(
			point >= 0 and blend_space.get_blend_point_node(point) is AnimationNodeBlendTree,
			"Blend point '%s' of '%s' must be BlendTree in %s for %s" % [AnimParams.MOVE, stance, owner.name, name],
		)
		var move: AnimationNodeBlendTree = blend_space.get_blend_point_node(point)
		assert(
			move.has_node(AnimParams.LOCOMOTION_SPEED) and move.get_node(AnimParams.LOCOMOTION_SPEED) is AnimationNodeTimeScale,
			"Locomotion TimeScale missing in '%s' of %s for %s" % [stance, owner.name, name],
		)


## Validates named inputs before runtime writes to a Transition
func _validate_inputs(graph: AnimationNodeBlendTree, selector_name: StringName, inputs: Array[StringName]) -> void:
	assert(
		graph.has_node(selector_name) and graph.get_node(selector_name) is AnimationNodeTransition,
		"Transition '%s' missing in %s" % [selector_name, name],
	)
	var selector: AnimationNodeTransition = graph.get_node(selector_name)
	for input: StringName in inputs:
		assert(selector.find_input(input) >= 0, "Input '%s' missing in '%s' of %s" % [input, selector_name, name])
