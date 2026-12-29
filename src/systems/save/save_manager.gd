# TODO Refactor to decouple from player spawn
extends Node

## Coordinates playthrough lifecycle, snapshot capture, and autosave scheduling [br]
## Storage, background writes, autosave timing and cloud work are delegated to internal components [br]
## [img]res://docs/diagrams/saving/saving.drawio.png[/img]

## Every system should trigger internal save
signal save_requested(data: SaveData)
signal save_changed(slot_index: int)
signal save_loaded(data: SaveData)
signal active_playthrough_retired
## Reports cloud failures independently of local save success
signal cloud_sync_failed(slot_index: int, operation: CloudSaveSync.Operation)
## Every system should restore defaults for new game
signal reset_requested
signal reset_finished

## Reasons saving is blocked, saving resumes once every requested source is released
enum BlockSource {
	LOADING = 0,
	NEW_GAME = 1,
	STORAGE_UNAVAILABLE = 2,
	WRITING = 3,
	RESPAWNING = 4,
	QUIT = 5,
	DEBUG = 6,
}

var _save_block_sources: Dictionary[BlockSource, bool] = { }
var _repository: SaveRepository
var _writer: BackgroundSaveWriter = BackgroundSaveWriter.new()
var _autosave: AutosaveScheduler = AutosaveScheduler.new()
var _cloud_worker: CloudSyncWorker = CloudSyncWorker.new()
var _game_loader: GameLoadManager = GameLoadManager.new()

var _finishing_local_shutdown: bool = false
var _capture_thumbnail: Callable
var _active_playthrough: int = -1
var _active_unknown_fields: Dictionary[String, Variant] = { }


func _ready() -> void:
	var steam_id: int = SteamWorks.get_user_id()
	_repository = SaveRepository.new(LocalSaveStore.directory_for_account(steam_id))
	_cloud_worker.name = "CloudSyncWorker"
	add_child(_cloud_worker, false, Node.INTERNAL_MODE_BACK)
	_cloud_worker.result_ready.connect(_apply_cloud_result)
	_cloud_worker.sync_failed.connect(cloud_sync_failed.emit)
	_cloud_worker.protection_released.connect(_try_save_automatic)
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
	_autosave.name = "AutosaveScheduler"
	add_child(_autosave, false, Node.INTERNAL_MODE_BACK)
	_autosave.save_due.connect(_try_save_automatic)
	_game_loader.name = "GameLoadManager"
	add_child(_game_loader, false, Node.INTERNAL_MODE_BACK)
	ApplicationStateManager.main_menu_opened.connect(_clear_active_run)

	if not _ensure_save_directory():
		request_save_block(BlockSource.STORAGE_UNAVAILABLE)
		return
	_recover_and_sync_slots()
	get_window().focus_entered.connect(_drop_missing_saves)


func _exit_tree() -> void:
	_writer.shutdown()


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

	var playthrough_id: int = _repository.allocate_playthrough_id(_cloud_worker.has_playthrough_files)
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
	if is_save_blocked() or not _game_loader.is_world_ready():
		return false

	request_save_block(BlockSource.NEW_GAME)
	reset_requested.emit()
	reset_finished.emit()
	_active_playthrough = playthrough_id
	_active_unknown_fields.clear()
	_autosave.clear()
	release_save_block(BlockSource.NEW_GAME)
	return true


func _clear_active_run() -> void:
	_finish_pending_write()
	_active_playthrough = -1
	_active_unknown_fields.clear()
	_autosave.clear()
	_autosave.stop_timer()


## Resolves a playthrough reference after pending autosaves finish
func load_playthrough(playthrough_id: int) -> bool:
	_finish_pending_write()
	if playthrough_id < 0 or is_save_blocked() or _repository.store.is_retired(playthrough_id):
		return false
	var candidates: Array[SaveCatalog.SaveEntry] = _repository.get_playthrough_entries(playthrough_id)

	request_save_block(BlockSource.LOADING)
	var applied: bool = false
	var issues: Array[String] = []
	for entry: SaveCatalog.SaveEntry in candidates:
		var result: SaveReadResult = _repository.try_recovery_candidates(entry.slot_index, playthrough_id, _apply_snapshot)
		issues.append_array(result.issues)
		if result.data != null:
			applied = true
			break
	_report_load_issues(issues)
	release_save_block(BlockSource.LOADING)
	return applied


## Resumes newest playthrough, using its recovery history if needed
func continue_latest_playthrough() -> bool:
	_finish_pending_write()
	var latest: SaveCatalog.SaveEntry = _repository.get_latest_entry()
	return latest != null and load_playthrough(latest.playthrough_id)


