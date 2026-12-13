# TODO Refactor to decouple from player spawn
extends Node

## Coordinates playthrough lifecycle, snapshot capture, and autosave scheduling [br]
## [img]res://docs/diagrams/saving/saving.drawio.png[/img]

## Every system should trigger internal save
signal save_requested(data: SaveData)
signal save_changed(slot_index: int)
signal save_loaded(data: SaveData)
signal active_playthrough_retired
## Reports cloud failures independently of local save success
signal cloud_sync_failed(slot_index: int, operation: CloudSaveSync.Operation)
signal _cloud_writes_finished
signal _cloud_shutdown_aborted
signal _local_write_finished
## Every system should restore defaults for new game
signal reset_requested
signal reset_finished

const AUTO_SAVE_INTERVAL: float = 300.0
const CLOUD_SHUTDOWN_TIMEOUT: float = 2.0
const LOADING: StringName = &"loading"
const NEW_GAME: StringName = &"new_game"
const STORAGE_UNAVAILABLE: StringName = &"storage_unavailable"
const WRITING: StringName = &"writing"

var _save_block_sources: Dictionary[StringName, bool] = { }
var _store: LocalSaveStore
var _catalog: SaveCatalog = SaveCatalog.new()
var _cloud: CloudSaveSync
var _crypto: Crypto = Crypto.new()

var _auto_timer: Timer
var _auto_pending: bool = false
var _recovery_pending: bool = false
var _write_thread: Thread
var _restart_timer_after_write: bool = false
var _finishing_local_shutdown: bool = false
var _pending_snapshot: SaveData
var _capture_thumbnail: Callable
var _active_playthrough: int = -1
var _cloud_thread: Thread
var _pending_cloud_slots: Dictionary[int, bool] = { }
var _pending_cloud_retirements: Dictionary[int, bool] = { }


func _ready() -> void:
	var steam_id: int = SteamWorks.get_user_id()
	_store = LocalSaveStore.new(LocalSaveStore.directory_for_account(steam_id))
	# This is used so save manager doesn't care about cloud
	var backend: CloudSaveBackend
	if steam_id > 0:
		backend = SteamCloudSaveBackend.new()
	else:
		backend = NullCloudSaveBackend.new()
	configure_cloud_backend(backend)

	process_mode = Node.PROCESS_MODE_ALWAYS
	var thumbnail_capture: SaveThumbnailCapture = SaveThumbnailCapture.new()
	add_child(thumbnail_capture, false, Node.INTERNAL_MODE_BACK)
	configure_thumbnail_capture(thumbnail_capture.capture_encoder)
	var directory_error: Error = DirAccess.make_dir_recursive_absolute(_store.directory)
	if directory_error != OK:
		push_error("%s could not create save directory (%d)" % [name, directory_error])
		request_save_block(STORAGE_UNAVAILABLE)
		_setup_auto_save_timer()
		ApplicationStateManager.gameplay_paused.connect(_on_gameplay_paused)
		ApplicationStateManager.main_menu_opened.connect(_clear_active_run)
		return
	_recover_and_sync_slots()
	_setup_auto_save_timer()

	# Saves to dedicated recovery slot upon pause and quit
	ApplicationStateManager.gameplay_paused.connect(_on_gameplay_paused)
	ApplicationStateManager.main_menu_opened.connect(_clear_active_run)


func _exit_tree() -> void:
	if _write_thread != null:
		_write_thread.wait_to_finish()
		_write_thread = null
	if _cloud_thread != null:
		_cloud.cancel_background_io()
		_cloud_thread.wait_to_finish()
		_cloud_thread = null


