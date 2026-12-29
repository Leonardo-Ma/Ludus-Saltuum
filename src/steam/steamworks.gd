extends Node

## NOTE This is wrapper to allow the game not to be directly coupled to Steam addon
## https://refactoring.guru/design-patterns/facade
## The steam princess is at steamworks_desktop

signal avatar_loaded(user_id: int, avatar_size: int, avatar_buffer: PackedByteArray)
signal text_keyboard_dismissed
signal cloud_file_read_completed(bytes: PackedByteArray)
signal cloud_file_write_completed(succeeded: bool)

const STORE_URL: String = "https://store.steampowered.com/app/4832410/Ludus_Saltuum/"

var steam_enabled: bool = false

# TODO Consider adding a steam provider abstract script and change the type to that
var _provider: Node


func _ready() -> void:
	if OS.has_feature("web") or not ProjectSettings.get_setting("integration/steam/enabled", true):
		return

	# Load dynamically so Web never loads script that references Steam
	var provider_script: Script = load("uid://cptuee0vgr7wl") # steamworks_desktop.gd
	_provider = provider_script.new()
	add_child(_provider)

	_provider.avatar_loaded.connect(_on_avatar_loaded)
	_provider.text_keyboard_dismissed.connect(text_keyboard_dismissed.emit)
	_provider.cloud_file_read_completed.connect(cloud_file_read_completed.emit)
	_provider.cloud_file_write_completed.connect(cloud_file_write_completed.emit)
	steam_enabled = _provider.initialize()


func get_persona_name() -> String:
	if not steam_enabled:
		return ""

	return _provider.get_persona_name()


func get_user_id() -> int:
	return _provider.get_user_id() if steam_enabled else 0


func request_small_avatar() -> void:
	if steam_enabled:
		_provider.request_small_avatar()


## Opens full game page in Steam overlay, or in browser when overlay cannot show it
func open_store_page() -> void:
	if steam_enabled and _provider.is_overlay_enabled():
		_provider.activate_overlay_to_web_page(STORE_URL)
	else:
		OS.shell_open(STORE_URL)


## Opens Steam's floating keyboard for a field measured in game-window pixels
func show_text_keyboard(multiline: bool, field_rect: Rect2i) -> bool:
	return steam_enabled and _provider.show_text_keyboard(multiline, field_rect)


func dismiss_text_keyboard() -> void:
	if steam_enabled:
		_provider.dismiss_text_keyboard()


func _on_avatar_loaded(user_id: int, avatar_size: int, avatar_buffer: PackedByteArray) -> void:
	avatar_loaded.emit(user_id, avatar_size, avatar_buffer)


#region Cloud
func is_cloud_enabled() -> bool:
	return steam_enabled and _provider.is_cloud_enabled()


func release_cloud_thread_memory() -> void:
	if steam_enabled:
		_provider.release_cloud_thread_memory()


func cloud_list_files() -> PackedStringArray:
	return _provider.cloud_list_files() if steam_enabled else PackedStringArray()


func cloud_file_write(filename: String, data: PackedByteArray) -> bool:
	if not steam_enabled:
		return false
	return _provider.cloud_file_write(filename, data)


func cloud_file_write_async(filename: String, data: PackedByteArray) -> void:
	_provider.cloud_file_write_async(filename, data)


func cloud_file_exists(filename: String) -> bool:
	if not steam_enabled:
		return false
	return _provider.cloud_file_exists(filename)


func cloud_file_size(filename: String) -> int:
	if not steam_enabled:
		return 0
	return _provider.cloud_file_size(filename)


func cloud_file_read(filename: String, size: int) -> Dictionary:
	if not steam_enabled:
		return { "ret": false, "buf": PackedByteArray() }
	return _provider.cloud_file_read(filename, size)


func cloud_file_read_async(filename: String, size: int) -> void:
	_provider.cloud_file_read_async(filename, size)


func cloud_file_delete(filename: String) -> bool:
	if not steam_enabled:
		return false
	return _provider.cloud_file_delete(filename)


func cloud_file_timestamp(filename: String) -> int:
	if not steam_enabled:
		return 0
	return _provider.cloud_file_timestamp(filename)
#endregion


#region Achievements
func set_achievement(api_name: String) -> bool:
	if not steam_enabled:
		return false
	return _provider.set_achievement(api_name)


func store_stats() -> void:
	if steam_enabled:
		_provider.store_stats()


func get_achievement(api_name: String) -> Dictionary:
	if not steam_enabled:
		return { "ret": false, "achieved": false }
	return _provider.get_achievement(api_name)


func get_achievement_display_attribute(api_name: String, attribute: String) -> String:
	if not steam_enabled:
		return ""
	return _provider.get_achievement_display_attribute(api_name, attribute)


func get_achievement_icon(api_name: String) -> int:
	if not steam_enabled:
		return 0
	return _provider.get_achievement_icon(api_name)


func get_image_size(handle: int) -> Dictionary:
	if not steam_enabled:
		return { "width": 0, "height": 0 }
	return _provider.get_image_size(handle)


func get_image_rgba(handle: int) -> Dictionary:
	if not steam_enabled:
		return { "buffer": PackedByteArray() }
	return _provider.get_image_rgba(handle)
#endregion
