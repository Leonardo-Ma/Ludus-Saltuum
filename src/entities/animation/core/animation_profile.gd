class_name AnimationProfile
extends Resource

## Declares animation capabilities of one archetype's authored graph

@export var default_stance: AnimKeys.Stance = AnimKeys.Stance.STANDING
## Locomotion state names in body
@export var stances: Dictionary[AnimKeys.Stance, StringName] = { AnimKeys.Stance.STANDING: &"standing" }
## Every stance has "move" blend point, BlendTree with "locomotion_speed" TimeScale over its moving clips
@export var has_locomotion_speed: bool = false
@export var actions: Array[AnimationActionDefinition] = []
## States inside dead state machine, empty for a single authored death clip
@export var death_states: Array[StringName] = []


func validate(owner_name: String) -> void:
	assert(stances.has(default_stance), "Default stance %s not declared in %s" % [AnimKeys.Stance.find_key(default_stance), owner_name])
	var action_ids: Dictionary[AnimKeys.Action, bool] = { }
	for action: AnimationActionDefinition in actions:
		assert(action != null, "Incomplete action in " + owner_name)
		action.validate(owner_name)
		assert(not action_ids.has(action.id), "Duplicate action %s in %s" % [AnimKeys.Action.find_key(action.id), owner_name])
		action_ids[action.id] = true
