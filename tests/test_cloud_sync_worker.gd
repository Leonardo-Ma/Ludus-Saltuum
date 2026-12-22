extends ProjectTest

## Verifies CloudSyncWorker batching, result order, failure reporting, shutdown deadline and exit join on isolated storage

signal _download_started

const TEST_GRACE_PERIOD: float = 0.01


class WorkerProbe:
	var results: Array[CloudSaveSync.SyncResult] = []
	var failures: Array[CloudSaveSync.Operation] = []
	var writes_finished: int = 0


	func watch(worker: CloudSyncWorker) -> void:
		worker.result_ready.connect(_on_result_ready)
		worker.sync_failed.connect(_on_sync_failed)
		worker.writes_finished.connect(_on_writes_finished)


	func _on_result_ready(result: CloudSaveSync.SyncResult) -> void:
		results.append(result)


	func _on_sync_failed(_slot_index: int, operation: CloudSaveSync.Operation) -> void:
		failures.append(operation)


	func _on_writes_finished() -> void:
		writes_finished += 1


func run_tests() -> void:
	await _test_batched_upload()
	await _test_queue_while_running()
	_test_sync_slot_now()
	await _test_upload_failure()
	await _test_unconfigured_backend()
	await _test_shutdown_deadline()
	await _test_exit_joins_worker()
	print("CloudSyncWorker test completed.")


func _create_worker(directory: DirAccess, backend: CloudSaveBackend) -> CloudSyncWorker:
	var worker: CloudSyncWorker = CloudSyncWorker.new()
	add_child(worker)
	worker.configure(LocalSaveStore.new(directory.get_current_dir()), backend)
	return worker


func _seed(worker: CloudSyncWorker, data: SaveData) -> void:
	assert(worker._sync._store.persist(data.get_slot_index(), data), "Could not seed cloud worker fixture in " + name)


