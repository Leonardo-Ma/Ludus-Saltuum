class_name AnimationActionDefinition
extends Resource

## One playable action: its states in graph, layer and rules deciding when it may start

## Bottom to top blend order
## Upper-body OneShot filters are relative to AnimationTree root and include any attack tracks the layer owns
enum Layer {
	UPPER_BODY = 0, ## Filtered by OneShot, locomotion keeps playing
	FULL_BODY = 1,
	REACTION = 2, ## OneShot Add mode with normalized weights keeps both poses contributing
}

enum VariantMode {
	RANDOM = 0,
	SEQUENTIAL = 1, ## Combo chain
}

@export var id: AnimKeys.Action = AnimKeys.Action.UNDEFINED

@export_category("Graph")
@export var layer: Layer = Layer.FULL_BODY
## Moves full-body action to upper body when it starts while moving, so legs keep running
@export var upper_body_while_moving: bool = false
## State machine inside layer holding states, empty when they are directly in layer
@export var group: StringName = &""
## State without way out ends action, looping one holds until aborted
@export var states: Array[StringName] = []
## Replaces states in air, empty plays same ones
@export var airborne_states: Array[StringName] = []

@export_category("Variants")
@export var variant_mode: VariantMode = VariantMode.RANDOM
## SEQUENTIAL only, seconds after finish before chain restarts, 0 = never
@export_range(0.0, 10.0, 0.05, "suffix:s") var combo_window: float = 0.0

@export_category("Rules")
## Active while action runs
@export var tags: Array[AnimKeys.Tag] = []
@export var blocked_by: Array[AnimKeys.Tag] = []
## All must be active, action then plays beside body action that supplies one of them
@export var required_tags: Array[AnimKeys.Tag] = []
## Interrupts action when tag starts, never refuses its start
@export var cancelled_by: Array[AnimKeys.Tag] = []
## Interrupts whatever keeps body busy, else request ignored while busy
@export var interrupt_active: bool = false


func validate(owner_name: String) -> void:
	assert(id != AnimKeys.Action.UNDEFINED, "Action id missing in " + owner_name)
	assert(not states.is_empty(), "Action %s has no states in %s" % [AnimKeys.Action.find_key(id), owner_name])
	assert(
		not upper_body_while_moving or (layer == Layer.FULL_BODY and required_tags.is_empty()),
		"Action %s cannot move to upper body in %s" % [AnimKeys.Action.find_key(id), owner_name],
	)


## Whether both can hold body at once (shield attack over held guard...)
func plays_beside(running: AnimationActionDefinition) -> bool:
	return required_tags.any(running.tags.has)
