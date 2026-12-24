class_name GameSettings
extends Resource

@export var gameplay: GameplaySettings = GameplaySettings.new()
@export var audio: AudioSettings = AudioSettings.new()
@export var hud: HUDSettings = HUDSettings.new()
@export var camera: CameraSettings = CameraSettings.new()
@export var video: VideoSettings = VideoSettings.new()
@export var accessibility: AccessibilitySettings = AccessibilitySettings.new()
@export var key_bindings: KeyBindingsSettings = KeyBindingsSettings.new()
@export var gamepad_bindings: KeyBindingsSettings = KeyBindingsSettings.new(InputBindingCodec.Scheme.GAMEPAD)
