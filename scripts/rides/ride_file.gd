class_name RideFile
extends RefCounted
## One CSV file of a ride's recording while it is being written (issue #26): rows are only ever
## added, and they reach the disk every second.

const FLUSH_USEC := 1000000  ## the most a killed program can lose

var path := ""
var rows := 0
var started_usec := 0  ## the ride's beginning on `Time.get_ticks_usec()`; `time_s` counts from it

var _columns: Array[String]
var _file: FileAccess
var _flushed_usec := 0


## False (and an error) when the disk refuses.
func open_file(at: String, columns: Array[String], started: int) -> bool:
	path = at
	started_usec = started
	_columns = columns
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		push_error("%s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	_file.store_line(RideLog.header(_columns))
	_file.flush()
	_flushed_usec = Time.get_ticks_usec()
	return true


func is_open() -> bool:
	return _file != null


func add(sample: Dictionary, now_usec: int) -> void:
	_file.store_line(RideLog.row(sample, _columns))
	rows += 1
	if now_usec - _flushed_usec >= FLUSH_USEC:
		_file.flush()
		_flushed_usec = now_usec


func close() -> void:
	if _file:
		_file.close()
	_file = null