#region Playthrough lifecycle
## Saves active playthrough before starting a new one with its own recovery snapshot
func start_new_playthrough() -> bool:
	var state: ApplicationStateManager.GameState = ApplicationStateManager.get_current_state()
	if state != ApplicationStateManager.GameState.MAIN_MENU and state != ApplicationStateManager.GameState.SAVE_MENU:
		return false

	var previous_slot: int = -1
	if ApplicationStateManager.has_active_run():
		_finish_pending_write()
		if not _can_save():
			return false
		previous_slot = _write_recovery()
		if previous_slot < 0:
			return false

	var playthrough_id: int = _allocate_playthrough_id()
	if playthrough_id < 0 or not _reset_playthrough(playthrough_id):
		return false
	if not _can_save(true) or _write_recovery() < 0:
		if previous_slot < 0:
			_clear_active_run()
		elif not load_from_slot(previous_slot):
			ApplicationStateManager.request_main_menu()
		return false
	ApplicationStateManager.request_play_from_save()
	return true


func _reset_playthrough(playthrough_id: int) -> bool:
	_finish_pending_write()
	if is_save_blocked():
		return false
	var player: PlayerEntity = get_tree().get_first_node_in_group(Groups.PLAYERS)
	if player == null or not player.is_node_ready():
		return false

	request_save_block(NEW_GAME)
	reset_requested.emit()
	reset_finished.emit()
	_active_playthrough = playthrough_id
	_auto_pending = false
	_recovery_pending = false
	release_save_block(NEW_GAME)
	return true


func _clear_active_run() -> void:
	_finish_pending_write()
	_active_playthrough = -1
	_auto_pending = false
	_recovery_pending = false
	_auto_timer.stop()


## Resolves a playthrough reference after pending autosaves finish
func load_playthrough(playthrough_id: int) -> bool:
	_finish_pending_write()
	if playthrough_id < 0 or is_save_blocked() or _store.is_retired(playthrough_id):
		return false
	var candidates: Array[SaveCatalog.SaveEntry] = _catalog.get_playthrough_entries(playthrough_id)

	request_save_block(LOADING)
	var applied: bool = false
	for entry: SaveCatalog.SaveEntry in candidates:
		if _try_load_recovery(entry.slot_index, playthrough_id):
			applied = true
			break
	release_save_block(LOADING)
	return applied


## Resumes newest playthrough, using its recovery history if needed
func continue_latest_playthrough() -> bool:
	_finish_pending_write()
	var latest: SaveCatalog.SaveEntry = _catalog.get_latest_entry()
	return latest != null and load_playthrough(latest.playthrough_id)


func _try_load_recovery(slot_index: int, playthrough_id: int) -> bool:
	var primary: LocalSaveStore.SlotSnapshot = _store.read_slot(slot_index)
	if primary != null and SaveCatalog.playthrough_id_for(primary.data) == playthrough_id and _apply_snapshot(primary.data):
		return true
	for path: String in _store.backup_paths(slot_index):
		if primary != null and path == primary.path:
			continue
		var snapshot: LocalSaveStore.SlotSnapshot = LocalSaveStore.read_snapshot(path, slot_index)
		if snapshot != null and SaveCatalog.playthrough_id_for(snapshot.data) == playthrough_id and _apply_snapshot(snapshot.data):
			return true
	return false


## Loads each system from snapshot before switching active playthrough
func load_from_slot(slot_index: int) -> bool:
	_finish_pending_write()
	if is_save_blocked() or not SaveCatalog.is_slot_id(slot_index):
		return false
	var data: SaveData = get_slot_data(slot_index)
	if data == null:
		return false
	request_save_block(LOADING)
	var applied: bool = _apply_snapshot(data)
	release_save_block(LOADING)
	return applied


func _apply_snapshot(data: SaveData) -> bool:
	var playthrough_id: int = SaveCatalog.playthrough_id_for(data)
	if _store.is_retired(playthrough_id) or not SaveMigration.upgrade(data):
		return false
	var applied: bool = GameLoadManager.apply_save_data(data)
	if applied:
		_active_playthrough = playthrough_id
		_auto_pending = false
		_recovery_pending = false
		save_loaded.emit(data)
	return applied

#endregion


