class_name BreakableProp
extends RigidBody3D

## Handles one-shot destruction and silent restoration of an authored prop

signal broken

## Editor-assigned ID for this placement
@export_storage var placement_id: StringName

@export_category("Break Feedback")
@export var break_effect: PackedScene
@export var break_sound: AudioStream

var _broken: bool = false
var _active_effect: Node3D

@onready var health: HealthComponent = %HealthComponent
@onready var persistent_state: PersistentState = %PersistentState
@onready var _intact_visual: Node3D = %IntactVisual
@onready var _solid_shape: CollisionShape3D = %SolidShape
@onready var _hurtbox_shape: CollisionShape3D = %HurtboxShape


func _ready() -> void:
	health.died.connect(_on_died)
	persistent_state.bind(_restore_state)


#region Destruction and Restoration
func is_broken() -> bool:
	return _broken


## Restores saved state without playing break feedback or reporting destruction
func _restore_state(state: Dictionary) -> void:
	var saved_broken: bool = state[&"broken"]
	_set_broken_state(saved_broken)
	if saved_broken:
		health.current_health = 0
	else:
		health.reset()
	if is_instance_valid(_active_effect):
		_active_effect.hide()
		_active_effect.queue_free()


func _on_died() -> void:
	if _broken:
		return
	_set_broken_state(true)
	persistent_state.set_value(&"broken", true)
	if break_sound:
		AudioManager.play_sound(break_sound, AudioManager.SoundBus.SFX, global_position)
	PerceptionEvents.emit_noise(global_position)
	if break_effect:
		_active_effect = break_effect.instantiate()
		add_child(_active_effect)
	broken.emit()


func _set_broken_state(is_now_broken: bool) -> void:
	_broken = is_now_broken
	_intact_visual.visible = not _broken
	_solid_shape.set_deferred(&"disabled", _broken)
	_hurtbox_shape.set_deferred(&"disabled", _broken)
	set_deferred(&"freeze", _broken)
#endregion
