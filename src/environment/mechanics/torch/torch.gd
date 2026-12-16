@tool
class_name Torch
extends StaticBody3D

const GLOW_SOUND: AudioStream = preload("uid://la63nm5wsh1u") # flame.ogg
## Soft flame catch, heard at half NPC hearing range
const IGNITION_NOISE_LOUDNESS: float = 0.5

## If a area_trigger is assigned, torch will be disabled by default and only enabled when area_trigger is triggered
@export var area_trigger: RedTorchTrigger = null
@export var activation_delay: float = 0
@export var light_color: Color = Color("#ffff67"):
	set(value):
		light_color = value
		if omni_light_3d:
			omni_light_3d.light_color = value
@export_range(0.0, 16.0, 0.1) var light_energy: float = 1.0:
	set(value):
		light_energy = value
		if omni_light_3d:
			omni_light_3d.light_energy = value

var is_disabled: bool = false

# Light node scale 0.01 cancels root model scale 100, light culling bounds grow with node scale
@onready var omni_light_3d: OmniLight3D = %OmniLight3D


func _ready() -> void:
	if Engine.is_editor_hint():
		omni_light_3d.light_color = light_color
		omni_light_3d.light_energy = light_energy
		return

	# Apply editor color at runtime
	omni_light_3d.light_color = light_color
	omni_light_3d.light_energy = light_energy

	if area_trigger:
		omni_light_3d.visible = false
		area_trigger.red_torch_triggered.connect(_on_triggered)


func _on_triggered() -> void:
	if not omni_light_3d:
		return
	var activation_timer: SceneTreeTimer = get_tree().create_timer(activation_delay, false)
	activation_timer.timeout.connect(_ignite)


func _ignite() -> void:
	omni_light_3d.visible = true
	AudioManager.play_sound(GLOW_SOUND, AudioManager.SoundBus.SFX, global_position)
	PerceptionEvents.emit_noise(global_position, IGNITION_NOISE_LOUDNESS)