#region Save commands and queries
## Updates a playthrough's name while preserving capture time and gameplay state
func rename_playthrough(playthrough_id: int, display_name: String) -> bool:
	_finish_pending_write()
	if not SaveCatalog.is_playthrough_id(playthrough_id) or is_save_blocked():
		return false
	var slot_index: int = get_latest_slot(playthrough_id)
	if slot_index < 0 or not _can_write_slot(slot_index):
		return false
	var name_entry: SaveCatalog.SaveEntry = _catalog.get_name_entry(playthrough_id)
	var current_name: String = name_entry.display_name if name_entry != null else ""
	if display_name.strip_edges().is_empty():
		display_name = ""
	if display_name == current_name:
		return true
	var name_revision: int = name_entry.display_name_modified_at_usec if name_entry != null else 0

	request_save_block(WRITING)
	var data: SaveData = _store.rename_playthrough_snapshot(slot_index, playthrough_id, display_name, name_revision)
	if data != null:
		_publish_write(data)
	release_save_block(WRITING)
	return data != null


## Returns name shown in save browser, including legacy names
func get_playthrough_display_name(playthrough_id: int) -> String:
	var entry: SaveCatalog.SaveEntry = _catalog.get_name_entry(playthrough_id)
	return entry.display_name if entry != null else ""


## Commits local retirement before trying to remove Steam copies
func delete_playthrough(playthrough_id: int) -> bool:
	_finish_pending_write()
	if not SaveCatalog.is_playthrough_id(playthrough_id) or is_save_blocked():
		return false
	var latest_slot: int = get_latest_slot(playthrough_id)
	if latest_slot < 0 and not _store.is_retired(playthrough_id):
		return false

	request_save_block(WRITING)
	var retired: bool = _store.remember_retirement(playthrough_id)
	if retired:
		_retire_locally([playthrough_id])
		if has_cloud_backend():
			_pending_cloud_retirements[playthrough_id] = true
			_start_cloud_work()
		save_changed.emit(latest_slot)
	release_save_block(WRITING)
	return retired


func _retire_locally(playthrough_ids: Array[int]) -> void:
	for playthrough_id: int in playthrough_ids:
		_catalog.retire_playthrough(playthrough_id)
	for slot_index: int in _store.remove_retired_snapshots(playthrough_ids):
		_index_slot(slot_index)
	if is_active_playthrough(_active_playthrough) and playthrough_ids.has(_active_playthrough):
		_auto_pending = false
		_recovery_pending = false
		if _auto_timer != null:
			_auto_timer.stop()
		active_playthrough_retired.emit()


func get_save_directory() -> String:
	return _store.directory


func has_save(slot_index: int) -> bool:
	return get_slot_data(slot_index) != null


func get_slot_data(slot_index: int) -> SaveData:
	if not SaveCatalog.is_slot_id(slot_index):
		return null
	var snapshot: LocalSaveStore.SlotSnapshot = _store.read_slot(slot_index, _write_thread == null)
	return snapshot.data if snapshot != null and not _store.is_retired(SaveCatalog.playthrough_id_for(snapshot.data)) else null


func has_any_save() -> bool:
	return _catalog.has_entries()


func is_active_playthrough(playthrough_id: int) -> bool:
	return playthrough_id >= 0 and _active_playthrough == playthrough_id


## Lists newest snapshot metadata for each playthrough
func get_browse_entries() -> Array[SaveCatalog.SaveEntry]:
	return _catalog.get_browse_entries()


## Lists up to five timed autosaves and the dedicated pause and quit recovery point
func get_autosaves(playthrough_id: int) -> Array[SaveCatalog.SaveEntry]:
	return _catalog.get_autosaves(playthrough_id)


## Returns newest saved snapshot ID across all runs or within given playthrough
func get_latest_slot(playthrough_id: int = -1) -> int:
	var entry: SaveCatalog.SaveEntry = _catalog.get_latest_entry(playthrough_id)
	return entry.slot_index if entry != null else -1

#endregion


#region Save eligibility and autosave scheduling
## Blocks saving while [param source] is mid-transition (respawn, load...)
func request_save_block(source: StringName) -> void:
	_save_block_sources[source] = true


func release_save_block(source: StringName) -> void:
	_save_block_sources.erase(source)
	if not is_save_blocked() and (_auto_pending or _recovery_pending):
		_try_save_automatic.call_deferred()


