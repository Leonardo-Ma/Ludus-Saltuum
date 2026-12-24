class_name ThreatSensor
extends Area3D

## Tracks announced strikes overlapping owner that its contact would accept, filtering like Hurtbox

signal threat_started(threat: ThreatZone)
## Emitted when strike is spent or stops overlapping owner
signal threat_ended(threat: ThreatZone)

## Tracked threat mapped to its bound ended handler
var _threats: Dictionary[ThreatZone, Callable] = { }


func _ready() -> void:
	assert(collision_layer == 0, name + " must not have a layer") # It's in bits
	assert(collision_mask == 65536 and monitoring, name + " must monitor layer 17")
	assert(owner is Node3D, "3D owner missing in " + name)
	area_entered.connect(_on_area_entered)
	area_exited.connect(_on_area_exited)


func _exit_tree() -> void:
	for threat: ThreatZone in _threats.keys():
		_end_threat(threat)


## Threats overlapping owner now
func get_threats() -> Array[ThreatZone]:
	var threats: Array[ThreatZone] = []
	threats.assign(_threats.keys())
	return threats


func _on_area_entered(area: Area3D) -> void:
	if not area is ThreatZone:
		return
	var threat: ThreatZone = area
	var attack: Attack = threat.get_attack()
	if not attack or _threats.has(threat):
		return
	var defender: Node3D = owner
	if threat.get_attributed_actor() == defender and not attack.hits_caster:
		return
	if not attack.delivery.accepts_target(defender):
		return
	var on_ended: Callable = _end_threat.bind(threat)
	_threats[threat] = on_ended
	threat.ended.connect(on_ended)
	threat_started.emit(threat)


func _on_area_exited(area: Area3D) -> void:
	if area is ThreatZone:
		var threat: ThreatZone = area
		_end_threat(threat)


func _end_threat(threat: ThreatZone) -> void:
	if not _threats.has(threat):
		return
	threat.ended.disconnect(_threats[threat])
	_threats.erase(threat)
	threat_ended.emit(threat)