func _test_batched_upload() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-batch")
	assert(directory != null, "Could not isolate cloud batch fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var first: SaveData = SaveFixtures.autosave(40, 1)
	var second: SaveData = SaveFixtures.autosave(40, 2)
	_seed(worker, first)
	_seed(worker, second)

	worker.queue_slot(first.get_slot_index())
	worker.queue_slot(second.get_slot_index())
	assert(worker._thread == null, "Queueing started cloud work before flush in " + name)
	worker.flush()
	assert(worker._thread != null, "Flush did not start cloud work in " + name)
	await worker.wait_for_writes()
	assert(probe.results.size() == 3, "Two queued slots were not reconciled in one batch in " + name)
	assert(probe.writes_finished == 1 and probe.failures.is_empty(), "Batch did not finish cleanly once in " + name)
	assert(backend.has_remote_save(LocalSaveStore.slot_filename(first.get_slot_index())), "Batch missed first upload in " + name)
	assert(backend.has_remote_save(LocalSaveStore.slot_filename(second.get_slot_index())), "Batch missed second upload in " + name)
	worker.queue_free()


func _test_queue_while_running() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-follow-up")
	assert(directory != null, "Could not isolate cloud follow-up fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var first: SaveData = SaveFixtures.autosave(48, 1)
	var queued: SaveData = SaveFixtures.autosave(48, 2)
	_seed(worker, first)
	_seed(worker, queued)

	worker.queue_slot(first.get_slot_index())
	worker.flush()
	var running: Thread = worker._thread
	worker.queue_slot(queued.get_slot_index())
	worker.flush()
	assert(worker._thread == running, "Flush replaced running cloud work in " + name)
	await worker.wait_for_writes()
	assert(probe.results.size() == 4, "Work queued while running did not run as follow-up batch in " + name)
	assert(probe.writes_finished == 1, "Writes finished before follow-up batch in " + name)
	assert(backend.has_remote_save(LocalSaveStore.slot_filename(queued.get_slot_index())), "Follow-up batch missed upload in " + name)
	worker.queue_free()


func _test_sync_slot_now() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-now")
	assert(directory != null, "Could not isolate immediate cloud fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var data: SaveData = SaveFixtures.autosave(56, 1)
	_seed(worker, data)

	worker.sync_slot_now(data.get_slot_index())
	assert(probe.results.size() == 1 and worker._thread == null, "Immediate sync did not publish on calling thread in " + name)
	assert(backend.has_remote_save(LocalSaveStore.slot_filename(data.get_slot_index())), "Immediate sync missed upload in " + name)
	worker.queue_free()


func _test_upload_failure() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-failure")
	assert(directory != null, "Could not isolate cloud failure fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	backend.upload_succeeds = false
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var data: SaveData = SaveFixtures.autosave(64, 1)
	_seed(worker, data)

	worker.queue_slot(data.get_slot_index())
	worker.flush()
	await worker.wait_for_writes()
	assert(probe.failures == [CloudSaveSync.Operation.UPLOAD], "Upload failure was not reported once in " + name)
	assert(probe.results.size() == 2 and probe.writes_finished == 1, "Failed upload did not finish its batch in " + name)
	worker.queue_free()


func _test_unconfigured_backend() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-unconfigured")
	assert(directory != null, "Could not isolate unconfigured cloud fixture in " + name)
	var worker: CloudSyncWorker = _create_worker(directory, NullCloudSaveBackend.new())
	assert(not worker.is_configured(), "Null backend reported cloud as configured in " + name)
	worker.queue_slot(SaveCatalog.auto_slot_id(72, 1))
	worker.queue_retirement(72)
	worker.flush()
	assert(worker._thread == null and worker._pending_slots.is_empty(), "Unconfigured cloud accepted slot work in " + name)
	assert(worker._pending_retirements.is_empty(), "Unconfigured cloud accepted retirement work in " + name)
	await worker.wait_for_writes()

	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var previous: CloudSaveBackend = worker.configure(worker._sync._store, backend)
	assert(previous is NullCloudSaveBackend and worker.is_configured(), "Reconfigure did not swap idle backend in " + name)
	worker.queue_free()


func _test_shutdown_deadline() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-shutdown")
	assert(directory != null, "Could not isolate cloud shutdown fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var blocked: SaveData = SaveFixtures.autosave(80, 1)
	var queued: SaveData = SaveFixtures.autosave(80, 2)
	_seed(worker, blocked)
	_seed(worker, queued)
	var blocked_filename: String = LocalSaveStore.slot_filename(blocked.get_slot_index())
	backend.remote_saves[blocked_filename] = FileAccess.get_file_as_bytes(worker._sync._store.slot_path(blocked.get_slot_index()))
	backend.download_gate = Semaphore.new()
	backend.download_started = _download_started.emit

	worker.queue_slot(blocked.get_slot_index())
	worker.flush()
	await _download_started
	worker.queue_slot(queued.get_slot_index())
	await worker.finish_shutdown(TEST_GRACE_PERIOD)
	assert(backend.download_cancelled, "Shutdown deadline did not cancel blocked transfer in " + name)
	assert(worker._pending_slots.is_empty(), "Shutdown deadline kept queued work in " + name)
	await worker.wait_for_writes()
	assert(worker._thread == null and probe.writes_finished == 1, "Cancelled batch did not finish in " + name)
	assert(not backend.has_remote_save(LocalSaveStore.slot_filename(queued.get_slot_index())), "Queued work ran after deadline in " + name)
	worker.queue_slot(queued.get_slot_index())
	assert(worker._pending_slots.is_empty(), "Cancelled worker accepted new work in " + name)
	worker.queue_free()


func _test_exit_joins_worker() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-worker-exit")
	assert(directory != null, "Could not isolate cloud exit fixture in " + name)
	var backend: FakeCloudBackend = FakeCloudBackend.new()
	var worker: CloudSyncWorker = _create_worker(directory, backend)
	var probe: WorkerProbe = WorkerProbe.new()
	probe.watch(worker)
	var data: SaveData = SaveFixtures.autosave(88, 1)
	_seed(worker, data)
	var filename: String = LocalSaveStore.slot_filename(data.get_slot_index())
	backend.remote_saves[filename] = FileAccess.get_file_as_bytes(worker._sync._store.slot_path(data.get_slot_index()))
	backend.download_gate = Semaphore.new()
	backend.download_started = _download_started.emit

	worker.queue_slot(data.get_slot_index())
	worker.flush()
	await _download_started
	remove_child(worker)
	assert(worker._thread == null and backend.download_cancelled, "Exit did not cancel and join cloud work in " + name)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(probe.results.is_empty() and probe.writes_finished == 0, "Joined batch was published after exit in " + name)
	worker.free()
