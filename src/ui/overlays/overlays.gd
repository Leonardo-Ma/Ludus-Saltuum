# TODO BUG Decouple everything from this overlay view and remove this script
class_name OverlaysView
extends Control

@onready var _low_health: LowHealthOverlay = %LowHealthOverlay
@onready var _damage: DamageOverlay = %DamageOverlay
@onready var _cosmetics: CosmeticAvailableOverlay = %CosmeticAvailableOverlay


func bind_player_features(health: HealthComponent, cosmetics: CosmeticsController) -> void:
	_low_health.bind_health(health)
	_damage.bind_health(health)
	_cosmetics.bind_cosmetics(cosmetics)