## Loads each system from snapshot before switching active playthrough
func load_from_slot(slot_index: int) -> bool:
	_finish_pending_write()
	if is_save_blocked() or not SaveCatalog.is_slot_id(slot_index):
		return false
	var result: SaveReadResult = _repository.get_slot_report(slot_index, _reads_pending_files())
	_report_load_issues(result.issues)
	var data: SaveData = result.data
	if data == null:
		return false
	request_save_block(BlockSource.LOADING)
	var applied: bool = false
	if not _keep_newer_recovery(data):
		_report_load_issues(["%s - Loading would lose newer progress, no autosave slot could keep it" % result.path])
	else:
		applied = _apply_snapshot(data)
		if not applied:
			_report_load_issues(["%s - Gameplay validation rejected snapshot" % result.path])
	release_save_block(BlockSource.LOADING)
	return applied


## Next pause overwrites recovery slot, so progress newer than [param loaded] is copied to timed history first
func _keep_newer_recovery(loaded: SaveData) -> bool:
	var playthrough_id: int = loaded.playthrough_id
	var recovery: SaveData = get_slot_data(SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER))
	if recovery == null or SaveCatalog.compare_snapshot_revisions(recovery, loaded) <= 0:
		return true
	for entry: SaveCatalog.SaveEntry in get_autosaves(playthrough_id):
		if entry.auto_number != SaveCatalog.RECOVERY_NUMBER and entry.modified_at_usec == recovery.save_modified_at_usec:
			return true

	var loaded_slot: int = loaded.get_slot_index()
	recovery.auto_save_number = _repository.next_auto_number(
		playthrough_id,
		func(slot_index: int) -> bool:
			return slot_index != loaded_slot and _can_write_slot(slot_index),
	)
	if recovery.auto_save_number < 1 or not _repository.store.persist_copy(recovery.get_slot_index(), recovery):
		return false
	_publish_write(recovery)
	return true


func _apply_snapshot(data: SaveData) -> bool:
	var playthrough_id: int = data.playthrough_id
	if _repository.store.is_retired(playthrough_id):
		return false
	var applied: bool = _game_loader.apply_save_data(data)
	if applied:
		_active_playthrough = playthrough_id
		_active_unknown_fields = data.unknown_fields.duplicate(true)
		_autosave.clear()
		save_loaded.emit(data)
	return applied


func _report_load_issues(issues: Array[String]) -> void:
	var reported: Dictionary[String, bool] = { }
	for issue: String in issues:
		if not reported.has(issue):
			reported[issue] = true
			push_warning("SaveManager: %s" % issue)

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
	var name_entry: SaveCatalog.SaveEntry = _repository.get_name_entry(playthrough_id)
	var current_name: String = name_entry.display_name if name_entry != null else ""
	if display_name.strip_edges().is_empty():
		display_name = ""
	if display_name == current_name:
		return true
	var name_revision: int = name_entry.display_name_modified_at_usec if name_entry != null else 0

	request_save_block(BlockSource.WRITING)
	var data: SaveData = _repository.store.rename_playthrough_snapshot(slot_index, playthrough_id, display_name, name_revision)
	if data != null:
		_publish_write(data)
	release_save_block(BlockSource.WRITING)
	return data != null


## Returns name shown in save browser
func get_playthrough_display_name(playthrough_id: int) -> String:
	return _repository.get_playthrough_display_name(playthrough_id)


## Commits local retirement before trying to remove Steam copies
func delete_playthrough(playthrough_id: int) -> bool:
	_finish_pending_write()
	if not SaveCatalog.is_playthrough_id(playthrough_id) or is_save_blocked():
		return false
	var latest_slot: int = get_latest_slot(playthrough_id)
	if latest_slot < 0 and not _repository.store.is_retired(playthrough_id):
		return false

	request_save_block(BlockSource.WRITING)
	var retired: bool = _repository.store.remember_retirement(playthrough_id)
	if retired:
		_retire_locally([playthrough_id])
		_cloud_worker.queue_retirement(playthrough_id)
		_cloud_worker.flush()
		save_changed.emit(latest_slot)
	release_save_block(BlockSource.WRITING)
	return retired


func _retire_locally(playthrough_ids: Array[int]) -> void:
	_repository.retire(playthrough_ids)
	if is_active_playthrough(_active_playthrough) and playthrough_ids.has(_active_playthrough):
		_autosave.clear()
		_autosave.stop_timer()
		active_playthrough_retired.emit()


func get_save_directory() -> String:
	return _repository.store.directory


func has_save(slot_index: int) -> bool:
	return get_slot_data(slot_index) != null


## Reads slot data
func get_slot_data(slot_index: int) -> SaveData:
	return _repository.get_slot_data(slot_index, _reads_pending_files())


func has_any_save() -> bool:
	return _repository.has_any_save()


func is_active_playthrough(playthrough_id: int) -> bool:
	return playthrough_id >= 0 and _active_playthrough == playthrough_id


