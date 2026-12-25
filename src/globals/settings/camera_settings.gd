class_name CameraSettings
extends SettingsGroup

const MIN_CAMERA_DISTANCE: float = 1.5
const MAX_CAMERA_DISTANCE: float = 6.0

## Camera FOV, in degrees
@export_range(50.0, 110.0) var camera_fov: float = 75.0

## SpringArm3D spring_length, in meters
@export_range(MIN_CAMERA_DISTANCE, MAX_CAMERA_DISTANCE) var camera_distance: float = 3.0

## Degrees per unit of unscaled mouse motion
@export_range(0.03, 0.6) var mouse_sensitivity_horizontal: float = 0.12
@export_range(0.03, 0.6) var mouse_sensitivity_vertical: float = 0.12
## Degrees per second at full stick, no settings UI yet so only lower bound enforced [br]
## Floor is quarter of default like mouse slider floor, 0 would leave stick look dead with no UI to restore it
@export_range(30.0, 360.0, 0.1, "or_greater") var gamepad_sensitivity: float = 120.0
@export var gamepad_invert_y: bool = false