func is_save_blocked() -> bool:
	return not _save_block_sources.is_empty()

#endregion


#region Private helpers
func _on_auto_save() -> void:
	_auto_pending = true
	_try_save_automatic()


func _on_gameplay_paused() -> void:
	_recovery_pending = true
	_try_save_automatic()


## Registers an optional viewport capture that supplies CPU-only WebP encoding work during the save
func configure_thumbnail_capture(capture: Callable) -> void:
	_capture_thumbnail = capture


## Persists any pending snapshot and remaining gameplay changes before cloud shutdown
func save_for_quit() -> void:
	if _finishing_local_shutdown:
		return
	_finishing_local_shutdown = true
	_finish_pending_write()
	if _auto_pending and _can_save() and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		var auto_number: int = _get_next_auto_number()
		if auto_number > 0:
			_auto_pending = false
			var auto_data: SaveData = _capture_autosave(auto_number)
			_persist_and_publish_slot(auto_data.slot_index, auto_data)
	_auto_pending = false
	_recovery_pending = false
	if _can_save():
		var recovery_number: int = _get_recovery_number()
		if recovery_number > 0:
			request_save_block(WRITING)
			var recovery_data: SaveData = _capture_autosave(recovery_number)
			if _store.persist(recovery_data.slot_index, recovery_data, true):
				_publish_write(recovery_data)
			release_save_block(WRITING)
	_finishing_local_shutdown = false


func _try_save_automatic() -> void:
	if ApplicationStateManager.is_quitting() or _finishing_local_shutdown or _pending_snapshot != null or not _can_save():
		return
	if _recovery_pending:
		var number: int = _get_recovery_number()
		if number > 0:
			_recovery_pending = false
			_start_background_write(number, false)
	elif _auto_pending and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		var number: int = _get_next_auto_number()
		_auto_pending = number < 1
		_start_background_write(number, true)


func _capture_autosave(number: int) -> SaveData:
	var data: SaveData = _build_save_data(SaveCatalog.auto_slot_id(_active_playthrough, number), number)
	var latest: SaveCatalog.SaveEntry = _catalog.get_latest_entry(_active_playthrough)
	if latest != null:
		data.save_modified_at_usec = latest.modified_at_usec
	var name_entry: SaveCatalog.SaveEntry = _catalog.get_name_entry(_active_playthrough)
	if name_entry != null:
		data.display_name = name_entry.display_name
		data.display_name_modified_at_usec = name_entry.display_name_modified_at_usec
	return data


func _start_background_write(number: int, restart_timer: bool) -> void:
	if number < 1:
		if restart_timer:
			_auto_timer.start()
		return
	request_save_block(WRITING)
	var data: SaveData = _capture_autosave(number).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	_pending_snapshot = data
	_restart_timer_after_write = restart_timer
	var encode: Callable = _capture_thumbnail.call() if _capture_thumbnail.is_valid() else Callable()
	if not OS.has_feature("web"):
		var thread: Thread = Thread.new()
		if thread.start(_run_write.bind(_store, data, encode, _on_background_write_finished)) == OK:
			_write_thread = thread
			return
	_complete_pending_write(_run_write(_store, data, encode, Callable()))


static func _run_write(store: LocalSaveStore, data: SaveData, encode: Callable, completed: Callable) -> bool:
	if encode.is_valid():
		data.thumbnail_webp = encode.call()
	var persisted: bool = store.persist(data.slot_index, data)
	if completed.is_valid():
		completed.call_deferred(data)
	return persisted


func _on_background_write_finished(data: SaveData) -> void:
	if _pending_snapshot == data:
		_finish_pending_write()


func _finish_pending_write() -> void:
	if _write_thread == null:
		return
	var persisted: bool = _write_thread.wait_to_finish()
	_write_thread = null
	_complete_pending_write(persisted)


