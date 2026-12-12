# TODO BUG Decouple everything from this overlay view and remove this script
class_name OverlaysView
extends Control

@onready var _low_health: LowHealthOverlay = %LowHealthOverlay
@onready var _damage: DamageOverlay = %DamageOverlay
@onready var _cosmetics: CosmeticAvailableOverlay = %CosmeticAvailableOverlay
@onready var _environment_fade: EnvironmentFadeOverlay = %EnvironmentFade


func _ready() -> void:
	visibility_changed.connect(_sync_environment_fade_visibility)
	_sync_environment_fade_visibility()


func bind_player_features(health: HealthComponent, cosmetics: CosmeticsController, transition: EnvironmentTransitionController) -> void:
	_low_health.bind_health(health)
	_damage.bind_health(health)
	_cosmetics.bind_cosmetics(cosmetics)
	_environment_fade.bind_transition(transition)


func _sync_environment_fade_visibility() -> void:
	_environment_fade.visible = is_visible_in_tree()