## Lists newest snapshot metadata for each playthrough
func get_browse_entries() -> Array[SaveCatalog.SaveEntry]:
	return _repository.get_browse_entries()


## Lists up to five timed autosaves and the dedicated pause and quit recovery point
func get_autosaves(playthrough_id: int) -> Array[SaveCatalog.SaveEntry]:
	return _repository.get_autosaves(playthrough_id)


## Returns newest saved snapshot ID across all runs or within given playthrough
func get_latest_slot(playthrough_id: int = -1) -> int:
	return _repository.get_latest_slot(playthrough_id)

#endregion


#region Save eligibility and autosave scheduling
## Blocks saving while [param source] is mid-transition (respawn, load...)
func request_save_block(source: BlockSource) -> void:
	_save_block_sources[source] = true


func release_save_block(source: BlockSource) -> void:
	_save_block_sources.erase(source)
	if not is_save_blocked() and (_autosave.is_timed_pending() or _autosave.is_recovery_pending()):
		_try_save_automatic.call_deferred()


func is_save_blocked() -> bool:
	return not _save_block_sources.is_empty()

#endregion


#region Private helpers
## Registers an optional viewport capture that supplies CPU-only WebP encoding work during the save
func configure_thumbnail_capture(capture: Callable) -> void:
	_capture_thumbnail = capture


## Persists any pending snapshot and remaining gameplay changes before cloud shutdown
func save_for_quit() -> void:
	if _finishing_local_shutdown:
		return
	_finishing_local_shutdown = true
	_finish_pending_write()
	if _autosave.is_timed_pending() and _can_save() and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		var auto_number: int = _get_next_auto_number()
		if auto_number > 0:
			_autosave.set_timed_pending(false)
			var auto_data: SaveData = _capture_autosave(auto_number)
			_persist_and_publish_slot(auto_data.get_slot_index(), auto_data)
	_autosave.clear()
	if _can_save():
		var recovery_number: int = _get_recovery_number()
		if recovery_number > 0:
			request_save_block(BlockSource.WRITING)
			var recovery_data: SaveData = _capture_autosave(recovery_number)
			if _repository.store.persist(recovery_data.get_slot_index(), recovery_data, true):
				_publish_write(recovery_data)
			release_save_block(BlockSource.WRITING)
	_finishing_local_shutdown = false


func _try_save_automatic() -> void:
	if ApplicationStateManager.is_quitting() or _finishing_local_shutdown:
		return
	# Leaving run drops pending recovery, so newest progress cannot wait behind older write
	if _autosave.is_recovery_pending():
		_finish_pending_write()
	if _writer.is_busy() or not _can_save():
		return
	if _autosave.is_recovery_pending():
		var number: int = _get_recovery_number()
		if number > 0:
			_autosave.consume_recovery()
			_start_background_write(number, false)
	elif _autosave.is_timed_pending() and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		var number: int = _get_next_auto_number()
		_autosave.set_timed_pending(number < 1)
		_start_background_write(number, true)


func _capture_autosave(number: int) -> SaveData:
	var data: SaveData = _build_save_data(number)
	var latest: SaveCatalog.SaveEntry = _repository.get_latest_entry(_active_playthrough)
	if latest != null:
		data.save_modified_at_usec = latest.modified_at_usec
	var name_entry: SaveCatalog.SaveEntry = _repository.get_name_entry(_active_playthrough)
	if name_entry != null:
		data.display_name = name_entry.display_name
		data.display_name_modified_at_usec = name_entry.display_name_modified_at_usec
	return data


func _start_background_write(number: int, restart_timer: bool) -> void:
	if number < 1:
		if restart_timer:
			_autosave.restart_timer()
		return
	request_save_block(BlockSource.WRITING)
	var data: SaveData = _capture_autosave(number).duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var encode: Callable = _capture_thumbnail.call() if _capture_thumbnail.is_valid() else Callable()
	_writer.start(_repository.store, data, encode, _on_autosave_written.bind(restart_timer))


func _on_autosave_written(data: SaveData, persisted: bool, restart_timer: bool) -> void:
	if persisted:
		_publish_write(data)
	if restart_timer and not _repository.store.is_retired(_active_playthrough):
		_autosave.restart_timer()
	release_save_block(BlockSource.WRITING)


func _finish_pending_write() -> void:
	_writer.wait()


## Pending files are only read while no background write can be replacing them
func _reads_pending_files() -> bool:
	return not _writer.is_busy()

#endregion


#region Snapshot capture and publishing
# Superseded manual save requests
func _write_recovery() -> int:
	var number: int = _get_recovery_number()
	if number < 1:
		return -1
	request_save_block(BlockSource.WRITING)
	var data: SaveData = _capture_autosave(number)
	var persisted: bool = _persist_and_publish_slot(data.get_slot_index(), data, true)
	release_save_block(BlockSource.WRITING)
	return data.get_slot_index() if persisted else -1


