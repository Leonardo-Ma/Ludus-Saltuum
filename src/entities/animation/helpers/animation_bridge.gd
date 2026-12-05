@abstract class_name AnimationBridge
extends Node

## Forwards entity combat and life signals to AnimationController, subclasses wire locomotion

@onready var _controller: AnimationController = %AnimationController
@onready var _health: HealthComponent = %HealthComponent
@onready var _entity: AggressiveEntity = owner


func _ready() -> void:
	assert(_entity, "AggressiveEntity owner missing in " + name)
	assert(_controller and _health, "Animation bridge dependencies missing in " + name)
	_health.damaged.connect(_on_damaged)
	_health.died.connect(_on_died)
	_health.revived.connect(_on_revived)
	_child_ready()


## Children override this instead of _ready()
@abstract func _child_ready() -> void


func _on_damaged(_attack: Attack) -> void:
	if _health.current_health > 0 and _controller.has_action(AnimKeys.HIT):
		_controller.request_action(AnimKeys.HIT)


func _on_died() -> void:
	_controller.set_dead(true)


func _on_revived() -> void:
	_controller.set_dead(false)
