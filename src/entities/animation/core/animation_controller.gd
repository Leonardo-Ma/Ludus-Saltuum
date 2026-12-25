class_name AnimationController
extends Node

## Plays editor-authored AnimationTree through its declared profile [br]
## Fed by AnimationBridge nodes, rules of each action live in its AnimationActionDefinition

signal action_finished(action: AnimKeys.Action)
signal action_interrupted(action: AnimKeys.Action)
signal action_cue_reached(action: AnimKeys.Action)

## Layers sharing body, only one action holds it unless other plays beside it
const BODY_LAYERS: Array[AnimationActionDefinition.Layer] = [AnimationActionDefinition.Layer.UPPER_BODY, AnimationActionDefinition.Layer.FULL_BODY]

@export var profile: AnimationProfile

var _is_dead: bool = false
var _is_airborne: bool = false
var _stance: AnimKeys.Stance
var _move_direction: Vector2 = Vector2.ZERO
var _locomotion_speed: float = 1.0
var _graph: AnimationGraph
var _definitions: Dictionary[AnimKeys.Action, AnimationActionDefinition] = { }
var _running: Dictionary[AnimationActionDefinition.Layer, AnimKeys.Action] = { }
var _combo_index: Dictionary[AnimKeys.Action, int] = { }
var _finished_at: Dictionary[AnimKeys.Action, float] = { }

@onready var _tree: AnimationTree = %AnimationTree


func _ready() -> void:
	assert(profile, "AnimationProfile missing in " + name)
	var owner_name: String = "%s/%s" % [owner.name, name]
	profile.validate(owner_name)
	for definition: AnimationActionDefinition in profile.actions:
		_definitions[definition.id] = definition

	_graph = AnimationGraph.new(_tree, profile, owner_name)
	_graph.layer_finished.connect(_on_layer_finished)
	_stance = profile.default_stance
	_graph.set_stance(_stance)
	_graph.activate(_stance)


func _on_layer_finished(layer: AnimationActionDefinition.Layer) -> void:
	if _running.has(layer):
		action_finished.emit(_clear_layer(layer))


#region Locomotion and life
# BUG If player uses shift + movement, strafe animation gets stuck if: shift + a/d + w then releasing w
# removed strafe left and right on animation tree movement
## Blend space position, x left (-1) to right (1), y backward (-1) to forward (1)
func set_movement(direction: Vector2) -> void:
	if direction == _move_direction:
		return
	_move_direction = direction
	_graph.set_movement(_stance, direction)


## Playback rate of moving clips, ignored by profiles without locomotion speed [br]
## Separate from set_movement, so speed changes apply while direction stays same
func set_locomotion_speed(speed_scale: float) -> void:
	if not profile.has_locomotion_speed or speed_scale == _locomotion_speed:
		return
	_locomotion_speed = speed_scale
	_graph.set_locomotion_speed(speed_scale)


func set_stance(stance: AnimKeys.Stance) -> void:
	assert(profile.stances.has(stance), "Stance %s missing in AnimationProfile of %s" % [AnimKeys.Stance.find_key(stance), name])
	if stance == _stance:
		return
	_stance = stance
	_graph.set_movement(stance, _move_direction)
	_graph.set_stance(stance)


## Ground jump start, restarts jump state
func jump() -> void:
	assert(_graph.has_air_states(), "Air states missing in animation graph of " + name)
	_is_airborne = true
	if _is_dead:
		return
	# Coyote jump starts in air, so attack begun after leaving ledge is cancelled too
	_cancel_by_tag(AnimKeys.Tag.AIRBORNE)
	_graph.jump()


func set_airborne(airborne: bool) -> void:
	if airborne == _is_airborne:
		return
	_is_airborne = airborne
	if not _graph.has_air_states() or _is_dead:
		return
	if airborne:
		_cancel_by_tag(AnimKeys.Tag.AIRBORNE)
		_graph.fall()
	else:
		_graph.land(_stance)


func set_dead(dead: bool) -> void:
	if dead == _is_dead:
		return
	_is_dead = dead
	if dead:
		for layer: AnimationActionDefinition.Layer in _running.keys():
			# Earlier interruption may already have stopped it
			if _running.has(layer):
				_stop_layer(layer)
		_combo_index.clear()
		_finished_at.clear()
		_graph.die()
		return

	_is_airborne = false
	_graph.revive(_stance)
#endregion