func _can_save(starting_playthrough: bool = false) -> bool:
	if _active_playthrough < 0 or _repository.store.is_retired(_active_playthrough) or is_save_blocked():
		return false
	if not starting_playthrough and not ApplicationStateManager.has_active_run():
		return false
	return _game_loader.can_capture()


func _can_write_slot(slot_index: int) -> bool:
	if _cloud_worker.is_protected(slot_index):
		_cloud_worker.queue_slot(slot_index)
		_cloud_worker.flush()
		return false
	return not _repository.store.has_future_snapshot(slot_index)


func _get_recovery_number() -> int:
	var slot_index: int = SaveCatalog.auto_slot_id(_active_playthrough, SaveCatalog.RECOVERY_NUMBER)
	return SaveCatalog.RECOVERY_NUMBER if _can_write_slot(slot_index) else _get_next_auto_number()


func _get_next_auto_number() -> int:
	return _repository.next_auto_number(_active_playthrough, _can_write_slot)


func _persist_and_publish_slot(slot_index: int, data: SaveData, reuse_unchanged_primary: bool = false) -> bool:
	if not _can_write_slot(slot_index) or not _repository.store.persist(slot_index, data, reuse_unchanged_primary):
		return false
	_publish_write(data)
	return true


func _publish_write(data: SaveData) -> void:
	_repository.index_snapshot(data)
	_cloud_worker.queue_slot(data.get_slot_index())
	_cloud_worker.flush()
	save_changed.emit(data.get_slot_index())


func _build_save_data(auto_number: int) -> SaveData:
	var data: SaveData = SaveData.new()
	data.auto_save_number = auto_number
	data.playthrough_id = _active_playthrough
	data.unknown_fields = _active_unknown_fields.duplicate(true)
	data.save_timestamp = int(Time.get_unix_time_from_system())
	data.play_time_seconds = ApplicationStateManager.get_play_time()

	save_requested.emit(data)

	return data

#endregion


#region Storage coordination
func _recover_and_sync_slots() -> void:
	var remote_files: PackedStringArray = _cloud_worker.list_files()
	if not _repository.store.load_retirements():
		push_error("%s could not load playthrough retirements in %s" % [name, _repository.store.directory])
		request_save_block(BlockSource.STORAGE_UNAVAILABLE)
		return
	var retirements: Array[int] = _repository.store.retired_playthrough_ids()
	if not retirements.is_empty():
		_retire_locally(retirements)
	for playthrough_id: int in retirements:
		_cloud_worker.queue_retirement(playthrough_id)
	var remote_slots: Array[int] = _cloud_worker.discover_slots(remote_files)
	for slot_index: int in _repository.recover_slots(remote_slots, _reads_pending_files()):
		_cloud_worker.queue_slot(slot_index)
	_cloud_worker.flush()


func _ensure_save_directory() -> bool:
	var error: Error = DirAccess.make_dir_recursive_absolute(_repository.store.directory)
	if error != OK:
		push_error("%s could not create save directory (%d)" % [name, error])
	return error == OK


## Players can delete saves in file manager while game runs, so catalog is checked when window regains focus
func _drop_missing_saves() -> void:
	if not _ensure_save_directory():
		return
	for slot_index: int in _repository.drop_missing_slots():
		save_changed.emit(slot_index)


func _index_slot(slot_index: int) -> void:
	_repository.index_slot(slot_index, _reads_pending_files())


func _apply_cloud_result(result: CloudSaveSync.SyncResult) -> void:
	var changed: Array[int] = []
	var retire_locally: Array[int] = []
	for playthrough_id: int in result.retired:
		var latest_slot: int = get_latest_slot(playthrough_id)
		if _repository.store.is_retired(playthrough_id):
			retire_locally.append(playthrough_id)
		else:
			_repository.unlist_playthrough(playthrough_id)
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

#endregion


#region Cloud work
## Replaces idle cloud backend and returns previous backend for restoration
func configure_cloud_backend(backend: CloudSaveBackend) -> CloudSaveBackend:
	return _cloud_worker.configure(_repository.store, backend)


func has_cloud_backend() -> bool:
	return _cloud_worker.is_configured()


## Waits for queued Steam cache writes
func wait_for_cloud_writes() -> void:
	await _cloud_worker.wait_for_writes()


## Gives cloud cache writes a short grace period before process exit. Startup retries committed saves and retirement markers
func finish_cloud_shutdown(timeout_seconds: float = CloudSyncWorker.SHUTDOWN_TIMEOUT) -> void:
	await _cloud_worker.finish_shutdown(timeout_seconds)

#endregion