func _complete_pending_write(persisted: bool) -> void:
	var data: SaveData = _pending_snapshot
	var restart_timer: bool = _restart_timer_after_write
	_pending_snapshot = null
	if persisted:
		_publish_write(data)
	_finish_autosave(restart_timer)
	_local_write_finished.emit()


func _finish_autosave(restart_timer: bool) -> void:
	if restart_timer and not _store.is_retired(_active_playthrough):
		_auto_timer.start()
	release_save_block(WRITING)


func _setup_auto_save_timer() -> void:
	_auto_timer = Timer.new()
	_auto_timer.name = "AutoSaveTimer"
	_auto_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_auto_timer.one_shot = true
	_auto_timer.ignore_time_scale = true
	_auto_timer.wait_time = AUTO_SAVE_INTERVAL
	_auto_timer.timeout.connect(_on_auto_save)
	add_child(_auto_timer)

	ApplicationStateManager.gameplay_started.connect(_auto_timer.start)
	ApplicationStateManager.gameplay_resumed.connect(_try_save_automatic)

#endregion


#region Snapshot capture and publishing
# Superseded manual save requests
func _write_recovery() -> int:
	var number: int = _get_recovery_number()
	if number < 1:
		return -1
	request_save_block(WRITING)
	var data: SaveData = _capture_autosave(number)
	var persisted: bool = _persist_and_publish_slot(data.slot_index, data, true)
	release_save_block(WRITING)
	return data.slot_index if persisted else -1


func _can_save(starting_playthrough: bool = false) -> bool:
	if _active_playthrough < 0 or _store.is_retired(_active_playthrough) or is_save_blocked():
		return false
	if not starting_playthrough and not ApplicationStateManager.has_active_run():
		return false

	# TODO Instead of blocking save, if player saved with health = 0 it should simulate a respawn and graciously respawn upon load
	# TODO Decouple from player
	var player: PlayerEntity = get_tree().get_first_node_in_group(Groups.PLAYERS)
	return player != null and player.is_node_ready() and player.health != null and player.health.current_health > 0


func _can_write_slot(slot_index: int) -> bool:
	if _cloud.is_protected(slot_index):
		_queue_cloud_slot(slot_index)
		return false
	return not _store.has_future_snapshot(slot_index)


func _get_recovery_number() -> int:
	var slot_index: int = SaveCatalog.auto_slot_id(_active_playthrough, SaveCatalog.RECOVERY_NUMBER)
	return SaveCatalog.RECOVERY_NUMBER if _can_write_slot(slot_index) else _get_next_auto_number()


func _get_next_auto_number() -> int:
	return _catalog.next_auto_number(_active_playthrough, _can_write_slot)


func _persist_and_publish_slot(slot_index: int, data: SaveData, reuse_unchanged_primary: bool = false) -> bool:
	if not _can_write_slot(slot_index) or not _store.persist(slot_index, data, reuse_unchanged_primary):
		return false
	_publish_write(data)
	return true


func _publish_write(data: SaveData) -> void:
	_index_snapshot(data)
	_queue_cloud_slot(data.slot_index)
	save_changed.emit(data.slot_index)


func _build_save_data(slot_index: int, auto_number: int) -> SaveData:
	var data: SaveData = SaveData.new()
	data.save_version = SaveData.CURRENT_VERSION
	data.slot_index = slot_index
	data.is_auto_save = auto_number > 0
	data.auto_save_number = auto_number
	data.playthrough_id = _active_playthrough
	data.save_timestamp = int(Time.get_unix_time_from_system())
	data.play_time_seconds = ApplicationStateManager.get_play_time()

	save_requested.emit(data)

	return data

#endregion


#region Storage coordination
func _allocate_playthrough_id() -> int:
	for _attempt: int in range(1024):
		var bytes: PackedByteArray = _crypto.generate_random_bytes(8)
		var raw: int = bytes.decode_u64(0) if bytes.size() == 8 else ResourceUID.create_id()
		var playthrough_id: int = SaveCatalog.FIRST_NEW_SLOT + (raw & 0x0000ffffffffffff) * SaveCatalog.SLOT_STRIDE
		if (
			SaveCatalog.is_playthrough_id(playthrough_id) and _catalog.get_latest_entry(playthrough_id) == null
			and not _store.is_retired(playthrough_id) and not _store.has_playthrough_files(playthrough_id)
			and not _cloud.has_playthrough_files(playthrough_id)
		):
			return playthrough_id
	push_error("SaveManager: could not allocate persistent save ID in " + name)
	assert(false, "Could not allocate persistent save ID in " + name)
	return -1


