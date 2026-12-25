# TODO Improve fail safety, add check slot path and slots
extends ProjectTest

## Verifies disk recovery and Steam sync against isolated fixtures

signal _download_started

## Text resource snapshot layout of first released build
const FIRST_RELEASE_SNAPSHOT: String = "[gd_resource type=\"Resource\" format=3]\n[resource]\n"
const PLAYTHROUGH_A: int = 104
const PLAYTHROUGH_B: int = 112


class FakeSteamTransfers:
	extends Node

	signal write_started

	var synchronous_writes: Array[String] = []
	var synchronous_reads: Array[String] = []


	func is_cloud_enabled() -> bool:
		return true


	func cloud_file_write(filename: String, _bytes: PackedByteArray) -> bool:
		synchronous_writes.append(filename)
		return true


	func cloud_file_write_async(_filename: String, _bytes: PackedByteArray) -> void:
		write_started.emit()


	func cloud_file_exists(_filename: String) -> bool:
		return true


	func cloud_file_size(_filename: String) -> int:
		return "snapshot".length()


	func cloud_file_read(filename: String, _size: int) -> Dictionary:
		synchronous_reads.append(filename)
		return { "ret": true, "buf": "snapshot".to_utf8_buffer() }


var _slot_backups: Dictionary[String, PackedByteArray] = { }
var _cloud_failures: Array[CloudSaveSync.Operation] = []
var _slot_a: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_A, 1)
var _slot_b: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_B, 1)


func run_tests() -> void:
	var fake_backend: FakeCloudBackend = FakeCloudBackend.new()
	var original_backend: CloudSaveBackend = SaveManager.configure_cloud_backend(fake_backend)

	SaveManager.cloud_sync_failed.connect(_on_cloud_sync_failed)
	_backup_slot(_slot_a)
	_backup_slot(_slot_b)

	_test_has_save_and_get_slot_data()
	_test_reads_uncached()
	_test_recover_backups_and_interrupted_saves()
	_test_recover_interrupted_downloads()
	_test_backup_rotation()
	_test_clock_rollback()
	_test_cloud_recovers_newer_primary(false)
	_test_cloud_recovers_newer_primary(true)
	_test_download_rejects_concurrent_write()
	_test_retirement_rejects_staged_downloads()
	_test_local_retirement_index()
	_test_local_retirement_index_recovery()
	_test_standalone_retirement_index()
	await _test_background_sync(fake_backend)
	_test_corrupt_slot_inspection_is_read_only()
	await _test_cloud_sync(fake_backend)
	_test_conflict_candidate_limit()
	_test_incompatible_save_isolation()
	_test_existing_cloud_conflict_copy()
	await _test_cloud_discovery(fake_backend)
	await _test_future_versions(fake_backend)
	_test_future_cloud_preserves_offline_progress()
	_test_account_directories()
	_test_local_commit_keeps_previous_save()
	_test_display_name_entry()
	await _test_delete_slot_removes_all_variants(fake_backend)
	_reset_retirement_fixture(PLAYTHROUGH_B, fake_backend)
	fake_backend.deleted.clear()
	await _test_delete_linked_autosaves(fake_backend)
	_reset_retirement_fixture(PLAYTHROUGH_B, fake_backend)
	await _test_offline_retirement(fake_backend)
	_test_retirement_index_at_quota()
	await _test_shutdown_retries_cloud_on_startup(fake_backend)
	await _test_steam_transfer_timeout()

	_restore_slot(_slot_a)
	_restore_slot(_slot_b)
	SaveManager.cloud_sync_failed.disconnect(_on_cloud_sync_failed)
	SaveManager.configure_cloud_backend(original_backend)

	print("SaveManager test completed.")


func _test_steam_transfer_timeout() -> void:
	var fixture: FileAccess = FileAccess.create_temp(FileAccess.WRITE, "ludus-steam-transfer", "sav")
	assert(fixture != null and fixture.store_string("snapshot"), "Could not write Steam fixture in " + name)
	fixture.flush()
	var path: String = fixture.get_path_absolute()
	var original_provider: Node = SteamWorks._provider
	var original_enabled: bool = SteamWorks.steam_enabled
	var provider: FakeSteamTransfers = FakeSteamTransfers.new()
	SteamWorks._provider = provider
	SteamWorks.steam_enabled = true
	var backend: SteamCloudSaveBackend = SteamCloudSaveBackend.new()
	var worker: Thread = Thread.new()
	var pending_filename: String = LocalSaveStore.slot_filename(_slot_a)
	var other_filename: String = LocalSaveStore.slot_filename(_slot_b)
	assert(worker.start(backend.upload.bind(pending_filename, path)) == OK, "Could not start Steam fixture worker in " + name)
	await provider.write_started
	backend._transfer_deadline.timeout.emit()
	assert(not worker.wait_to_finish() and backend.is_available(), "Transfer timeout stopped the backend in " + name)
	assert(not backend.upload(pending_filename, path) and not backend.delete(pending_filename), "Late write could replace newer data in " + name)
	assert(worker.start(backend.upload.bind(other_filename, path)) == OK, "Could not start fallback fixture worker in " + name)
	assert(not worker.wait_to_finish() and provider.synchronous_writes.is_empty(), "Worker bypassed outstanding Steam transfer in " + name)
	assert(not backend.upload(other_filename, path), "Main thread bypassed outstanding Steam transfer in " + name)
	assert(worker.start(backend.download.bind(other_filename, path)) == OK, "Could not start read fixture worker in " + name)
	assert(not worker.wait_to_finish() and provider.synchronous_reads.is_empty(), "Worker read during outstanding Steam transfer in " + name)
	SteamWorks.cloud_file_write_completed.emit(false)
	assert(worker.start(backend.upload.bind(pending_filename, path)) == OK, "Could not start retry fixture worker in " + name)
	await provider.write_started
	SteamWorks.cloud_file_write_completed.emit(true)
	assert(worker.wait_to_finish(), "Async transfer did not recover after late callback in " + name)
	backend.cancel_background_io()
	assert(not backend.is_available(), "Shutdown left Steam backend open in " + name)
	SteamWorks._provider = original_provider
	SteamWorks.steam_enabled = original_enabled
	provider.queue_free()


func _backup_slot(slot_index: int) -> void:
	for path: String in _slot_paths(slot_index):
		if FileAccess.file_exists(path):
			_slot_backups[path] = FileAccess.get_file_as_bytes(path)
			assert(DirAccess.remove_absolute(path) == OK, "Cannot clear isolated fixture in " + name)


func _restore_slot(slot_index: int) -> void:
	for path: String in _slot_paths(slot_index):
		if FileAccess.file_exists(path):
			assert(DirAccess.remove_absolute(path) == OK, "Cannot clear isolated fixture in " + name)
		if _slot_backups.has(path):
			_write_bytes(path, _slot_backups[path])
	SaveManager._index_slot(slot_index)
	SaveManager.save_changed.emit(slot_index)


func _slot_paths(slot_index: int) -> Array[String]:
	var paths: Array[String] = SaveManager._repository.store.snapshot_paths(slot_index)
	paths.append(SaveManager._cloud_worker._sync.revision_path(slot_index))
	return paths


func _test_has_save_and_get_slot_data() -> void:
	var slot_index: int = _slot_a
	var path: String = SaveManager._repository.store.slot_path(slot_index)

	var data: SaveData = SaveFixtures.autosave(PLAYTHROUGH_A, 1)
	data.save_timestamp = 12345
	data.save_modified_at_usec = 12_345_000_000
	var err: Error = SaveSnapshotCodec.write(path, data)
	assert(err == OK, "SaveManager: failed writing test fixture to %s" % path)

	assert(SaveManager.has_save(slot_index), "SaveManager: has_save() false after writing slot %d" % slot_index)

	var loaded: SaveData = SaveManager.get_slot_data(slot_index)
	assert(loaded != null, "SaveManager: get_slot_data() returned null for slot %d" % slot_index)
	assert(loaded.save_timestamp == 12345, "SaveManager: loaded save_timestamp mismatch")


