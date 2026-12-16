class_name LaunchPad
extends Area3D

## Sets player velocity along local +Z on entry, locks input for control_lock_duration so movement_logic does not overwrite it

const SPRING_SOUNDS: Array[AudioStream] = [
	preload("uid://dxdpladlbrraw"), # spring_02.ogg
	preload("uid://b6p7rnol78xjj"), # spring_03.ogg
	preload("uid://cxvum5o603r50"), # spring_06.ogg
	preload("uid://cvrybl1fud1p"), # spring_07.ogg
]

@export_range(1.0, 100.0, 0.5, "suffix:m/s") var launch_speed: float = 25.0
@export_range(0.05, 3.0, 0.05, "suffix:s") var control_lock_duration: float = 0.4


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	# TODO Handle enemies as well
	var player: PlayerEntity = body as PlayerEntity
	if player == null:
		return

	player.velocity = global_basis.z.normalized() * launch_speed
	# Needed to avoid being overwritten every frame
	var movement: PlayerMovementComponent = player.get_node(^"%PlayerMovementComponent")
	assert(movement, "PlayerMovementComponent missing in " + player.name)
	movement.disable_movement(control_lock_duration)
	AudioManager.play_sound(SPRING_SOUNDS.pick_random(), AudioManager.SoundBus.SFX, player.global_position)
