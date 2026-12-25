class_name AnimationGraph
extends RefCounted

## Only place that reads and writes AnimationTree, so AnimationController never knows its structure

## Emitted when last frame of layer's action was played or its abort was processed
signal layer_finished(layer: AnimationActionDefinition.Layer)

var _owner_name: String
var _profile: AnimationProfile
var _tree: AnimationTree
var _player: AnimationPlayer
var _root: AnimationNodeBlendTree
var _body: AnimationNodeStateMachine
var _playback: AnimationNodeStateMachinePlayback


func _init(tree: AnimationTree, profile: AnimationProfile, owner_name: String) -> void:
	_tree = tree
	_profile = profile
	_owner_name = owner_name
	_player = _tree.get_node(_tree.anim_player)
	assert(_tree.tree_root is AnimationNodeBlendTree, "BlendTree root missing in " + _owner_name)
	_root = _tree.tree_root
	assert(
		_root.has_node(AnimParams.BODY) and _root.get_node(AnimParams.BODY) is AnimationNodeStateMachine,
		"Body state machine missing in " + _owner_name,
	)
	_body = _root.get_node(AnimParams.BODY)
	_validate_body()
	for definition: AnimationActionDefinition in _profile.actions:
		for layer: AnimationActionDefinition.Layer in _get_layers(definition):
			_setup_action(definition, layer)
	_playback = _tree.get(AnimParams.playback())
	assert(_playback, "Body playback missing in " + _owner_name)


func activate(stance: AnimKeys.Stance) -> void:
	_tree.active = true
	_playback.start(_profile.stances[stance])


#region Body
func set_movement(stance: AnimKeys.Stance, direction: Vector2) -> void:
	_tree.set(AnimParams.blend_position(_profile.stances[stance]), direction)


func set_locomotion_speed(speed_scale: float) -> void:
	for state: StringName in _profile.stances.values():
		_tree.set(AnimParams.locomotion_speed(state), speed_scale)


func set_stance(stance: AnimKeys.Stance) -> void:
	for candidate: AnimKeys.Stance in _profile.stances:
		_tree.set(AnimParams.stance_condition(_profile.stances[candidate]), candidate == stance)


## Jump and fall are authored together
func has_air_states() -> bool:
	return _body.has_node(AnimParams.JUMP)


## Restarts jump state
func jump() -> void:
	_playback.start(AnimParams.JUMP)


func fall() -> void:
	_playback.travel(AnimParams.FALL)


func land(stance: AnimKeys.Stance) -> void:
	_playback.travel(_profile.stances[stance])


func die() -> void:
	_playback.start(AnimParams.DEAD)
	if not _profile.death_states.is_empty():
		var death: AnimationNodeStateMachinePlayback = _tree.get(AnimParams.death_playback())
		death.start(_profile.death_states.pick_random())


func revive(stance: AnimKeys.Stance) -> void:
	_playback.start(AnimParams.RESPAWN if _body.has_node(AnimParams.RESPAWN) else _profile.stances[stance])


func is_respawning() -> bool:
	return _playback.get_current_node() == AnimParams.RESPAWN
#endregion


