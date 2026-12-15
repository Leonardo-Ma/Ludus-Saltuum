@icon("uid://b2ggug31fd52y") # star.png
class_name Collectible
extends Area3D

## Applies pickup effects and tracks persistent collectible state

@export_category("Core")
@export var data: CollectibleData
@export var respawn_delay: float = 5.0
## If more than one is set, one is chosen at random upon collected
@export var collect_sounds: Array[AudioStream] = []

## Editor-assigned placement ID saved with scene for runtime use
## Storage keeps it out of Inspector
@export_storage var placement_id: StringName

var float_tween: Tween
var rot_tween: Tween
var _respawn_tween: Tween

var collected: bool = false

@onready var persistent_state: PersistentState = %PersistentState


## Children should override this instead of _ready()
func _child_ready() -> void:
	pass


func _ready() -> void:
	assert(data != null, "Collectible data missing on " + name)
	data.validate_external_resource()

	body_entered.connect(_on_body_entered)
	_child_ready()
	assert(not collect_sounds.is_empty() and not collect_sounds.has(null), "Collect sounds missing on " + name)

	_setup_float_animation()
	persistent_state.bind(_restore_state)


#region Collection
func _restore_state(state: Dictionary) -> void:
	set_collected_state(not (data is StatusCollectible) and state[&"collected"])


func _on_body_entered(body: Node3D) -> void:
	if visible and body.is_in_group(Groups.CONTROLLED):
		if data is StatusCollectible:
			_respawn_collectible()
		else:
			set_collected_state(true)
			persistent_state.set_value(&"collected", true)
		AudioManager.play_sound(collect_sounds.pick_random(), AudioManager.SoundBus.SFX, global_position)
		_apply_effect(body)


func _apply_effect(player: Node3D) -> void:
	data.apply_effect(player)


func set_collected_state(is_collected: bool) -> void:
	if _respawn_tween and _respawn_tween.is_valid():
		_respawn_tween.kill()
	collected = is_collected
	visible = not collected
	set_deferred("monitoring", not collected)
	if collected:
		float_tween.pause()
		rot_tween.pause()
	else:
		float_tween.play()
		rot_tween.play()
#endregion


#region Animation and timed respawn
# TODO: Transform this into an exportable variable bool
# That rotates vertically or horizontally
func _setup_float_animation() -> void:
	float_tween = create_tween()
	float_tween.set_loops()
	float_tween.tween_property(self, "position:y", 0.5, 1.0).as_relative()
	float_tween.tween_property(self, "position:y", -0.5, 1.0).as_relative()

	rot_tween = create_tween()
	rot_tween.set_loops()
	rot_tween.tween_property(self, "rotation:y", TAU, 2.0).as_relative()


func _respawn_collectible() -> void:
	set_deferred("monitoring", false)
	visible = false
	float_tween.pause()
	rot_tween.pause()
	_respawn_tween = create_tween()
	_respawn_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_respawn_tween.tween_interval(respawn_delay)
	_respawn_tween.tween_callback(set_collected_state.bind(false))
#endregion