func _recover_and_sync_slots() -> void:
	var cloud_configured: bool = has_cloud_backend()
	var remote_files: PackedStringArray = _cloud.list_files()
	if not _store.load_retirements():
		push_error("%s could not load playthrough retirements in %s" % [name, _store.directory])
		request_save_block(STORAGE_UNAVAILABLE)
		return
	var retirements: Array[int] = _store.retired_playthrough_ids()
	if not retirements.is_empty():
		_retire_locally(retirements)
	if cloud_configured:
		for playthrough_id: int in retirements:
			_pending_cloud_retirements[playthrough_id] = true
	var slots: Array[int] = _store.discover_slots()
	for slot_index: int in _cloud.discover_slots(remote_files):
		if not slots.has(slot_index):
			slots.append(slot_index)
	for slot_index: int in slots:
		var recovered: bool = _store.recover(slot_index)
		_index_slot(slot_index)
		if recovered and cloud_configured:
			_pending_cloud_slots[slot_index] = true
	_start_cloud_work()


func _index_slot(slot_index: int) -> void:
	var snapshot: LocalSaveStore.SlotSnapshot = _store.read_slot(slot_index, _write_thread == null)
	if snapshot != null:
		_index_snapshot(snapshot.data)
	else:
		_catalog.erase_slot(slot_index)


func _index_snapshot(data: SaveData) -> void:
	if data.save_version <= SaveData.CURRENT_VERSION and not _store.is_retired(SaveCatalog.playthrough_id_for(data)):
		_catalog.index_snapshot(data)
	else:
		_catalog.erase_slot(data.slot_index)


func _sync_cloud_slot(slot_index: int) -> void:
	_apply_cloud_result(_cloud.sync_slot(slot_index))


func _apply_cloud_result(result: CloudSaveSync.SyncResult) -> void:
	var changed: Array[int] = []
	var retire_locally: Array[int] = []
	for playthrough_id: int in result.retired:
		var latest_slot: int = get_latest_slot(playthrough_id)
		if _store.is_retired(playthrough_id):
			retire_locally.append(playthrough_id)
		else:
			_catalog.retire_playthrough(playthrough_id)
		if latest_slot >= 0:
			changed.append(latest_slot)
	if not retire_locally.is_empty():
		_retire_locally(retire_locally)
	for slot_index: int in result.installed:
		_index_slot(slot_index)
		if not changed.has(slot_index):
			changed.append(slot_index)
	for slot_index: int in changed:
		save_changed.emit(slot_index)
	_report_cloud_failures(result.failures)


func _report_cloud_failures(failures: Array[CloudSaveSync.Failure]) -> void:
	for failure: CloudSaveSync.Failure in failures:
		var operation_name: String = CloudSaveSync.Operation.keys()[failure.operation]
		print("SaveManager: cloud %s failed for slot %d" % [operation_name, failure.slot_index])
		cloud_sync_failed.emit(failure.slot_index, failure.operation)

#endregion


#region Cloud work
## Replaces idle cloud backend and returns previous backend for restoration
func configure_cloud_backend(backend: CloudSaveBackend) -> CloudSaveBackend:
	assert(_cloud_thread == null, "Cannot replace cloud backend during background work in " + name)
	var previous: CloudSaveBackend = _cloud.backend if _cloud != null else null
	_cloud = CloudSaveSync.new(_store, backend)
	return previous


func has_cloud_backend() -> bool:
	return _cloud.is_configured()


## Waits for queued Steam cache writes
func wait_for_cloud_writes() -> void:
	if _cloud_thread != null:
		await _cloud_writes_finished


