class_name AnimParams

## Node names and parameter paths shared with editor-authored graphs

const BODY: StringName = &"body"
const JUMP: StringName = &"jump"
const FALL: StringName = &"fall"
const DEAD: StringName = &"dead"
const RESPAWN: StringName = &"respawn"
## Named blend point of stances holding moving clips
const MOVE: StringName = &"move"
const LOCOMOTION_SPEED: StringName = &"locomotion_speed"
## Inside action state made of BlendTree, clip that sets its duration
const CLIP: StringName = &"clip"
## Inside action state made of BlendTree, clip with only method keys
const CUE: StringName = &"cue"
## Inside action state made of BlendTree, Add2 that plays method keys beside clip
const CONTACT: StringName = &"contact"

const LAYER_NAMES: Dictionary[AnimationActionDefinition.Layer, StringName] = {
	AnimationActionDefinition.Layer.UPPER_BODY: &"upper_body",
	AnimationActionDefinition.Layer.FULL_BODY: &"full_body",
	AnimationActionDefinition.Layer.REACTION: &"reaction",
}


static func playback() -> StringName:
	return StringName("parameters/%s/playback" % BODY)


static func blend_position(stance: StringName) -> StringName:
	return StringName("parameters/%s/%s/blend_position" % [BODY, stance])


static func locomotion_speed(stance: StringName) -> StringName:
	return StringName("parameters/%s/%s/%s/%s/scale" % [BODY, stance, MOVE, LOCOMOTION_SPEED])


static func stance_condition(stance: StringName) -> StringName:
	return StringName("parameters/%s/conditions/%s" % [BODY, stance])


static func death_playback() -> StringName:
	return StringName("parameters/%s/%s/playback" % [BODY, DEAD])


static func layer_request(layer: AnimationActionDefinition.Layer) -> StringName:
	return StringName("parameters/%s/request" % LAYER_NAMES[layer])


static func layer_observer(layer: AnimationActionDefinition.Layer) -> StringName:
	return StringName("parameters/%s/observer" % LAYER_NAMES[layer])


static func actions_name(layer: AnimationActionDefinition.Layer) -> StringName:
	return StringName("%s_actions" % LAYER_NAMES[layer])


## Layer's own state machine, or one of its groups
static func action_machine(layer: AnimationActionDefinition.Layer, group: StringName) -> StringName:
	var machine: StringName = actions_name(layer)
	return machine if group.is_empty() else StringName("%s/%s" % [machine, group])


static func action_playback(layer: AnimationActionDefinition.Layer, group: StringName = &"") -> StringName:
	return StringName("parameters/%s/playback" % action_machine(layer, group))


static func action_contact(layer: AnimationActionDefinition.Layer, group: StringName, state: StringName) -> StringName:
	return StringName("parameters/%s/%s/%s/add_amount" % [action_machine(layer, group), state, CONTACT])


static func speed_name(layer: AnimationActionDefinition.Layer) -> StringName:
	return StringName("%s_speed" % LAYER_NAMES[layer])


static func layer_speed(layer: AnimationActionDefinition.Layer) -> StringName:
	return StringName("parameters/%s/scale" % speed_name(layer))
