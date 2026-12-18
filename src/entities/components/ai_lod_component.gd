class_name AILODComponent
extends Node

## Simulation tier of [member tracked_body], rated by AILODManager while owner keeps it evaluated [br]
## Owner reacts to tier_changed, component itself changes nothing on entity

signal tier_changed(tier: Tier)

## Ordered from most to least detailed
enum Tier {
	FULL = 0,
	REDUCED = 1,
	DORMANT = 2,
}

@export var config: AILODConfig
## Body whose position is rated against observers
@export var tracked_body: Node3D

var _tier: Tier = Tier.FULL
var _evaluated: bool = false
# GameplayClock time until which wake() keeps subject out of DORMANT
var _awake_until: float = -INF


func _ready() -> void:
	assert(tracked_body, "AILODComponent: tracked_body missing in " + name)
	assert(config.full_radius >= 0.0 and config.hysteresis >= 0.0, "AILODComponent: negative band in " + name)
	# Dormant band exists only when profile allows DORMANT
	if config.lowest_tier == Tier.DORMANT:
		assert(
			config.full_radius + config.hysteresis < config.dormant_radius - config.hysteresis,
			"AILODComponent: full and dormant bands overlap with hysteresis in " + name,
		)
	assert(
		config.reduced_tick_interval >= 0.0 and config.reduced_scan_interval_scale >= 1.0 and config.wake_duration >= 0.0,
		"AILODComponent: invalid reduced rates or wake duration in " + name,
	)


func _enter_tree() -> void:
	if _evaluated:
		AILODManager.register(self)


func _exit_tree() -> void:
	if _evaluated:
		AILODManager.unregister(self)


func get_tier() -> Tier:
	return _tier


## Rating applies only while evaluated and inside tree, stopping evaluation restores FULL
func set_evaluated(evaluated: bool) -> void:
	if evaluated == _evaluated:
		return
	_evaluated = evaluated
	if is_inside_tree():
		if evaluated:
			AILODManager.register(self)
		else:
			AILODManager.unregister(self)
	if not evaluated:
		apply_tier(Tier.FULL)


## Significance boost for events needing full reaction (damage, target in sight...) [br]
## Unfreezes DORMANT at once, other tiers wait next rating where awake subjects claim FULL budget first [br]
## Later ratings may lower it to REDUCED, DORMANT waits wake_duration so repeated hits do not refreeze it every pass
func wake() -> void:
	_awake_until = GameplayClock.now() + config.wake_duration
	# Forcing FULL outside DORMANT would bypass budget and flap against it on every sighting
	if _tier == Tier.DORMANT:
		apply_tier(Tier.FULL)


## True until wake_duration passes since last wake
func is_awake() -> bool:
	return GameplayClock.now() < _awake_until


## True when FULL band reaches [param radius] or profile pins FULL
func covers_radius(radius: float) -> bool:
	return not can_reduce() or config.full_radius >= radius


## False when profile pins FULL, pinned subjects stay FULL outside budget
func can_reduce() -> bool:
	return config.lowest_tier != Tier.FULL


## Budget rank distance, current FULL subjects keep rank by hysteresis so budget cutoff does not swap them every pass
func get_budget_distance(distance_squared: float) -> float:
	var distance: float = sqrt(distance_squared)
	return distance - config.hysteresis if _tier == Tier.FULL else distance


func get_tracked_position() -> Vector3:
	return tracked_body.global_position


func get_tracked_world() -> World3D:
	return tracked_body.get_world_3d()


## Leaving current tier needs hysteresis beyond its band edge, entering needs only band edge
func resolve_tier(distance_squared: float) -> Tier:
	var full_limit: float = config.full_radius + (config.hysteresis if _tier == Tier.FULL else 0.0)
	var dormant_limit: float = config.dormant_radius - (config.hysteresis if _tier == Tier.DORMANT else 0.0)

	var tier: Tier = Tier.REDUCED
	if distance_squared <= full_limit * full_limit:
		tier = Tier.FULL
	elif distance_squared >= dormant_limit * dormant_limit:
		tier = Tier.DORMANT

	if tier > config.lowest_tier:
		return config.lowest_tier
	return tier


## Awake subjects take REDUCED instead of DORMANT, so ratings resolved before latest wake never refreeze them
func apply_tier(tier: Tier) -> void:
	if tier == Tier.DORMANT and is_awake():
		tier = Tier.REDUCED
	if tier == _tier:
		return
	_tier = tier
	tier_changed.emit(tier)