## Gives cloud cache writes a short grace period before process exit. Startup retries committed saves and retirement markers
func finish_cloud_shutdown(timeout_seconds: float = CLOUD_SHUTDOWN_TIMEOUT) -> void:
	if _cloud_thread == null:
		return
	var deadline: SceneTreeTimer = get_tree().create_timer(timeout_seconds, true, false, true)
	deadline.timeout.connect(_stop_cloud_work, CONNECT_ONE_SHOT)
	await _wait_for_cloud_shutdown(deadline)
	if deadline.timeout.is_connected(_stop_cloud_work):
		deadline.timeout.disconnect(_stop_cloud_work)


func _wait_for_cloud_shutdown(deadline: SceneTreeTimer) -> void:
	var finished: Array[bool] = [false]
	var resume: Callable = func() -> void:
		if not finished[0]:
			finished[0] = true
			_cloud_shutdown_aborted.emit()
	_cloud_writes_finished.connect(resume, CONNECT_ONE_SHOT)
	deadline.timeout.connect(resume, CONNECT_ONE_SHOT)
	await _cloud_shutdown_aborted
	if _cloud_writes_finished.is_connected(resume):
		_cloud_writes_finished.disconnect(resume)
	if deadline.timeout.is_connected(resume):
		deadline.timeout.disconnect(resume)


func _stop_cloud_work() -> void:
	_cloud.cancel_background_io()
	_pending_cloud_slots.clear()
	_pending_cloud_retirements.clear()


func _queue_cloud_slot(slot_index: int) -> void:
	if not has_cloud_backend() or _cloud.is_cancelled():
		return
	_pending_cloud_slots[slot_index] = true
	_start_cloud_work()


func _start_cloud_work() -> void:
	if _cloud_thread != null or _cloud.is_cancelled():
		return
	var slots: Array[int] = _pending_cloud_slots.keys()
	var retirements: Array[int] = _pending_cloud_retirements.keys()
	if slots.is_empty() and retirements.is_empty():
		return
	_pending_cloud_slots.clear()
	_pending_cloud_retirements.clear()
	var thread: Thread = Thread.new()
	if thread.start(_run_cloud_work.bind(_cloud, slots, retirements, _on_cloud_work_finished)) == OK:
		_cloud_thread = thread
		return
	var failures: Array[CloudSaveSync.Failure] = []
	for slot_index: int in slots:
		failures.append(CloudSaveSync.Failure.new(slot_index, CloudSaveSync.Operation.UPLOAD))
	for playthrough_id: int in retirements:
		failures.append(CloudSaveSync.Failure.new(playthrough_id, CloudSaveSync.Operation.DELETE))
	_report_cloud_failures(failures)


static func _run_cloud_work(cloud: CloudSaveSync, slots: Array[int], retirements: Array[int], completed: Callable) -> Array[CloudSaveSync.SyncResult]:
	var retirement_result: CloudSaveSync.SyncResult = cloud.reconcile_retirements(not retirements.is_empty())
	var results: Array[CloudSaveSync.SyncResult] = [retirement_result]
	if retirement_result.retirements_ready:
		cloud.set_batch_retirements_reconciled(true)
		for slot_index: int in slots:
			if cloud.is_cancelled():
				break
			results.append(cloud.sync_slot(slot_index))
		cloud.set_batch_retirements_reconciled(false)
	cloud.finish_background_io()
	completed.call_deferred()
	return results


func _on_cloud_work_finished() -> void:
	var results: Array[CloudSaveSync.SyncResult] = _cloud_thread.wait_to_finish()
	var protection_released: bool = false
	for result: CloudSaveSync.SyncResult in results:
		_apply_cloud_result(result)
		protection_released = protection_released or result.protection_released
		if result.retry_slot >= 0 and not _cloud.is_cancelled():
			_pending_cloud_slots[result.retry_slot] = true
	_cloud_thread = null
	_start_cloud_work()
	if protection_released:
		_try_save_automatic()
	if _cloud_thread == null:
		_cloud_writes_finished.emit()

#endregion
