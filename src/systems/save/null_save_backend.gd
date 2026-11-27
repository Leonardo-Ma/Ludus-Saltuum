class_name NullCloudSaveBackend
extends CloudSaveBackend

## This is used so save manager doesn't care about cloud
## TODO Decouple cloud operations to a CloudSaveSyncService


func is_available() -> bool:
	return false


func upload(_remote_name: String, _local_path: String) -> bool:
	return false


func download(_remote_name: String, _local_path: String) -> bool:
	return false


func delete(_remote_name: String) -> bool:
	return false


func has_remote_save(_remote_name: String) -> bool:
	return false
