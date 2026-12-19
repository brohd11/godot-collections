#! namespace Collections class Manager

# Defensive: collections passed in may be objects of another plugin's vendored copy.
#! gdp-strip-cast CollectionBase
const CollectionBase = preload("uid://b8qt60cdgm5eb") #! resolve Collections.Base

const Confirmation = preload("uid://dwhlbgevd62gg") #! resolve Dialogs.Handlers.Confirmation

var collections_dir = "user://addons/collections/"
var collections:= {}

signal collections_updated

func _update_collections():
	load_all_collections()
	collections_updated.emit()

func collection_valid(collection:CollectionBase):
	if not is_instance_valid(collection): return false
	return collections.has(collection.get_collection_name())

func get_collections():
	return collections.values()

func has_collection_object(collection:CollectionBase):
	for col in collections.values():
		if col == collection:
			return true
	return false

func has_collection(collection_name:String):
	return collections.has(collection_name)

func get_collection(collection_name:String) -> CollectionBase:
	return collections.get(collection_name)

func refresh_collection(collection:CollectionBase):
	if not is_instance_valid(collection): return
	return collections.get(collection.get_collection_name())

func load_all_collections():
	for _name in collections.keys():
		var collection = collections[_name]
		var path = _get_collection_path(collection)
		if not FileAccess.file_exists(path):
			collections.erase(_name)
	
	DirAccess.make_dir_recursive_absolute(collections_dir)
	var files = DirAccess.get_files_at(collections_dir)
	for f in files:
		var path = collections_dir.path_join(f)
		if f.get_extension() != _EXTENSION:
			continue
		var collection = _load_collection_file(path)
		if collection == null:
			continue
		# Refresh in place: callers hold these objects, and replacing them leaves stale copies.
		var existing = collections.get(collection.get_collection_name())
		if existing != null:
			existing.from_dict(collection.to_dict())
		else:
			collections[collection.get_collection_name()] = collection

func _load_collection_file(path:String) -> CollectionBase:
	var text = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	var collection = CollectionBase.new()
	if not parsed is Dictionary or not collection.from_dict(parsed):
		printerr("Could not read collection file: %s" % path)
		return null
	return collection

func new_collection(_name:="", add_to_manager:=true):
	var collection = CollectionBase.new()
	if _name != "":
		collection.set_collection_name(_name)
	if not add_to_manager:
		return collection
	add_collection(collection)
	return collection

func add_collection(collection:CollectionBase):
	if collection.get_collection_name() in collections.keys():
		print("Collection already exists: %s" % collection.get_collection_name())
		return
	collections[collection.get_collection_name()] = collection
	save_all_collections()


func save_collection(collection, update:=true):
	if collection == null: return
	_write_collection(collection)
	if update:
		_update_collections()



func save_all_collections():
	for collection in collections.values():
		save_collection(collection, false)
	_update_collections()


## Asks first unless [param confirm] is false.
func erase_collection(collection:CollectionBase, confirm:=true):
	var collection_name = collection.get_collection_name()
	if confirm:
		var conf = Confirmation.new("Delete collection: %s" % collection_name)
		# handled emits a Response (always truthy), so read its payload: true only for OK.
		var resp = await conf.handled
		if resp.cancelled or resp.payload != true:
			return
	DirAccess.remove_absolute(_get_collection_path(collection))
	collections.erase(collection_name)
	_update_collections()

func rename_collection(collection:CollectionBase, new_name:String):
	if collection.get_collection_name() == new_name:
		print("Collection name equals new name: %s" % new_name)
		return false
	if collections.has(new_name):
		printerr("Collection name already used: %s" % new_name)
		return false
	
	var old_name = collection.get_collection_name()
	collections.erase(old_name)
	var old_file_path = _get_collection_path(collection)
	collection.set_collection_name(new_name)
	collections[new_name] = collection
	save_collection(collection, false)
	DirAccess.remove_absolute(old_file_path)
	collections_updated.emit()
	return true

func _write_collection(collection:CollectionBase) -> Error:
	DirAccess.make_dir_recursive_absolute(collections_dir)
	var path = _get_collection_path(collection)
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		var err = FileAccess.get_open_error()
		printerr("Could not save collection: %s (%s)" % [path, error_string(err)])
		return err
	file.store_string(JSON.stringify(collection.to_dict(), "\t"))
	return OK

func _get_collection_path(collection:CollectionBase):
	var save_name = collection.get_collection_name().replace("/", "_")
	return collections_dir.path_join(save_name) + "." + _EXTENSION

const _EXTENSION = "json"
