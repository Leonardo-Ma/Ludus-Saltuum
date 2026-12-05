class_name BreakableProp
extends RigidBody3D

## Handles one-shot destruction and silent restoration of an authored prop

signal broken

## Editor-assigned ID for this placement
@export_storage var placement_id: StringName

@export_category("Break Feedback")
@export var break_effect: PackedScene
@export var break_sound: AudioStream

var prop_id: StringName
var _broken: bool = false
var _active_effect: Node3D

@onready var health: HealthComponent = %HealthComponent
@onready var _intact_visual: Node3D = %IntactVisual
@onready var _solid_shape: CollisionShape3D = %SolidShape
@onready var _hurtbox_shape: CollisionShape3D = %HurtboxShape


func _ready() -> void:
	if prop_id == &"":
		prop_id = AuthoredEntityId.resolve(self, placement_id)
		assert(owner == null or prop_id != &"", "Placement ID or enclosing scope missing in " + name)
	add_to_group(Groups.BREAKABLE_PROPS)
	health.died.connect(_on_died)


#region Placement Identity
## Assigns chunk-qualified placement ID before entering tree
func assign_procedural_id(id: StringName) -> void:
	assert(not is_inside_tree() and prop_id == &"" and id != &"", "Invalid procedural ID assignment in " + name)
	prop_id = id
#endregion


#region Destruction and Restoration
func is_broken() -> bool:
	return _broken


## Restores saved state without playing break feedback or reporting destruction
func apply_saved_broken_state(saved_broken: bool) -> void:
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
	if prop_id != &"":
		CombatEvents.prop_broken.emit(prop_id)
	if break_sound:
		AudioManager.play_sound(break_sound, AudioManager.SoundBus.SFX, global_position)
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
