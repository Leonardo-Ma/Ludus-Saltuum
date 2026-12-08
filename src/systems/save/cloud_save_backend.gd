@abstract class_name CloudSaveBackend
extends RefCounted

## Interface for cloud save synchronization backends


@abstract func is_available() -> bool


@abstract func upload(cloud_filename: String, local_path: String) -> bool


@abstract func download(cloud_filename: String, local_path: String) -> bool


@abstract func delete(cloud_filename: String) -> bool


@abstract func has_remote_save(cloud_filename: String) -> bool


## Lists cloud filenames available for discovery
func list_save_files() -> PackedStringArray:
	return PackedStringArray()


## Releases provider state associated with a completed background job
func finish_background_io() -> void:
	pass


## Wakes any background I/O waiting for a provider callback during shutdown
func cancel_background_io() -> void:
	pass
