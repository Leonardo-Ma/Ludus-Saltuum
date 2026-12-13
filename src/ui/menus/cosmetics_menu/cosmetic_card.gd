@tool
class_name CosmeticCard
extends VBoxContainer

## Card for one cosmetic asset, assigned in inspector or by CosmeticSlotTab

signal asset_changed
## Emitted when this card's purchase button gains focus
signal purchase_focused

@export var asset: CosmeticAsset:
	set(value):
		asset = value
		asset_changed.emit()

@onready var _preview: SubViewportContainer = %SubViewportContainer
@onready var _empty_icon: TextureRect = %EmptyIcon
@onready var _guard_stats: Control = %GuardStats
@onready var _perfect_window: Label = %PerfectWindow
@onready var _damage_reduction: Label = %DamageReduction
@onready var _buy_button: BuyCosmeticButton = %BuyCosmetic


func _ready() -> void:
	asset_changed.connect(_refresh)
	# Let ScrollContainer apply its focus scroll before measuring card visibility
	_buy_button.focus_entered.connect(_on_purchase_focus_entered, CONNECT_DEFERRED)
	_refresh()


## Binds purchase control to selected player's features
func bind_player_features(economy: EconomyController, cosmetics: CosmeticsController) -> void:
	_buy_button.bind_player_features(economy, cosmetics)


func _on_purchase_focus_entered() -> void:
	if _buy_button.is_visible_in_tree() and _buy_button.has_focus():
		purchase_focused.emit()


func _refresh() -> void:
	var off_hand: OffHandCosmetic = asset if asset is OffHandCosmetic else null
	var equipment: OffHandEquipment = off_hand.equipment if off_hand else null
	var show_empty: bool = off_hand != null and equipment == null
	_empty_icon.texture = asset.icon if show_empty else null
	_empty_icon.visible = show_empty
	_preview.visible = not show_empty

	var guard: ShieldGuardProfile = equipment.guard if equipment else null
	_guard_stats.visible = guard != null
	if guard:
		_perfect_window.text = "%.2f" % guard.perfect_window
		_damage_reduction.text = str(guard.damage_reduction_percent)
