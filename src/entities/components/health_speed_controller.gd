class_name HealthSpeedController
extends Node

## Scales move speed by health ratio through curve (injury slowdown, low health frenzy...)

## Move speed multiplier (y) at health ratio (x), none leaves speed untouched
@export var curve: Curve

var _multiplier: float = 1.0
## StatsComponent group, 0 at full speed
var _modifier_handle: int = 0

@onready var _health: HealthComponent = %HealthComponent
@onready var _stats: StatsComponent = %StatsComponent


func _ready() -> void:
	if curve == null:
		return
	assert(curve.point_count > 0, "Health speed curve without points in " + name)
	_health.health_changed.connect(_refresh.unbind(1))
	_health.max_health_changed.connect(_refresh.unbind(1))
	# Health later in tree reports its initial values through signals above
	if _health.is_node_ready():
		_refresh()


func _refresh() -> void:
	var ratio: float = _health.get_health_ratio()
	var multiplier: float = curve.sample(ratio)
	assert(is_finite(multiplier) and multiplier >= 0.0, "Invalid speed multiplier %f at health ratio %f in %s" % [multiplier, ratio, name])
	if is_equal_approx(multiplier, _multiplier):
		return
	_multiplier = multiplier
	if _modifier_handle != 0:
		_stats.remove_modifier_group(_modifier_handle)
		_modifier_handle = 0
	if not is_equal_approx(multiplier, 1.0):
		var modifiers: Array[StatModifier] = [StatModifier.create(StatModifier.Stat.MOVE_SPEED, StatModifier.Operation.MULTIPLY, multiplier)]
		_modifier_handle = _stats.add_modifier_group(modifiers, 1)
