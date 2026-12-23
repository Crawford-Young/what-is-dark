class_name RideFile
extends RefCounted
## One CSV file of a ride's recording while it is being written (issue #26): rows are only ever
## added, and they reach the disk every second. A program that is killed or a disk that fills up can
## leave the last line torn: a reader drops a last line that has no line break.

signal lost  ## the disk refused rows; the file is closed and stays as it is

const FLUSH_USEC := 1000000  ## the most a killed program can lose

var path := ""
var rows := 0
var started_usec := 0  ## the ride's beginning on `Time.get_ticks_usec()`; `time_s` counts from it

var _columns: Array[String]
var _file: FileAccess
var _flushed_usec := 0
var _is_cut := false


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
	_flush()
	_flushed_usec = Time.get_ticks_usec()
	if _is_refused():
		close()
	return is_open()


func is_open() -> bool:
	return _file != null


func add(sample: Dictionary, now_usec: int) -> void:
	_file.store_line(RideLog.row(sample, _columns))
	rows += 1
	if now_usec - _flushed_usec >= FLUSH_USEC:
		_flush()
		_flushed_usec = now_usec
	if _is_refused():
		close()


## The one place that tells of a refused row, so it is told once per file.
func close() -> void:
	if not is_open():
		return
	_flush()
	var refused := _is_refused()
	_file.close()
	_file = null
	if refused:
		push_error("%s: the disk took no more rows; it may be full" % path)
		lost.emit()


## Rows wait in memory, and the engine says nothing when a full disk refuses them here: only the
## place in the file falls back to where the disk stopped.
func _flush() -> void:
	var at := _file.get_position()
	_file.flush()
	_is_cut = _is_cut or _file.get_position() < at


func _is_refused() -> bool:
	return _is_cut or _file.get_error() != OK