#region Actions
## Optional duration scales selected clip and its event tracks together
## Optional state selects one of this action's states
## Hit reactions play on their own layer alongside other actions
func request_action(action: AnimKeys.Action, duration: float = 0.0, state: StringName = &"") -> bool:
	var definition: AnimationActionDefinition = _definitions.get(action)
	assert(definition, "Action %s missing in AnimationProfile of %s" % [AnimKeys.Action.find_key(action), name])
	assert(
		state.is_empty() or definition.states.has(state),
		"State '%s' missing for action %s in %s" % [state, AnimKeys.Action.find_key(action), name],
	)
	# TODO Consider input buffering, so if you attack when about to hit ground, it triggers attack
	if not _can_start(definition):
		return false

	var layer: AnimationActionDefinition.Layer = _pick_layer(definition)
	var replaced: Dictionary[AnimationActionDefinition.Layer, AnimKeys.Action] = { }
	for busy_layer: AnimationActionDefinition.Layer in _get_blocking_layers(definition):
		replaced[busy_layer] = _running[busy_layer]
		_running.erase(busy_layer)
	_running[layer] = action
	_graph.play(layer, definition.group, _pick_state(definition) if state.is_empty() else state, duration)

	for replaced_layer: AnimationActionDefinition.Layer in replaced:
		if replaced_layer != layer:
			_graph.abort(replaced_layer)
		_finished_at[replaced[replaced_layer]] = GameplayClock.now()
	# Reported last, so listeners see final state and may request actions
	for replaced_action: AnimKeys.Action in replaced.values():
		action_interrupted.emit(replaced_action)
	return true


## No action_finished emitted, used for held actions (block, bow hold)
func abort_action(action: AnimKeys.Action) -> void:
	for layer: AnimationActionDefinition.Layer in _running.keys():
		if _running[layer] == action:
			_stop_layer(layer)
			return


## Whether the animation profile declares this action
func has_action(action: AnimKeys.Action) -> bool:
	return _definitions.has(action)


func is_action_running(action: AnimKeys.Action) -> bool:
	return _running.values().has(action)


## Whether body action layers are free and respawn is over
func can_start_exclusive_action() -> bool:
	return (
		not _is_dead and not _graph.is_respawning() and not _running.has(AnimationActionDefinition.Layer.UPPER_BODY)
		and not _running.has(AnimationActionDefinition.Layer.FULL_BODY)
	)


## Called by animation method keys to report gameplay cues for active actions
func notify_action_cue(action: AnimKeys.Action) -> void:
	if is_action_running(action):
		action_cue_reached.emit(action)
#endregion


#region Rules
func _can_start(definition: AnimationActionDefinition) -> bool:
	if _is_dead:
		return false
	var active_tags: Array[AnimKeys.Tag] = _get_active_tags()
	if definition.blocked_by.any(active_tags.has) or not definition.required_tags.all(active_tags.has):
		return false
	return definition.interrupt_active or _get_blocking_layers(definition).is_empty()


func _get_active_tags() -> Array[AnimKeys.Tag]:
	var active_tags: Array[AnimKeys.Tag] = []
	if _is_airborne:
		active_tags.append(AnimKeys.Tag.AIRBORNE)
	if _graph.is_respawning():
		active_tags.append(AnimKeys.Tag.RESPAWNING)
	for action: AnimKeys.Action in _running.values():
		active_tags.append_array(_definitions[action].tags)
	return active_tags


## Busy layers this action cannot share body with
func _get_blocking_layers(definition: AnimationActionDefinition) -> Array[AnimationActionDefinition.Layer]:
	var shared: Array[AnimationActionDefinition.Layer] = [definition.layer]
	if BODY_LAYERS.has(definition.layer):
		shared = BODY_LAYERS
	return shared.filter(
		func(layer: AnimationActionDefinition.Layer) -> bool:
			return _running.has(layer) and (layer == definition.layer or not definition.plays_beside(_definitions[_running[layer]])),
	)


func _cancel_by_tag(tag: AnimKeys.Tag) -> void:
	for layer: AnimationActionDefinition.Layer in _running.keys():
		# Earlier interruption may already have stopped it
		if _running.has(layer) and _definitions[_running[layer]].cancelled_by.has(tag):
			_stop_layer(layer)


func _stop_layer(layer: AnimationActionDefinition.Layer) -> void:
	_graph.abort(layer)
	action_interrupted.emit(_clear_layer(layer))


func _clear_layer(layer: AnimationActionDefinition.Layer) -> AnimKeys.Action:
	var action: AnimKeys.Action = _running[layer]
	_running.erase(layer)
	_finished_at[action] = GameplayClock.now()
	return action
#endregion


#region Layer and state choice
func _pick_layer(definition: AnimationActionDefinition) -> AnimationActionDefinition.Layer:
	if definition.upper_body_while_moving and not _move_direction.is_zero_approx():
		return AnimationActionDefinition.Layer.UPPER_BODY
	return definition.layer


func _pick_state(definition: AnimationActionDefinition) -> StringName:
	if _is_airborne and not definition.airborne_states.is_empty():
		return definition.airborne_states.pick_random()
	if definition.variant_mode == AnimationActionDefinition.VariantMode.RANDOM:
		return definition.states.pick_random()

	var index: int = _combo_index.get(definition.id, 0)
	if _is_combo_expired(definition):
		index = 0
	_combo_index[definition.id] = (index + 1) % definition.states.size()
	return definition.states[index]


func _is_combo_expired(definition: AnimationActionDefinition) -> bool:
	if definition.combo_window <= 0.0:
		return false
	var finished_at: float = _finished_at.get(definition.id, -INF)
	return GameplayClock.now() - finished_at > definition.combo_window
#endregion
