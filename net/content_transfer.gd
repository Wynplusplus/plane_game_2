class_name ContentTransfer
extends RefCounted
## Sends content packs from a server to a joining client in chunks, and receives them
## safely: only data files at expected paths, sizes capped by the manifest, files written
## in order, and the finished pack must hash to exactly what the server announced before
## it is moved into the cache (user://content_cache/<hash>/) and loaded through the normal
## validator.

const CHUNK := 16 * 1024

var entry: Dictionary = {}           # manifest entry being received {id, version, hash, bytes}
var received := 0
var _dir := ""
var _written: Dictionary = {}        # rel path -> bytes written

## Allowed paths inside a pack (the same set Content loads).
static func is_safe_path(rel: String) -> bool:
	if rel == "pack.json":
		return true
	var parts := rel.split("/")
	if parts.size() != 2 or not parts[0] in ["aircraft", "guns", "maps"]:
		return false
	var f := parts[1]
	if not f.is_valid_filename() or f.begins_with(".") or f.length() > 80:
		return false
	return f.ends_with(".json") or (parts[0] == "maps" and f.ends_with(".png"))

## Server: the pack's files as [[rel, bytes], ...].
static func read_pack(dir: String) -> Array:
	var out := []
	for rel in Content.pack_files(dir):
		out.append([rel, FileAccess.get_file_as_bytes(dir.path_join(rel))])
	return out

## Client: start receiving a pack. Returns an error text or "".
func begin(e: Dictionary) -> String:
	var bytes: Variant = e.get("bytes")
	var hash: String = str(e.get("hash", ""))
	if not (bytes is int or bytes is float) or int(bytes) <= 0 or int(bytes) > Content.MAX_PACK_BYTES:
		return "pack \"%s\" is too large (%s bytes)" % [e.get("id"), bytes]
	if hash.length() != 64 or not hash.is_valid_hex_number():
		return "bad pack hash"
	entry = e
	received = 0
	_written.clear()
	_dir = Content.CACHE_DIR.path_join("incoming_" + hash)
	_remove_dir(_dir)
	DirAccess.make_dir_recursive_absolute(_dir)
	return ""

func progress() -> float:
	return clampf(float(received) / maxf(float(entry.get("bytes", 1)), 1.0), 0.0, 1.0)

## Client: one chunk of a file. Chunks of a file arrive in order (reliable channel).
func add_chunk(rel: String, offset: int, data: PackedByteArray) -> String:
	if entry.is_empty():
		return "unexpected pack data"
	if not is_safe_path(rel):
		return "refused file \"%s\" in pack \"%s\"" % [rel, entry.id]
	if not _written.has(rel) and _written.size() >= Content.MAX_FILES:
		return "too many files in pack \"%s\"" % entry.id
	if offset != int(_written.get(rel, 0)):
		return "pack data out of order"
	received += data.size()
	if received > int(entry.bytes):
		return "pack \"%s\" is larger than announced" % entry.id
	var path := _dir.path_join(rel)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return "cannot write %s" % path
	f.seek_end()
	f.store_buffer(data)
	f.close()
	_written[rel] = offset + data.size()
	return ""

## Client: all chunks are in. Verifies the hash and moves the pack into the cache.
## Returns an error text or "".
func finish() -> String:
	var hash: String = entry.hash
	if Content.pack_hash(_dir) != hash:
		_remove_dir(_dir)
		return "pack \"%s\" did not arrive intact (hash mismatch)" % entry.id
	var final := Content.CACHE_DIR.path_join(hash)
	_remove_dir(final)
	var err := DirAccess.rename_absolute(_dir, final)
	entry = {}
	return "" if err == OK else "cannot store the pack (%s)" % error_string(err)

static func _remove_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_remove_dir(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
