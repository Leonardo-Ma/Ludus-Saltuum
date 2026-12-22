class_name SaveReadResult
extends RefCounted

## Selected snapshot and diagnostics from decoding, storage and gameplay validation

var path: String
var data: SaveData
var issues: Array[String] = []