#region Action layers
## Duration above zero scales clip and its event tracks together
func play(layer: AnimationActionDefinition.Layer, group: StringName, state: StringName, duration: float) -> void:
	_set_speed(layer, group, state, duration)
	if not group.is_empty():
		_start(AnimParams.action_playback(layer), group)
	_start(AnimParams.action_playback(layer, group), state)
	_tree.set(AnimParams.layer_request(layer), AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func abort(layer: AnimationActionDefinition.Layer) -> void:
	_tree.set(AnimParams.layer_request(layer), AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)


func _start(playback_path: StringName, state: StringName) -> void:
	var playback: AnimationNodeStateMachinePlayback = _tree.get(playback_path)
	playback.start(state)


func _set_speed(layer: AnimationActionDefinition.Layer, group: StringName, state: StringName, duration: float) -> void:
	var has_speed: bool = _root.has_node(AnimParams.speed_name(layer))
	assert(has_speed or duration <= 0.0, "TimeScale '%s' missing in %s" % [AnimParams.speed_name(layer), _owner_name])
	if has_speed:
		_tree.set(AnimParams.layer_speed(layer), _get_clip_length(layer, group, state) / duration if duration > 0.0 else 1.0)


func _get_clip_length(layer: AnimationActionDefinition.Layer, group: StringName, state: StringName) -> float:
	var node: AnimationNode = _get_machine(layer, group).get_node(state)
	if node is AnimationNodeBlendTree:
		var composite: AnimationNodeBlendTree = node
		node = composite.get_node(AnimParams.CLIP)
	assert(node is AnimationNodeAnimation, "State '%s' has no clip to time in %s" % [state, _owner_name])
	var clip: AnimationNodeAnimation = node
	assert(_player.has_animation(clip.animation), "Animation '%s' missing in %s" % [clip.animation, _owner_name])
	return _player.get_animation(clip.animation).length


func _get_machine(layer: AnimationActionDefinition.Layer, group: StringName) -> AnimationNodeStateMachine:
	var machine: AnimationNodeStateMachine = _root.get_node(AnimParams.actions_name(layer))
	return machine if group.is_empty() else machine.get_node(group)
#endregion


#region Setup and validation
## Writes to missing parameters fail silently, so structure is checked once here
func _validate_body() -> void:
	for state: StringName in _profile.stances.values():
		assert(
			_body.has_node(state) and _body.get_node(state) is AnimationNodeBlendSpace2D,
			"Expected BlendSpace2D '%s' in %s for %s" % [state, _root.resource_path, _owner_name],
		)
		assert(
			_tree.get(AnimParams.stance_condition(state)) is bool,
			"Condition for '%s' missing in %s for %s" % [state, _root.resource_path, _owner_name],
		)
		if _profile.has_locomotion_speed:
			_validate_locomotion_speed(state)
	assert(_body.has_node(AnimParams.JUMP) == _body.has_node(AnimParams.FALL), "Air states incomplete in " + _owner_name)
	assert(_body.has_node(AnimParams.DEAD), "Dead state missing in " + _owner_name)
	if not _profile.death_states.is_empty():
		assert(_body.get_node(AnimParams.DEAD) is AnimationNodeStateMachine, "Death state machine missing in " + _owner_name)
		_validate_states(_body.get_node(AnimParams.DEAD), _profile.death_states)


## Validates TimeScale of every stance, writes to missing parameters fail silently
func _validate_locomotion_speed(stance: StringName) -> void:
	var blend_space: AnimationNodeBlendSpace2D = _body.get_node(stance)
	var point: int = blend_space.find_blend_point_by_name(AnimParams.MOVE)
	assert(
		point >= 0 and blend_space.get_blend_point_node(point) is AnimationNodeBlendTree,
		"Blend point '%s' of '%s' must be BlendTree in %s" % [AnimParams.MOVE, stance, _owner_name],
	)
	var move: AnimationNodeBlendTree = blend_space.get_blend_point_node(point)
	assert(
		move.has_node(AnimParams.LOCOMOTION_SPEED) and move.get_node(AnimParams.LOCOMOTION_SPEED) is AnimationNodeTimeScale,
		"Locomotion TimeScale missing in '%s' of %s" % [stance, _owner_name],
	)


func _get_layers(definition: AnimationActionDefinition) -> Array[AnimationActionDefinition.Layer]:
	var layers: Array[AnimationActionDefinition.Layer] = [definition.layer]
	if definition.upper_body_while_moving:
		layers.append(AnimationActionDefinition.Layer.UPPER_BODY)
	return layers


func _setup_action(definition: AnimationActionDefinition, layer: AnimationActionDefinition.Layer) -> void:
	var layer_name: StringName = AnimParams.LAYER_NAMES[layer]
	var actions_name: StringName = AnimParams.actions_name(layer)
	assert(
		_root.has_node(layer_name) and _root.get_node(layer_name) is AnimationNodeOneShot,
		"OneShot '%s' missing in %s" % [layer_name, _owner_name],
	)
	assert(
		_root.has_node(actions_name) and _root.get_node(actions_name) is AnimationNodeStateMachine,
		"'%s' missing in %s" % [actions_name, _owner_name],
	)
	if layer == AnimationActionDefinition.Layer.UPPER_BODY:
		var one_shot: AnimationNodeOneShot = _root.get_node(layer_name)
		assert(one_shot.filter_enabled, "Upper-body OneShot filter disabled in " + _owner_name)
	_observe(layer)

	if not definition.group.is_empty():
		_validate_states(_get_machine(layer, &""), [definition.group])
	var machine: AnimationNodeStateMachine = _get_machine(layer, definition.group)
	var states: Array[StringName] = definition.states + definition.airborne_states
	_validate_states(machine, states)
	for state: StringName in states:
		if machine.get_node(state) is AnimationNodeBlendTree:
			# Defaults to zero, where method keys never fire
			_tree.set(AnimParams.action_contact(layer, definition.group, state), 1.0)


func _observe(layer: AnimationActionDefinition.Layer) -> void:
	if _tree.get(AnimParams.layer_observer(layer)) != null:
		return
	var observer: AnimationNodeObserverOneShot = AnimationNodeObserverOneShot.new()
	_tree.set(AnimParams.layer_observer(layer), observer)
	observer.finished.connect(layer_finished.emit.bind(layer))


## Only NESTED machine ends its OneShot after last state
func _validate_states(machine: AnimationNodeStateMachine, states: Array[StringName]) -> void:
	assert(
		machine.state_machine_type == AnimationNodeStateMachine.STATE_MACHINE_TYPE_NESTED,
		"State machine holding %s must be Nested in %s" % [states, _owner_name],
	)
	for state: StringName in states:
		assert(machine.has_node(state), "State '%s' missing in %s" % [state, _owner_name])
#endregion