func _test_reads_uncached() -> void:
	var path: String = SaveManager._repository.store.slot_path(_slot_a)
	var cached: SaveData = SaveManager.get_slot_data(_slot_a)
	_write_snapshot(path, _slot_a, 20000)
	assert(cached.save_timestamp == 12345, "First read changed in " + name)
	assert(SaveManager.get_slot_data(_slot_a).save_timestamp == 20000, "Slot read returned stale data in " + name)


func _test_recover_backups_and_interrupted_saves() -> void:
	var slot_index: int = _slot_a
	var base: String = SaveManager._repository.store.slot_path(slot_index)
	var backup: String = SaveManager._repository.store.backup_path(slot_index)
	var tmp: String = SaveManager._repository.store.tmp_path(slot_index)
	assert(DirAccess.rename_absolute(base, backup + ".old") == OK, "Cannot stage displaced backup fixture in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 20000, "Displaced backup unreadable in " + name)
	assert(DirAccess.rename_absolute(backup + ".old", backup) == OK, "Cannot stage backup fixture in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 20000, "Backup unreadable in " + name)
	assert(not FileAccess.file_exists(base), "Slot inspection restored backup on disk in " + name)
	assert(SaveManager._repository.store.recover(slot_index), "Backup recovery failed in " + name)
	assert(not FileAccess.file_exists(base), "Backup was promoted before cloud reconciliation in " + name)

	_write_snapshot(tmp, slot_index, 30000)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 30000, "Interrupted write unreadable in " + name)
	assert(FileAccess.file_exists(tmp), "Slot inspection consumed interrupted write in " + name)
	assert(SaveManager._repository.store.recover(slot_index), "Interrupted write recovery failed in " + name)
	assert(not FileAccess.file_exists(tmp), "Recovery left interrupted write in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 30000, "Recovery lost latest save in " + name)
	assert(LocalSaveStore.read_snapshot(backup, slot_index).data.save_timestamp == 20000, "Recovery lost previous save in " + name)

	assert(DirAccess.rename_absolute(base, tmp) == OK, "Cannot simulate interrupted rotation in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 30000, "Recovery chose an older backup in " + name)
	assert(SaveManager._repository.store.recover(slot_index), "Cannot recover a missing primary in " + name)

	_write_snapshot(tmp, slot_index, 10000)
	assert(SaveManager._repository.store.recover(slot_index), "Stale temp cleanup failed in " + name)
	assert(not FileAccess.file_exists(tmp), "Recovery left stale temp in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 30000, "Stale temp replaced primary in " + name)


func _test_recover_interrupted_downloads() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-download-recovery")
	assert(directory != null, "Could not create download recovery fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var slot_index: int = _slot_a
	_write_snapshot(store.slot_path(slot_index), slot_index, 2, 20)
	_write_snapshot(store._install_path(slot_index), slot_index, 0, 40)
	assert(store.recover(slot_index) and store.read_slot(slot_index).data.player.gold == 40, "Offline recovery lost approved download in " + name)
	var rollback: SaveReadResult = LocalSaveStore.read_snapshot(store.backup_path(slot_index), slot_index)
	assert(rollback.data.player.gold == 20, "Recovery lost rollback snapshot in " + name)
	assert(not FileAccess.file_exists(store._install_path(slot_index)), "Recovery left approved download staged in " + name)


func _test_delete_slot_removes_all_variants(fake_backend: FakeCloudBackend) -> void:
	var slot_index: int = _slot_b
	var base: String = SaveManager._repository.store.slot_path(slot_index)

	_write_snapshot(base, slot_index, 12345)
	SaveManager._index_slot(slot_index)
	for path: String in _slot_paths(slot_index):
		if path != base and path != SaveManager._cloud_worker._sync.revision_path(slot_index):
			assert(DirAccess.copy_absolute(base, path) == OK, "Cannot write delete fixture in " + name)
	var cloud_name: String = LocalSaveStore.slot_filename(slot_index)
	fake_backend.remote_saves[cloud_name] = FileAccess.get_file_as_bytes(base)
	fake_backend.delete_succeeds = false
	assert(SaveManager.delete_playthrough(PLAYTHROUGH_B), "Cloud failure blocked local retirement in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(_cloud_failures.back() == CloudSaveSync.Operation.DELETE, "Missing delete failure in " + name)
	assert(not FileAccess.file_exists(base) and fake_backend.has_remote_save(cloud_name), "Cloud failure left local primary in " + name)
	fake_backend.delete_succeeds = true
	assert(SaveManager.delete_playthrough(PLAYTHROUGH_B), "Playthrough deletion failed in " + name)
	await SaveManager.wait_for_cloud_writes()
	for path: String in _slot_paths(slot_index):
		assert(not FileAccess.file_exists(path), "Deletion left fixture in " + name + ": " + path)
	assert(not SaveManager.has_save(slot_index), "SaveManager: has_save() true after delete_playthrough()")
	assert(fake_backend.deleted.has(cloud_name) and not fake_backend.has_remote_save(cloud_name), "Wrong cloud deletion in " + name)


func _test_clock_rollback() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-save-clock")
	assert(directory != null, "Could not isolate clock rollback fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var catalog: SaveCatalog = SaveCatalog.new()
	var playthrough_id: int = 80
	var before: SaveData = SaveFixtures.autosave(playthrough_id, 1)
	before.save_timestamp = 40000
	before.save_modified_at_usec = 40_000_000_001
	assert(SaveSnapshotCodec.write(store.slot_path(before.get_slot_index()), before) == OK, "Could not write pre-rollback fixture in " + name)
	catalog.index_snapshot(before)

	var after: SaveData = SaveFixtures.autosave(playthrough_id, 2)
	after.save_timestamp = 30000
	after.save_modified_at_usec = before.save_modified_at_usec + 1
	assert(SaveSnapshotCodec.write(store.slot_path(after.get_slot_index()), after) == OK, "Could not write post-rollback fixture in " + name)
	catalog.index_snapshot(after)
	assert(catalog.get_latest_entry(playthrough_id).slot_index == after.get_slot_index(), "Clock rollback hid newest revision in " + name)
	assert(catalog.get_autosaves(playthrough_id)[0].slot_index == after.get_slot_index(), "History used wall-clock order in " + name)

	after.auto_save_number = before.auto_save_number
	assert(SaveSnapshotCodec.write(store.tmp_path(before.get_slot_index()), after) == OK, "Could not write interrupted post-rollback save in " + name)
	assert(store.recover(before.get_slot_index()), "Could not recover post-rollback save in " + name)
	assert(store.read_slot(before.get_slot_index()).data.save_timestamp == after.save_timestamp, "Recovery used wall-clock order in " + name)


func _test_cloud_recovers_newer_primary(missing_baseline: bool) -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-cloud-recover")
	assert(directory != null, "Could not isolate cloud recovery fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var data: SaveData = SaveFixtures.autosave(80, 1)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	data.player.gold = 10
	data.save_timestamp = 30000
	data.save_modified_at_usec = 30_000_000_000
	assert(SaveSnapshotCodec.write(store.backup_path(slot_index), data) == OK, "Could not seed older save in " + name)
	data.player.gold = 20
	data.save_timestamp = 20000
	data.save_modified_at_usec = 30_000_000_001
	assert(SaveSnapshotCodec.write(store.slot_path(slot_index), data) == OK, "Could not seed latest save in " + name)
	assert(cloud.sync_slot(slot_index).failures.is_empty(), "Could not sync latest save in " + name)
	var latest_bytes: PackedByteArray = backend.remote_saves[filename]
	if missing_baseline:
		assert(
			DirAccess.rename_absolute(cloud.revision_path(slot_index), store.directory.path_join("lost.sync")) == OK,
			"Could not simulate missing cloud revision in " + name,
		)
	assert(
		DirAccess.rename_absolute(store.slot_path(slot_index), store.directory.path_join("lost.sav")) == OK,
		"Could not simulate missing primary in " + name,
	)
	assert(store.recover(slot_index) and store.read_slot(slot_index).data.player.gold == 10, "Could not recover older backup in " + name)
	assert(not FileAccess.file_exists(store.slot_path(slot_index)), "Recovery promoted a historical backup offline in " + name)
	assert(cloud.sync_slot(slot_index).failures.is_empty(), "Cloud recovery failed in " + name)
	assert(backend.remote_saves[filename] == latest_bytes, "Promoted backup replaced latest cloud save in " + name)
	assert(store.read_slot(slot_index).data.player.gold == 20, "Latest cloud save was not restored in " + name)
	assert(LocalSaveStore.read_snapshot(store.backup_path(slot_index), slot_index).data.player.gold == 10, "Cloud recovery lost backup in " + name)


func _test_download_rejects_concurrent_write() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-save-concurrent")
	assert(directory != null, "Could not isolate concurrent save fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var data: SaveData = SaveFixtures.autosave(80, 1)
	var slot_index: int = data.get_slot_index()
	assert(store.persist(slot_index, data), "Could not seed local save in " + name)
	var original_hash: String = FileAccess.get_sha256(store.slot_path(slot_index))
	var incoming: String = store.directory.path_join("incoming.sav")
	data.player.gold = 23
	assert(SaveSnapshotCodec.write(incoming, data) == OK, "Could not stage cloud download in " + name)
	data.player.gold = 42
	assert(store.persist(slot_index, data), "Could not commit newer local save in " + name)
	var staged: SaveReadResult = LocalSaveStore.read_snapshot(incoming, slot_index)
	assert(store.commit_download(slot_index, staged, original_hash) == ERR_BUSY, "Cloud download ignored changed local save in " + name)
	assert(store.read_slot(slot_index).data.player.gold == 42, "Cloud download overwrote concurrent local save in " + name)


func _test_retirement_rejects_staged_downloads() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-retirement-race")
	assert(directory != null, "Could not isolate retirement fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var source: SaveData = SaveFixtures.autosave(80, 1)
	var fork: SaveData = SaveFixtures.autosave(88, 1)
	assert(store.persist(source.get_slot_index(), source), "Could not seed source snapshot in " + name)
	var incoming: String = store.directory.path_join("incoming.sav")
	var conflict: String = store.directory.path_join("conflict.sav")
	assert(SaveSnapshotCodec.write(incoming, source) == OK, "Could not stage original download in " + name)
	assert(SaveSnapshotCodec.write(conflict, fork) == OK, "Could not stage conflict download in " + name)
	var staged: SaveReadResult = LocalSaveStore.read_snapshot(incoming, source.get_slot_index())
	var staged_fork: SaveReadResult = LocalSaveStore.read_snapshot(conflict, fork.get_slot_index())
	assert(store.remember_retirement(source.playthrough_id), "Could not retire source playthrough in " + name)
	store.remove_retired_snapshots([source.playthrough_id])
	assert(store.commit_download(source.get_slot_index(), staged, "") == ERR_BUSY, "Stale download resurrected retired save in " + name)
	assert(
		store.commit_download(fork.get_slot_index(), staged_fork, "", source.playthrough_id) == ERR_BUSY,
		"Stale download restored retired fork in " + name,
	)
	assert(not store.persist(fork.get_slot_index(), fork, false, source.playthrough_id), "Stale conflict created fork of retired save in " + name)
	assert(
		store.read_slot(source.get_slot_index()) == null and store.read_slot(fork.get_slot_index()) == null,
		"Retired data reached disk in " + name,
	)


func _test_local_retirement_index() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-local-retirements")
	assert(directory != null, "Could not isolate local retirement fixture in " + name)
	var root: String = directory.get_current_dir()
	var store: LocalSaveStore = LocalSaveStore.new(root)
	var index: String = LocalSaveStore.RETIREMENT_INDEX
	assert(store.remember_retirement(48), "Could not create local retirement index in " + name)
	assert(store.remember_retirement(56), "Could not add to local retirement index in " + name)
	assert(directory.get_files() == PackedStringArray([index]), "Local retirement created per-playthrough files in " + name)
	var fresh: LocalSaveStore = LocalSaveStore.new(root)
	assert(fresh.retired_playthrough_ids() == [48, 56], "Retirement index lost committed IDs after restart in " + name)


func _test_local_retirement_index_recovery() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-local-retirement-recovery")
	assert(directory != null, "Could not isolate retirement recovery fixture in " + name)
	var root: String = directory.get_current_dir()
	var store: LocalSaveStore = LocalSaveStore.new(root)
	var index: String = LocalSaveStore.RETIREMENT_INDEX
	var path: String = root.path_join(index)
	assert(store.remember_retirement(40), "Could not seed retirement rollback fixture in " + name)
	assert(DirAccess.rename_absolute(path, path + ".bak") == OK, "Could not interrupt retirement replacement in " + name)
	_write_bytes(path + ".tmp", (LocalSaveStore.RETIREMENT_HEADER + "\n40\n48\n").to_utf8_buffer())

	var restarted: LocalSaveStore = LocalSaveStore.new(root)
	assert(restarted.retired_playthrough_ids() == [40], "Restart accepted uncommitted retirement in " + name)
	assert(directory.get_files() == PackedStringArray([index]), "Restart left interrupted retirement files in " + name)
	assert(restarted.remember_retirement(48), "Could not retry interrupted retirement in " + name)
	assert(LocalSaveStore.new(root).retired_playthrough_ids() == [40, 48], "Retirement retry lost committed IDs in " + name)

	_write_bytes(path + ".bak", (LocalSaveStore.RETIREMENT_HEADER + "\n40\n").to_utf8_buffer())
	var damaged: PackedByteArray = (LocalSaveStore.RETIREMENT_HEADER + "\n40\ninvalid\n").to_utf8_buffer()
	_write_bytes(path, damaged)
	var corrupted: LocalSaveStore = LocalSaveStore.new(root)
	assert(not corrupted.load_retirements(), "Unreadable retirement index fell back to an older copy in " + name)
	assert(not corrupted.remember_retirement(56), "Unreadable retirement index allowed an update in " + name)
	assert(FileAccess.get_file_as_bytes(path) == damaged, "Unreadable retirement index was overwritten in " + name)


func _test_standalone_retirement_index() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-standalone-retirements")
	assert(directory != null, "Could not isolate standalone retirement fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var data: SaveData = SaveFixtures.autosave(80, 1)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	var index: String = CloudSaveSync.RETIREMENT_INDEX
	var header: String = LocalSaveStore.RETIREMENT_HEADER + "\n"
	assert(store.persist(slot_index, data), "Could not seed standalone retirement fixture in " + name)
	var remote_snapshot: PackedByteArray = FileAccess.get_file_as_bytes(store.slot_path(slot_index))
	backend.remote_saves[filename] = remote_snapshot
	backend.remote_saves[index] = (header + "88\n").to_utf8_buffer()
	assert(cloud.sync_slot(slot_index).failures.is_empty(), "Standalone sync failed in " + name)
	assert(backend.downloaded.count(index) == 1, "Standalone sync read the retirement index twice in " + name)

	data.player.gold = 42
	assert(store.persist(slot_index, data), "Could not update standalone retirement fixture in " + name)
	backend.remote_saves[index] = (header + "88\ninvalid\n").to_utf8_buffer()
	var failed: CloudSaveSync.SyncResult = cloud.sync_slot(slot_index)
	assert(not failed.retirements_ready and failed.failures.size() == 1, "Standalone sync accepted malformed retirements in " + name)
	assert(failed.failures[0].operation == CloudSaveSync.Operation.DOWNLOAD, "Malformed retirement index reported the wrong failure in " + name)
	assert(backend.remote_saves[filename] == remote_snapshot, "Malformed retirement index allowed upload in " + name)

	backend.remote_saves[index] = (header + "80\n").to_utf8_buffer()
	var retried: CloudSaveSync.SyncResult = cloud.sync_slot(slot_index)
	assert(retried.failures.is_empty() and retried.retired.has(data.playthrough_id), "Standalone sync missed a new retirement in " + name)
	assert(store.is_retired(data.playthrough_id), "Standalone sync did not persist the retirement in " + name)
	assert(backend.remote_saves[filename] == remote_snapshot, "Standalone sync uploaded retired data in " + name)


func _test_background_sync(backend: FakeCloudBackend) -> void:
	var playthrough_id: int = 80
	var active_playthrough: int = SaveManager._active_playthrough
	var data: SaveData = SaveFixtures.autosave(playthrough_id, 1)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	assert(SaveManager._repository.store.persist(slot_index, data), "Could not seed background sync fixture in " + name)
	SaveManager._cloud_worker.sync_slot_now(slot_index)
	var previous_cloud: PackedByteArray = backend.remote_saves[filename]
	var gate: Semaphore = Semaphore.new()
	backend.download_gate = gate
	backend.download_started = _download_started.emit
	backend.download_threads.clear()
	backend.upload_succeeds = false
	SaveManager._active_playthrough = playthrough_id
	var live_state: Dictionary = { &"details": [{ &"count": 5 }] }
	SaveManager.save_requested.connect(
		func(snapshot: SaveData) -> void:
			snapshot.player.gold = 42
			snapshot.world.entity_states[&"live"] = live_state,
		CONNECT_ONE_SHOT,
	)
	SaveManager._start_background_write(1, false)
	live_state[&"details"][0][&"count"] = 9
	SaveManager._finish_pending_write()
	await _download_started
	assert(SaveManager.get_slot_data(slot_index).player.gold == 42, "Cloud transfer delayed local commit in " + name)
	assert(SaveManager.get_slot_data(slot_index).world.entity_states[&"live"][&"details"][0][&"count"] == 5, "Worker observed live state in " + name)
	assert(not SaveManager.load_from_slot(-1), "Load waited on pending cloud transfer in " + name)
	gate.post.call_deferred()
	await SaveManager.wait_for_cloud_writes()

	assert(backend.download_threads.size() == 1, "Background sync downloaded the same snapshot twice in " + name)
	assert(backend.download_threads[0] != OS.get_main_thread_id(), "Background sync downloaded on the main thread in " + name)
	assert(_cloud_failures.back() == CloudSaveSync.Operation.UPLOAD, "Background upload failure was dropped in " + name)
	assert(backend.remote_saves[filename] == previous_cloud, "Failed upload changed Steam fixture in " + name)
	backend.download_gate = null
	backend.upload_succeeds = true
	SaveManager._active_playthrough = active_playthrough
	assert(SaveManager.delete_playthrough(playthrough_id), "Could not clear background sync fixture in " + name)
	await SaveManager.wait_for_cloud_writes()
	_reset_retirement_fixture(playthrough_id, backend)


func _test_shutdown_retries_cloud_on_startup(backend: FakeCloudBackend) -> void:
	const TEST_GRACE_PERIOD: float = 0.01
	SaveManager.configure_cloud_backend(backend)
	var playthrough_id: int = 88
	var data: SaveData = SaveFixtures.autosave(playthrough_id, 1)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	assert(SaveManager._repository.store.persist(slot_index, data), "Could not seed shutdown fixture in " + name)
	SaveManager._cloud_worker.sync_slot_now(slot_index)
	var previous_cloud: PackedByteArray = backend.remote_saves[filename]

	backend.download_gate = Semaphore.new()
	backend.download_started = _download_started.emit
	data.player.gold = 42
	assert(SaveManager._persist_and_publish_slot(slot_index, data), "Could not commit shutdown fixture in " + name)
	await _download_started
	var queued: SaveData = SaveFixtures.autosave(playthrough_id, 2)
	var queued_filename: String = LocalSaveStore.slot_filename(queued.get_slot_index())
	assert(SaveManager._persist_and_publish_slot(queued.get_slot_index(), queued), "Could not queue second shutdown fixture in " + name)
	await SaveManager.finish_cloud_shutdown(TEST_GRACE_PERIOD)
	assert(backend.download_cancelled, "Shutdown left cloud transfer waiting in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(SaveManager.get_slot_data(slot_index).player.gold == 42, "Shutdown lost local save in " + name)
	assert(backend.remote_saves[filename] == previous_cloud, "Abandoned transfer changed cloud progress in " + name)
	assert(not backend.has_remote_save(queued_filename), "Shutdown started queued cloud work after deadline in " + name)

	SaveManager.configure_cloud_backend(backend)
	backend.download_gate = null
	backend.download_cancelled = false
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(
		backend.remote_saves[filename] == FileAccess.get_file_as_bytes(SaveManager._repository.store.slot_path(slot_index)),
		"Startup missed save in " + name,
	)
	assert(backend.has_remote_save(queued_filename), "Startup missed unsent slot in " + name)
	assert(SaveManager.delete_playthrough(playthrough_id), "Could not clear shutdown fixture in " + name)
	await SaveManager.wait_for_cloud_writes()
	_reset_retirement_fixture(playthrough_id, backend)


func _test_delete_linked_autosaves(backend: FakeCloudBackend) -> void:
	var backup_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_B, 2)
	var recovery_slot: int = SaveCatalog.auto_slot_id(PLAYTHROUGH_B, SaveCatalog.RECOVERY_NUMBER)
	var recovery_cloud: String = LocalSaveStore.slot_filename(recovery_slot)
	var other_path: String = SaveManager._repository.store.slot_path(_slot_a)
	var other_bytes: PackedByteArray = FileAccess.get_file_as_bytes(other_path)
	_write_snapshot(SaveManager._repository.store.slot_path(_slot_b), _slot_b, 12345)
	SaveManager._index_slot(_slot_b)

	assert(
		SaveSnapshotCodec.write(SaveManager._repository.store.backup_path(backup_slot), SaveFixtures.autosave(PLAYTHROUGH_B, 2)) == OK,
		"Could not stage linked timed backup in " + name,
	)
	var fixture: FileAccess = FileAccess.create_temp(FileAccess.WRITE, "ludus-recovery-delete", "sav")
	assert(
		SaveSnapshotCodec.write(fixture.get_path_absolute(), SaveFixtures.autosave(PLAYTHROUGH_B, SaveCatalog.RECOVERY_NUMBER)) == OK,
		"Could not stage remote-only recovery in " + name,
	)
	backend.remote_saves[recovery_cloud] = FileAccess.get_file_as_bytes(fixture.get_path_absolute())

	backend.blocked_delete_filename = recovery_cloud
	assert(SaveManager.delete_playthrough(PLAYTHROUGH_B), "Failed linked cloud deletion blocked retirement in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(not FileAccess.file_exists(SaveManager._repository.store.slot_path(_slot_b)), "Failed linked cloud deletion left timed file in " + name)
	assert(
		not FileAccess.file_exists(SaveManager._repository.store.backup_path(backup_slot)),
		"Failed linked cloud deletion left timed backup in " + name,
	)
	assert(backend.has_remote_save(recovery_cloud), "Failed recovery deletion removed cloud file in " + name)
	backend.blocked_delete_filename = ""
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(not backend.has_remote_save(recovery_cloud) and not SaveManager.has_save(backup_slot), "Deletion left linked recovery data in " + name)
	assert(FileAccess.get_file_as_bytes(other_path) == other_bytes, "Deletion changed another playthrough's data in " + name)


func _reset_retirement_fixture(playthrough_id: int, backend: FakeCloudBackend) -> void:
	var directory: String = SaveManager.get_save_directory()
	var path: String = directory.path_join(LocalSaveStore.RETIREMENT_INDEX)
	var line: String = "\n%d\n" % playthrough_id
	if FileAccess.file_exists(path):
		var local_source: String = FileAccess.get_file_as_string(path).replace(line, "\n")
		assert(LocalSaveStore.write_metadata(path, local_source), "Cannot clear isolated retirement fixture in " + name)
	SaveManager._repository.store = LocalSaveStore.new(directory)
	SaveManager.configure_cloud_backend(backend)
	var index: String = CloudSaveSync.RETIREMENT_INDEX
	if backend.remote_saves.has(index):
		var source: String = backend.remote_saves[index].get_string_from_utf8().replace(line, "\n")
		if source == LocalSaveStore.RETIREMENT_HEADER + "\n":
			backend.remote_saves.erase(index)
		else:
			backend.remote_saves[index] = source.to_utf8_buffer()


func _test_offline_retirement(backend: FakeCloudBackend) -> void:
	var playthrough_id: int = 72
	var slot_index: int = SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	var data: SaveData = SaveFixtures.autosave(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	assert(SaveManager._persist_and_publish_slot(slot_index, data), "Could not create retirement fixture in " + name)
	await SaveManager.wait_for_cloud_writes()
	var cloud_filename: String = LocalSaveStore.slot_filename(slot_index)
	backend.available = false
	assert(SaveManager.delete_playthrough(playthrough_id), "Offline retirement failed in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(not SaveManager.has_save(slot_index) and backend.has_remote_save(cloud_filename), "Offline retirement did not keep its intent in " + name)

	backend.available = true
	backend.upload_file_limit = backend.remote_saves.size()
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	backend.upload_file_limit = -1
	var index: String = CloudSaveSync.RETIREMENT_INDEX
	assert(backend.has_remote_save(index) and not backend.has_remote_save(cloud_filename), "Retirement did not sync after restart in " + name)
	assert(not SaveManager.has_save(slot_index), "Retired snapshot returned after restart in " + name)

	var payload: PackedByteArray = backend.remote_saves[index]
	_reset_retirement_fixture(playthrough_id, backend)
	backend.remote_saves[index] = payload
	assert(SaveSnapshotCodec.write(SaveManager._repository.store.slot_path(slot_index), data) == OK, "Could not stage stale device data in " + name)
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(not SaveManager.has_save(slot_index) and not backend.has_remote_save(cloud_filename), "Stale device resurrected retired save in " + name)
	_reset_retirement_fixture(playthrough_id, backend)


func _test_retirement_index_at_quota() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-retirement-quota")
	assert(directory != null, "Could not create retirement quota fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var index: String = CloudSaveSync.RETIREMENT_INDEX
	var unrelated: String = LocalSaveStore.slot_filename(SaveCatalog.auto_slot_id(64, 1))
	backend.remote_saves[index] = (LocalSaveStore.RETIREMENT_HEADER + "\n40\n48\n").to_utf8_buffer()
	backend.remote_saves[unrelated] = PackedByteArray([1])
	backend.upload_file_limit = backend.remote_saves.size()
	assert(store.remember_retirement(56), "Could not stage local retirement in " + name)
	assert(cloud.reconcile_retirements(true).failures.is_empty(), "Could not merge retirements at file quota in " + name)
	assert(backend.remote_saves.size() == 2, "Retirement created an extra cloud file in " + name)
	assert(backend.has_remote_save(unrelated) and not backend.downloaded.has(unrelated), "Cleanup read unrelated autosave in " + name)
	var fresh_directory: DirAccess = DirAccess.create_temp("ludus-retirement-fresh-device")
	assert(fresh_directory != null, "Could not create fresh device fixture in " + name)
	var fresh: LocalSaveStore = LocalSaveStore.new(fresh_directory.get_current_dir())
	var fresh_cloud: CloudSaveSync = CloudSaveSync.new(fresh, backend)
	assert(fresh_cloud.reconcile_retirements(false).failures.is_empty(), "Fresh device failed to import the retirement index in " + name)
	assert(fresh.retired_playthrough_ids() == [40, 48, 56], "Cloud index lost retirement IDs in " + name)

	var retired: String = LocalSaveStore.slot_filename(SaveCatalog.auto_slot_id(48, 1))
	backend.remote_saves[retired] = PackedByteArray([1])
	assert(cloud.reconcile_retirements(true).failures.is_empty(), "Could not clean up retired cloud snapshot in " + name)
	assert(not backend.has_remote_save(retired) and not backend.downloaded.has(retired), "Cleanup read or kept retired snapshot in " + name)
	assert(backend.has_remote_save(unrelated), "Cleanup deleted another run's snapshot in " + name)


func _test_corrupt_slot_inspection_is_read_only() -> void:
	var slot_index: int = _slot_b
	var base: String = SaveManager._repository.store.slot_path(slot_index)
	var backup: String = SaveManager._repository.store.backup_path(slot_index)
	var corrupt_bytes: PackedByteArray = "corrupt".to_utf8_buffer()
	_write_bytes(base, corrupt_bytes)
	_write_bytes(backup, corrupt_bytes)
	var before: PackedStringArray = DirAccess.get_files_at(LocalSaveStore.SAVE_DIR)

	# Limit diagnostic suppression to reading the deliberately corrupt fixture
	var print_error_messages: bool = Engine.print_error_messages
	Engine.print_error_messages = false
	var loaded: SaveData = SaveManager.get_slot_data(slot_index)
	var exists: bool = SaveManager.has_save(slot_index)
	Engine.print_error_messages = print_error_messages

	assert(loaded == null, "SaveManager: corrupt slot returned data")
	assert(not exists, "Corrupt slot reported as loadable in " + name)
	assert(DirAccess.get_files_at(LocalSaveStore.SAVE_DIR) == before, "Slot inspection changed save directory in " + name)
	assert(FileAccess.get_file_as_bytes(base) == corrupt_bytes, "Slot inspection changed primary in " + name)
	assert(FileAccess.get_file_as_bytes(backup) == corrupt_bytes, "Slot inspection changed backup in " + name)
	assert(DirAccess.remove_absolute(base) == OK, "Cannot clear corrupt fixture in " + name)
	assert(DirAccess.remove_absolute(backup) == OK, "Cannot clear corrupt backup fixture in " + name)


func _test_cloud_sync(fake_backend: FakeCloudBackend) -> void:
	var slot_index: int = _slot_a
	var base: String = SaveManager._repository.store.slot_path(slot_index)
	var cloud_name: String = LocalSaveStore.slot_filename(slot_index)
	var staged: String = SaveManager._repository.store._install_path(slot_index)
	assert(not fake_backend.download(cloud_name, staged), "Missing cloud save reported success in " + name)
	assert(not FileAccess.file_exists(staged), "Missing cloud save created staging file in " + name)
	var original_bytes: PackedByteArray = FileAccess.get_file_as_bytes(base)
	var fixture_dir: DirAccess = DirAccess.create_temp("ludus-remote")
	assert(fixture_dir != null, "Cannot create remote fixture directory in " + name)
	var fixture: String = fixture_dir.get_current_dir().path_join("remote.sav")
	var print_error_messages: bool = Engine.print_error_messages

	fake_backend.upload_succeeds = false
	SaveManager._cloud_worker.sync_slot_now(slot_index)
	assert(_cloud_failures.back() == CloudSaveSync.Operation.UPLOAD, "Upload failure was not reported in " + name)
	assert(FileAccess.get_file_as_bytes(base) == original_bytes, "Upload failure changed primary in " + name)
	fake_backend.upload_succeeds = true
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(fake_backend.remote_saves[cloud_name] == original_bytes, "Local-only save did not retry on startup in " + name)

	_cloud_failures.clear()
	fake_backend.remote_saves[cloud_name] = "corrupt".to_utf8_buffer()
	Engine.print_error_messages = false
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	Engine.print_error_messages = print_error_messages
	assert(_cloud_failures.back() == CloudSaveSync.Operation.DOWNLOAD, "Corrupt download accepted in " + name)
	assert(FileAccess.get_file_as_bytes(base) == original_bytes, "Corrupt download replaced primary in " + name)

	_write_snapshot(fixture, slot_index, 40000, 1)
	fake_backend.remote_saves[cloud_name] = FileAccess.get_file_as_bytes(fixture)
	fake_backend.download_succeeds = false
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(_cloud_failures.count(CloudSaveSync.Operation.DOWNLOAD) == 2, "Failed write was not reported in " + name)
	assert(FileAccess.get_file_as_bytes(base) == original_bytes, "Failed download replaced primary in " + name)
	assert(not FileAccess.file_exists(staged), "Failed download left staging file in " + name)
	fake_backend.download_succeeds = true

	var remote_preview: PackedByteArray = _make_preview(Color.CORNFLOWER_BLUE)
	_write_snapshot(fixture, slot_index, 10000, 1, remote_preview)
	fake_backend.remote_saves[cloud_name] = FileAccess.get_file_as_bytes(fixture)
	await _test_cloud_commit_failure(slot_index, original_bytes)
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	var installed: SaveData = SaveManager.get_slot_data(slot_index)
	assert(installed.player.gold == 1, "Only changed copy lost to clock skew in " + name)
	assert(installed.thumbnail_webp == remote_preview, "Cloud replacement lost matching preview in " + name)
	assert(
		FileAccess.get_file_as_bytes(SaveManager._repository.store.backup_path(slot_index)) == original_bytes,
		"Commit lost previous save in " + name,
	)

	_write_snapshot(base, slot_index, 9000, 2)
	fake_backend.upload_succeeds = false
	SaveManager._cloud_worker.sync_slot_now(slot_index)
	assert(_cloud_failures.back() == CloudSaveSync.Operation.UPLOAD, "Failed update was not reported in " + name)
	fake_backend.upload_succeeds = true
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(fake_backend.remote_saves[cloud_name] == FileAccess.get_file_as_bytes(base), "Newer local revision did not retry in " + name)

	_write_snapshot(fixture, slot_index, 8000, 3)
	var remote_document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fixture))
	remote_document["player"]["future_test_field"] = { "value": 42 }
	assert(FileAccess.open(fixture, FileAccess.WRITE).store_string(JSON.stringify(remote_document)), "Could not stage unknown cloud field in " + name)
	fake_backend.remote_saves[cloud_name] = FileAccess.get_file_as_bytes(fixture)
	_write_snapshot(base, slot_index, 7000, 4)
	var candidate_rows: int = SaveManager.get_browse_entries().size()
	fake_backend.upload_succeeds = false
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(_cloud_failures.has(CloudSaveSync.Operation.CONFLICT), "Divergence was not reported in " + name)
	assert(
		fake_backend.remote_saves[cloud_name] == FileAccess.get_file_as_bytes(fixture),
		"Conflict upload replaced unprotected cloud data in " + name,
	)
	fake_backend.upload_succeeds = true
	var conflicts_before_retry: int = _cloud_failures.count(CloudSaveSync.Operation.CONFLICT)
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(_cloud_failures.count(CloudSaveSync.Operation.CONFLICT) == conflicts_before_retry, "Successful fork reported failure in " + name)
	assert(SaveManager.get_slot_data(slot_index).player.gold == 4, "Conflict changed local progress in " + name)
	assert(fake_backend.remote_saves[cloud_name] == FileAccess.get_file_as_bytes(base), "Local branch did not reach cloud in " + name)
	var forks: Array[SaveCatalog.SaveEntry] = []
	for entry: SaveCatalog.SaveEntry in SaveManager.get_browse_entries():
		if entry.playthrough_id != PLAYTHROUGH_A and entry.gold == 3:
			forks.append(entry)
	assert(forks.size() == 1, "Divergence failed to create exactly one recovery copy in " + name)
	assert(fake_backend.has_remote_save(LocalSaveStore.slot_filename(forks[0].slot_index)), "Recovery branch did not reach cloud in " + name)
	var fork_bytes: PackedByteArray = fake_backend.remote_saves[LocalSaveStore.slot_filename(forks[0].slot_index)]
	var fork_document: Dictionary = JSON.parse_string(fork_bytes.get_string_from_utf8())
	var expected_field: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture))["player"]["future_test_field"]
	assert(fork_document["player"]["future_test_field"] == expected_field, "Recovery branch discarded unknown cloud field in " + name)
	assert(SaveManager.get_browse_entries().size() == candidate_rows + 1, "Conflict retry duplicated a recovery branch in " + name)

	var failures_before_repeat: int = _cloud_failures.size()
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(_cloud_failures.size() == failures_before_repeat, "Identical revision reported as a conflict in " + name)

	assert(SaveManager.delete_playthrough(forks[0].playthrough_id), "Could not clear conflict fixture in " + name)
	await SaveManager.wait_for_cloud_writes()
	_reset_retirement_fixture(forks[0].playthrough_id, fake_backend)
	assert(SaveManager.rename_playthrough(PLAYTHROUGH_A, "São"), "Could not rename a synced playthrough in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(fake_backend.remote_saves[cloud_name] == FileAccess.get_file_as_bytes(base), "Renamed snapshot did not reach cloud in " + name)
	assert(SaveManager.get_slot_data(slot_index).display_name == "São", "Synced rename did not preserve its name in " + name)
	assert(SaveManager.rename_playthrough(PLAYTHROUGH_A, " "), "Could not clear a synced playthrough name in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(SaveManager.get_playthrough_display_name(PLAYTHROUGH_A).is_empty(), "Whitespace did not clear playthrough name in " + name)
	fake_backend.remote_saves.clear()


func _test_conflict_candidate_limit() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-conflict-candidates")
	assert(directory != null, "Could not create conflict directory in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var data: SaveData = SaveFixtures.autosave(80, 1)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	assert(store.persist(slot_index, data), "Could not commit local conflict fixture in " + name)
	var local_bytes: PackedByteArray = FileAccess.get_file_as_bytes(store.slot_path(slot_index))
	var fixture: String = store.directory.path_join("remote.sav")
	data.player.gold = 42
	assert(SaveSnapshotCodec.write(fixture, data) == OK, "Could not write remote conflict fixture in " + name)
	var remote_bytes: PackedByteArray = FileAccess.get_file_as_bytes(fixture)
	backend.remote_saves[filename] = remote_bytes
	var key: String = FileAccess.get_sha256(fixture)
	var future: PackedByteArray = JSON.stringify({ SaveSnapshotCodec.TEXT_VERSION_KEY: SaveSchemaMigration.CURRENT_VERSION + 1 }).to_utf8_buffer()
	for _candidate: int in range(CloudSaveSync.MAX_CONFLICT_CANDIDATES):
		var playthrough_id: int = SaveCatalog.FIRST_PLAYTHROUGH_ID + key.left(12).hex_to_int() * SaveCatalog.SLOT_STRIDE
		var fork_slot: int = SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
		backend.remote_saves[LocalSaveStore.slot_filename(fork_slot)] = future
		key = key.sha256_text()
	var result: CloudSaveSync.SyncResult = cloud.sync_slot(slot_index)
	assert(result.installed.is_empty() and result.failures.size() == 1, "Candidate exhaustion changed reconciliation in " + name)
	assert(result.failures[0].operation == CloudSaveSync.Operation.CONFLICT, "Candidate exhaustion hid conflict in " + name)
	assert(backend.download_threads.size() == CloudSaveSync.MAX_CONFLICT_CANDIDATES + 1, "Conflict exceeded probe limit in " + name)
	assert(backend.remote_saves[filename] == remote_bytes, "Conflict overwrote cloud data in " + name)
	assert(FileAccess.get_file_as_bytes(store.slot_path(slot_index)) == local_bytes, "Conflict overwrote local data in " + name)


func _test_incompatible_save_isolation() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-save-isolation")
	assert(directory != null, "Could not create save isolation directory in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var current: SaveData = SaveFixtures.autosave(80, 1)
	var legacy_files: Dictionary[String, PackedByteArray] = {
		"slot_0.tres": FIRST_RELEASE_SNAPSHOT.to_utf8_buffer(),
		"slot_81.sav": JSON.stringify({ SaveSnapshotCodec.TEXT_VERSION_KEY: SaveSchemaMigration.MIN_SUPPORTED_VERSION - 1 }).to_utf8_buffer(),
		"playthroughs.retired": "retirements-v1\n0\n80\n".to_utf8_buffer(),
	}
	for filename: String in legacy_files:
		_write_bytes(store.directory.path_join(filename), legacy_files[filename])
		backend.remote_saves[filename] = legacy_files[filename]
	assert(store.discover_slots().is_empty(), "Discovered incompatible local snapshots in " + name)
	assert(cloud.discover_slots(backend.list_save_files()).is_empty(), "Discovered incompatible cloud snapshots in " + name)
	assert(store.load_retirements() and not store.is_retired(80), "Old retirements blocked new saves in " + name)
	assert(cloud.reconcile_retirements(true).retirements_ready, "Old cloud retirements blocked new saves in " + name)
	assert(store.persist(current.get_slot_index(), current), "Incompatible storage blocked current write in " + name)
	assert(cloud.sync_slot(current.get_slot_index()).failures.is_empty(), "Incompatible cloud files blocked current upload in " + name)
	assert(backend.has_remote_save(LocalSaveStore.slot_filename(current.get_slot_index())), "Current snapshot was not uploaded in " + name)
	assert(backend.downloaded.is_empty() and backend.deleted.is_empty(), "Sync accessed incompatible cloud files in " + name)
	for filename: String in legacy_files:
		assert(FileAccess.get_file_as_bytes(store.directory.path_join(filename)) == legacy_files[filename], "Old local file changed in " + name)
		assert(backend.remote_saves[filename] == legacy_files[filename], "Old cloud file changed in " + name)


func _test_cloud_discovery(backend: FakeCloudBackend) -> void:
	var playthrough_id: int = SaveCatalog.FIRST_PLAYTHROUGH_ID
	var timed_slot: int = SaveCatalog.auto_slot_id(playthrough_id, 1)
	var recovery_slot: int = SaveCatalog.auto_slot_id(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	var cloud_name: String = LocalSaveStore.slot_filename(recovery_slot)
	var fixture_file: FileAccess = FileAccess.create_temp(FileAccess.WRITE, "ludus-cloud-discovery", "sav")
	var timed_path: String = SaveManager._repository.store.slot_path(timed_slot)
	_write_snapshot(timed_path, timed_slot, 1)
	_write_snapshot(fixture_file.get_path_absolute(), recovery_slot, 2, 42)
	backend.remote_saves[cloud_name] = FileAccess.get_file_as_bytes(fixture_file.get_path_absolute())
	assert(not SaveManager.has_save(recovery_slot), "Remote-only save already existed locally in " + name)
	backend.download_threads.clear()
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	assert(not backend.download_threads.has(OS.get_main_thread_id()), "Startup downloaded on main thread in " + name)
	var matching_rows: int = 0
	for entry: SaveCatalog.SaveEntry in SaveManager.get_browse_entries():
		if entry.playthrough_id == playthrough_id:
			matching_rows += 1
			assert(entry.slot_index == recovery_slot and entry.gold == 42, "Playthrough row missed the latest cloud recovery in " + name)
	assert(matching_rows == 1, "Older autosaves appeared as detached rows in " + name)
	assert(SaveManager.has_save(timed_slot), "Catalog removed older autosave in " + name)
	assert(SaveManager.delete_playthrough(playthrough_id), "Cannot clear isolated remote fixture in " + name)
	assert(not FileAccess.file_exists(timed_path), "Deleting the playthrough left an older autosave in " + name)
	await SaveManager.wait_for_cloud_writes()
	_reset_retirement_fixture(playthrough_id, backend)
	backend.deleted.clear()


func _test_future_versions(backend: FakeCloudBackend) -> void:
	var playthrough_id: int = 64
	var first_slot: int = SaveCatalog.auto_slot_id(playthrough_id, 1)
	var second_slot: int = SaveCatalog.auto_slot_id(playthrough_id, 2)
	var local_future: Dictionary = {
		SaveSnapshotCodec.TEXT_VERSION_KEY: SaveSchemaMigration.CURRENT_VERSION + 1,
		"snapshot": { "slot_index": first_slot },
	}
	_write_bytes(SaveManager._repository.store.backup_path(first_slot), JSON.stringify(local_future).to_utf8_buffer())

	var remote_future: Dictionary = {
		SaveSnapshotCodec.TEXT_VERSION_KEY: SaveSchemaMigration.CURRENT_VERSION + 1,
		"snapshot": { "slot_index": second_slot },
	}
	var cloud_filename: String = LocalSaveStore.slot_filename(second_slot)
	var future_bytes: PackedByteArray = JSON.stringify(remote_future).to_utf8_buffer()
	backend.remote_saves[cloud_filename] = future_bytes
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()

	var active_playthrough: int = SaveManager._active_playthrough
	SaveManager._active_playthrough = playthrough_id
	assert(SaveManager._get_next_auto_number() == 3, "Rotation selected future snapshot in " + name)
	SaveManager._active_playthrough = active_playthrough
	assert(
		not SaveManager._repository.store.persist(first_slot, SaveFixtures.autosave(playthrough_id, 1)),
		"Future backup allowed local write in " + name,
	)
	assert(
		not SaveManager._persist_and_publish_slot(second_slot, SaveFixtures.autosave(playthrough_id, 2)),
		"Future cloud copy allowed write in " + name,
	)
	await SaveManager.wait_for_cloud_writes()
	assert(backend.remote_saves[cloud_filename] == future_bytes, "Future cloud copy was overwritten in " + name)
	assert(not FileAccess.file_exists(SaveManager._repository.store.slot_path(second_slot)), "Future cloud version was installed in " + name)
	assert(FileAccess.file_exists(SaveManager._repository.store.backup_path(first_slot)), "Future local backup was removed in " + name)

	backend.remote_saves.erase(cloud_filename)
	assert(not SaveManager._can_write_slot(second_slot), "Protected slot did not wait for revalidation in " + name)
	await SaveManager.wait_for_cloud_writes()
	assert(SaveManager._can_write_slot(second_slot), "Rotation stayed blocked after future cloud copy was removed in " + name)
	assert(
		LocalSaveStore.remove_if_present(SaveManager._repository.store.backup_path(first_slot)),
		"Could not clear isolated future local snapshot in " + name,
	)


func _test_future_cloud_preserves_offline_progress() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-future-cloud-save")
	assert(directory != null, "Could not isolate future cloud snapshot in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var data: SaveData = SaveFixtures.autosave(64, 1, 10)
	var slot_index: int = data.get_slot_index()
	var filename: String = LocalSaveStore.slot_filename(slot_index)
	assert(store.persist(slot_index, data), "Could not commit older device snapshot in " + name)
	assert(cloud.sync_slot(slot_index).failures.is_empty(), "Could not sync shared snapshot in " + name)
	var shared_revision: int = data.save_modified_at_usec
	var future_document: Dictionary = JSON.parse_string(backend.remote_saves[filename].get_string_from_utf8())
	future_document[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveSchemaMigration.CURRENT_VERSION + 1
	future_document["player"]["new_stat"] = 42
	var future_bytes: PackedByteArray = JSON.stringify(future_document).to_utf8_buffer()
	backend.remote_saves[filename] = future_bytes
	data.player.gold = 20
	assert(store.persist(slot_index, data), "Could not commit offline progression in " + name)
	var local_bytes: PackedByteArray = FileAccess.get_file_as_bytes(store.slot_path(slot_index))
	assert(data.save_modified_at_usec > shared_revision, "Offline snapshot must have a later revision in " + name)
	var result: CloudSaveSync.SyncResult = cloud.sync_slot(slot_index)
	assert(cloud.is_protected(slot_index) and result.installed.is_empty(), "Future cloud snapshot did not protect its slot in " + name)
	assert(backend.remote_saves.size() == 1 and backend.remote_saves[filename] == future_bytes, "Offline sync overwrote future data in " + name)
	assert(FileAccess.get_file_as_bytes(store.slot_path(slot_index)) == local_bytes, "Offline sync changed local progression in " + name)


func _test_account_directories() -> void:
	var guest_directory: String = SaveManager.get_save_directory()
	var first_account: String = LocalSaveStore.directory_for_account(76561198000000001)
	var second_account: String = LocalSaveStore.directory_for_account(76561198000000002)
	assert(first_account != second_account and guest_directory != first_account, "Save paths share an account in " + name)
	var original_bytes: PackedByteArray = FileAccess.get_file_as_bytes(SaveManager._repository.store.slot_path(_slot_a))
	var first_store: LocalSaveStore = LocalSaveStore.new(first_account)
	var second_store: LocalSaveStore = LocalSaveStore.new(second_account)
	assert(DirAccess.make_dir_recursive_absolute(first_account) == OK, "Could not create account directory in " + name)
	assert(first_store.read_slot(_slot_a) == null, "Account saw unassigned local save in " + name)
	_write_snapshot(first_store.slot_path(_slot_a), _slot_a, 1)
	assert(second_store.read_slot(_slot_a) == null, "Account saw another account's save in " + name)
	assert(
		FileAccess.get_file_as_bytes(SaveManager._repository.store.slot_path(_slot_a)) == original_bytes,
		"Account isolation changed guest data in " + name,
	)
	assert(DirAccess.remove_absolute(first_store.slot_path(_slot_a)) == OK, "Could not remove account fixture in " + name)
	assert(DirAccess.remove_absolute(first_account) == OK, "Could not remove account directory in " + name)


func _test_cloud_commit_failure(slot_index: int, original_bytes: PackedByteArray) -> void:
	var backup: String = SaveManager._repository.store.backup_path(slot_index)
	assert(LocalSaveStore.remove_if_present(backup), "Cannot clear backup fixture in " + name)
	assert(DirAccess.make_dir_absolute(backup) == OK, "Cannot block backup destination in " + name)
	var blocker: String = backup.path_join("blocker")
	_write_bytes(blocker, "blocker".to_utf8_buffer())
	var print_error_messages: bool = Engine.print_error_messages
	Engine.print_error_messages = false
	SaveManager._recover_and_sync_slots()
	await SaveManager.wait_for_cloud_writes()
	Engine.print_error_messages = print_error_messages
	assert(_cloud_failures.back() == CloudSaveSync.Operation.DOWNLOAD, "Failed commit was not reported in " + name)
	assert(
		FileAccess.get_file_as_bytes(SaveManager._repository.store.slot_path(slot_index)) == original_bytes,
		"Failed commit changed primary in " + name,
	)
	assert(not FileAccess.file_exists(SaveManager._repository.store._install_path(slot_index)), "Failed commit left staging file in " + name)
	assert(DirAccess.remove_absolute(blocker) == OK, "Cannot clear backup blocker in " + name)
	assert(DirAccess.remove_absolute(backup) == OK, "Cannot clear blocked backup destination in " + name)


func _test_local_commit_keeps_previous_save() -> void:
	var slot_index: int = _slot_a
	var base: String = SaveManager._repository.store.slot_path(slot_index)
	var original_bytes: PackedByteArray = FileAccess.get_file_as_bytes(base)
	var data: SaveData = SaveFixtures.autosave(PLAYTHROUGH_A, 1)
	data.save_timestamp = 50000
	assert(SaveManager._repository.store.persist(slot_index, data), "Local write failed in " + name)
	assert(SaveManager.get_slot_data(slot_index).save_timestamp == 50000, "Local write did not install snapshot in " + name)
	assert(
		FileAccess.get_file_as_bytes(SaveManager._repository.store.backup_path(slot_index)) == original_bytes,
		"Local write lost previous save in " + name,
	)


func _test_backup_rotation() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-save-rotation")
	assert(directory != null, "Could not create backup rotation fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var data: SaveData = SaveFixtures.autosave(80, 1)
	var slot_index: int = data.get_slot_index()
	var previews: Array[PackedByteArray] = [_make_preview(Color.RED), _make_preview(Color.GREEN), _make_preview(Color.BLUE)]
	for gold: int in [1, 2, 3]:
		data.player.gold = gold
		data.thumbnail_webp = previews[gold - 1]
		assert(store.persist(slot_index, data), "Could not rotate save with existing backup in " + name)
	var backup: String = store.backup_path(slot_index)
	var displaced: String = backup + ".old"
	assert(LocalSaveStore.read_snapshot(backup, slot_index).data.player.gold == 2, "Rotation lost preceding save in " + name)
	assert(LocalSaveStore.read_snapshot(backup, slot_index).data.thumbnail_webp == previews[1], "Backup lost its matching preview in " + name)
	assert(not FileAccess.file_exists(displaced), "Successful rotation left a displaced backup in " + name)
	assert(DirAccess.rename_absolute(backup, displaced) == OK, "Could not stage interrupted rotation in " + name)
	assert(DirAccess.rename_absolute(store.slot_path(slot_index), store.tmp_path(slot_index)) == OK, "Could not stage interrupted primary in " + name)
	assert(store.read_slot(slot_index, false).data.player.gold == 2, "Interrupted rotation hid the only committed backup in " + name)
	assert(store.recover(slot_index) and store.read_slot(slot_index).data.player.gold == 3, "Interrupted rotation lost pending saves in " + name)
	assert(store.read_slot(slot_index).data.thumbnail_webp == previews[2], "Recovery lost pending snapshot preview in " + name)


func _test_existing_cloud_conflict_copy() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-existing-fork")
	assert(directory != null, "Could not create existing conflict fixture in " + name)
	var store: LocalSaveStore = LocalSaveStore.new(directory.get_current_dir())
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var cloud: CloudSaveSync = CloudSaveSync.new(store, backend)
	var original: SaveData = SaveFixtures.autosave(80, 1, 12)
	var slot_index: int = original.get_slot_index()
	assert(store.persist(slot_index, original), "Could not seed local branch in " + name)

	var remote_path: String = store.directory.path_join("remote.sav")
	_write_snapshot(remote_path, slot_index, 10, 20)
	var original_filename: String = LocalSaveStore.slot_filename(slot_index)
	backend.remote_saves[original_filename] = FileAccess.get_file_as_bytes(remote_path)
	var source_hash: String = FileAccess.get_sha256(remote_path)
	var playthrough_id: int = SaveCatalog.FIRST_PLAYTHROUGH_ID + source_hash.left(12).hex_to_int() * SaveCatalog.SLOT_STRIDE
	var fork: SaveData = SaveFixtures.autosave(playthrough_id, SaveCatalog.RECOVERY_NUMBER)
	fork.cloud_conflict_source = source_hash
	fork.player.gold = 30
	assert(SaveSnapshotCodec.write(remote_path, fork) == OK, "Could not seed existing cloud fork in " + name)
	var fork_bytes: PackedByteArray = FileAccess.get_file_as_bytes(remote_path)
	backend.remote_saves[LocalSaveStore.slot_filename(fork.get_slot_index())] = fork_bytes

	var result: CloudSaveSync.SyncResult = cloud.sync_slot(slot_index)
	assert(result.failures.is_empty() and result.installed == [fork.get_slot_index()], "Matching cloud fork was not published locally in " + name)
	assert(FileAccess.get_file_as_bytes(store.slot_path(fork.get_slot_index())) == fork_bytes, "Existing fork progress changed in " + name)
	assert(
		backend.remote_saves[original_filename] == FileAccess.get_file_as_bytes(store.slot_path(slot_index)),
		"Original upload did not retry in " + name,
	)


func _test_display_name_entry() -> void:
	var fixture: FileAccess = FileAccess.create_temp(FileAccess.WRITE, "ludus-display-name", "sav")
	assert(fixture != null, "Could not create named fixture in " + name)
	var data: SaveData = SaveFixtures.autosave(PLAYTHROUGH_A, 1)
	data.display_name_modified_at_usec = 1
	data.display_name = "São / 日本語 : \"العربية\" 👩‍🚀 e\u0301"
	assert(SaveSnapshotCodec.write(fixture.get_path_absolute(), data) == OK, "Could not write named fixture in " + name)
	var snapshot: SaveReadResult = LocalSaveStore.read_snapshot(fixture.get_path_absolute(), data.get_slot_index())
	assert(snapshot != null and snapshot.data.display_name == data.display_name, "Named save lost its name in " + name)
	var catalog: SaveCatalog = SaveCatalog.new()
	var latest: SaveData = SaveFixtures.autosave(PLAYTHROUGH_A, 2)
	latest.save_timestamp = 1
	catalog.index_snapshot(snapshot.data)
	catalog.index_snapshot(latest)
	assert(catalog.get_name_entry(PLAYTHROUGH_A).display_name == data.display_name, "Unrenamed autosave hid playthrough name in " + name)
	latest.display_name_modified_at_usec = 2
	catalog.index_snapshot(latest)
	assert(catalog.get_name_entry(PLAYTHROUGH_A).display_name.is_empty(), "Older name overrode an explicit clear in " + name)


func _on_cloud_sync_failed(_slot_index: int, operation: CloudSaveSync.Operation) -> void:
	_cloud_failures.append(operation)


func _write_snapshot(path: String, slot_index: int, timestamp: int, gold: int = 0, preview: PackedByteArray = PackedByteArray()) -> void:
	var playthrough_id: int = SaveCatalog.auto_playthrough_id(slot_index)
	var data: SaveData = SaveFixtures.autosave(playthrough_id, slot_index - playthrough_id, gold)
	data.save_timestamp = timestamp
	data.save_modified_at_usec = timestamp * 1_000_000
	data.thumbnail_webp = preview
	assert(SaveSnapshotCodec.write(path, data) == OK, "Cannot write snapshot fixture in " + name + ": " + path)


func _make_preview(color: Color) -> PackedByteArray:
	var image: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(color)
	return image.save_webp_to_buffer()


func _write_bytes(path: String, bytes: PackedByteArray) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert(file != null and file.store_buffer(bytes), "Cannot write bytes in " + name + ": " + path)
