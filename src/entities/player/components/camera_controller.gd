# https://www.youtube.com/watch?v=EP5AYllgHy8 Godot 4.0 Third Person Controller Tutorial ( 2023 )
# https://www.youtube.com/watch?v=JlgZtOFMdfc&t=611s GDQuest - 3D TUTORIAL: Make a Smooth 3D Character Controller in Godot 4
class_name CameraController
extends Node3D

## Applies mouse and gamepad look to player yaw and camera pitch, and zoom input to camera distance setting

const MIN_PITCH_DEGREES: float = -85.0
const MAX_PITCH_DEGREES: float = 45.0
## Meters per zoom press or wheel notch
const ZOOM_STEP: float = 0.5
const ZOOM_DURATION: float = 0.15

@export var gamepad_look_invert_y: bool = false
@export var player: CharacterBody3D

var horizontal_sensibility: float = 0.12
var vertical_sensibility: float = 0.12

var gamepad_look_sensitivity: float = 120.0

var mouse_look_enabled: bool = false

var _pitch: float = 0.0
## Distance spring arm is at or easing to
var _target_distance: float = 0.0
var _zoom_tween: Tween

@onready var cam_root: Node3D = $"."
@onready var _spring_arm: SpringArm3D = $SpringArm3D
@onready var _camera: Camera3D = $SpringArm3D/Camera3D


func _ready() -> void:
	assert(player, "Camera actor missing in " + name)
	# Spawns at saved distance instead of easing to it
	_target_distance = SettingsManager.settings.camera.camera_distance
	_spring_arm.spring_length = _target_distance
	refresh_sensitivity_from_settings()
	refresh_camera_from_settings()
	SettingsManager.settings_reset.connect(refresh_sensitivity_from_settings)
	SettingsManager.settings_reset.connect(refresh_camera_from_settings)
	SettingsManager.camera_settings_changed.connect(refresh_camera_from_settings)
	SettingsManager.camera_settings_changed.connect(refresh_sensitivity_from_settings)


## Call after settings changes
func refresh_sensitivity_from_settings() -> void:
	horizontal_sensibility = SettingsManager.settings.camera.mouse_sensitivity_horizontal
	vertical_sensibility = SettingsManager.settings.camera.mouse_sensitivity_vertical
	gamepad_look_sensitivity = SettingsManager.settings.camera.gamepad_sensitivity


## Call after camera settings changes (FOV, spring arm distance, gamepad invert)
func refresh_camera_from_settings() -> void:
	_camera.fov = SettingsManager.settings.camera.camera_fov
	_ease_to_distance(SettingsManager.settings.camera.camera_distance)
	gamepad_look_invert_y = SettingsManager.settings.camera.gamepad_invert_y


func set_active(active: bool) -> void:
	_camera.current = active


#region Keyboard and mouse

# Handle camera x and y movement
# TODO Confirm if this should be on _input instead of _unhandled_input
func _input(event: InputEvent) -> void:
	var player_is_using_mouse: bool = event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	if player_is_using_mouse:
		# TODO Smooth the camera rotation (maybe lerp()?)
		# Unscaled motion keeps sensibility equal on every window size
		player.rotate_y(deg_to_rad(-event.screen_relative.x * horizontal_sensibility))
		# Limit vertical camera rotation
		_pitch = clamp(
			_pitch + deg_to_rad(-event.screen_relative.y * vertical_sensibility),
			deg_to_rad(MIN_PITCH_DEGREES),
			deg_to_rad(MAX_PITCH_DEGREES),
		)
		rotation.x = _pitch

#endregion


#region Zoom
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton and get_viewport().gui_get_focus_owner() != null:
		return
	if InputActions.is_just_pressed_by_event(InputActions.ZOOM_IN, event):
		_zoom_by(-ZOOM_STEP)
	elif InputActions.is_just_pressed_by_event(InputActions.ZOOM_OUT, event):
		_zoom_by(ZOOM_STEP)


## Edits saved setting, spring arm follows once settings change is announced
func _zoom_by(distance_change: float) -> void:
	SettingsManager.set_camera_distance(SettingsManager.settings.camera.camera_distance + distance_change)
	get_viewport().set_input_as_handled()


func _ease_to_distance(distance: float) -> void:
	# Any camera setting change ends up here, unchanged distance must not restart easing
	if is_equal_approx(distance, _target_distance):
		return
	_target_distance = distance
	if _zoom_tween != null:
		_zoom_tween.kill()
	# Spring arm places camera on physics ticks
	_zoom_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_zoom_tween.tween_property(_spring_arm, ^"spring_length", distance, ZOOM_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
#endregion


#region Gamepad (right stick)
func _process(delta: float) -> void:
	assert(player, "Camera actor missing in " + name)
	var look_input: Vector2 = Input.get_vector(InputActions.LOOK_LEFT, InputActions.LOOK_RIGHT, InputActions.LOOK_DOWN, InputActions.LOOK_UP)
	if look_input.length() > 0.1: # small deadzone
		var h: float = look_input.x * gamepad_look_sensitivity * delta
		var v: float = -look_input.y * gamepad_look_sensitivity * delta * (1.0 if gamepad_look_invert_y else -1.0)
		player.rotate_y(deg_to_rad(-h))

		# Limit vertical camera rotation
		_pitch = clamp(_pitch + deg_to_rad(v), deg_to_rad(MIN_PITCH_DEGREES), deg_to_rad(MAX_PITCH_DEGREES))
		rotation.x = _pitch
#endregion
