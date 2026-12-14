@tool
#! namespace Collections class EditorPreviewAdapter
extends Node

## Editor preview adapter for CollectionContainer. Queries FileSystemSingleton
## opportunistically via CheckInstance (no hard dependency), falling back to
## EditorResourcePreview and editor file-type icons.

const CheckInstance = preload("uid://cnx1roduh82r") #! resolve Singletons.CheckInstance
const CollectionContainer = preload("uid://xet37p8u2gvo") #! resolve Collections.CollectionContainer

const FS_SINGLETON_NAME = "FileSystemSingleton"
const PREVIEW_KEY = &"preview"

var singleton_path:String = CheckInstance.DEFAULT_PATH

var _container:CollectionContainer
var _fs_watched:Variant = null
var _fs_ready_hooked:bool = false
var _pending_callbacks:Dictionary = {}


static func attach(container:CollectionContainer):
	var adapter = new()
	container.add_child(adapter)
	adapter.bind_container(container)
	return adapter


func _ready() -> void:
	# Re-check after all editor plugins finish _enter_tree().
	_ensure_fs_hooks.call_deferred()


func bind_container(container:CollectionContainer) -> void:
	_container = container
	_container.request_preview_callable = request_preview
	_ensure_fs_hooks()


func request_preview(asset_path:String, apply:Callable) -> void:
	var file_exists:bool = FileAccess.file_exists(asset_path)
	var fs:Variant = _get_fs_singleton()
	var fs_ready:bool = false
	if is_instance_valid(fs):
		_ensure_fs_hooks(fs)
		fs_ready = _is_fs_ready(fs)
		if fs_ready and file_exists:
			var fs_preview:Texture2D = _get_fs_preview(fs, asset_path)
			if is_instance_valid(fs_preview):
				apply.call(fs_preview)
				return

	var type_icon:Texture2D = _get_editor_type_icon(asset_path, fs if fs_ready else null)
	if is_instance_valid(type_icon):
		apply.call(type_icon)

	if not file_exists:
		return
	var ed_interface:Variant = _get_editor_interface()
	if not is_instance_valid(ed_interface):
		return
	var previewer:Variant = ed_interface.get_resource_previewer()
	if not is_instance_valid(previewer):
		return
	_pending_callbacks[asset_path] = apply
	previewer.queue_resource_preview(asset_path, self, &"_on_resource_preview", asset_path)


func _on_resource_preview(path:String, preview:Texture2D, _thumbnail:Texture2D, userdata:Variant) -> void:
	var key:String = userdata if userdata is String else path
	var apply:Variant = _pending_callbacks.get(key)
	_pending_callbacks.erase(key)
	if not apply is Callable or not apply.is_valid():
		return
	if is_instance_valid(preview):
		apply.call(preview)
		return
	var fs:Variant = _get_fs_singleton()
	if is_instance_valid(fs) and _is_fs_ready(fs) and FileAccess.file_exists(key):
		var fs_preview:Texture2D = _get_fs_preview(fs, key)
		if is_instance_valid(fs_preview):
			apply.call(fs_preview)


func _get_fs_singleton() -> Variant:
	if singleton_path == CheckInstance.DEFAULT_PATH and not Engine.is_editor_hint():
		return null
	return CheckInstance.get_instance(FS_SINGLETON_NAME, singleton_path)


func _is_fs_ready(fs:Variant) -> bool:
	if not is_instance_valid(fs):
		return false
	if fs.has_method("_get_ready_bool"):
		return bool(fs._get_ready_bool())
	return true


func _ensure_fs_hooks(fs:Variant = null) -> void:
	if not is_instance_valid(fs):
		fs = _get_fs_singleton()
	if not is_instance_valid(fs):
		return

	var newly_discovered:bool = _fs_watched != fs
	if newly_discovered:
		_fs_watched = fs
		_fs_ready_hooked = false

	if _is_fs_ready(fs):
		_connect_fs_signals(fs)
		if newly_discovered:
			_refresh_from_fs()
	elif not _fs_ready_hooked:
		_fs_ready_hooked = true
		CheckInstance.call_on_ready(FS_SINGLETON_NAME, _on_fs_ready, singleton_path)


func _connect_fs_signals(fs:Variant) -> void:
	if fs.has_signal(&"filesystem_paths_changed"):
		if not fs.is_connected(&"filesystem_paths_changed", _on_fs_paths_changed):
			fs.connect(&"filesystem_paths_changed", _on_fs_paths_changed)
	var scene_preview:Variant = fs.get("_scene_preview")
	if is_instance_valid(scene_preview) and scene_preview.has_signal(&"cache_loaded"):
		if not scene_preview.is_connected(&"cache_loaded", _on_scene_cache_loaded):
			scene_preview.connect(&"cache_loaded", _on_scene_cache_loaded)


func _on_fs_ready() -> void:
	if not is_instance_valid(self):
		return
	var fs:Variant = _get_fs_singleton()
	if not is_instance_valid(fs):
		return
	_connect_fs_signals(fs)
	_refresh_from_fs()


func _on_fs_paths_changed(_changed:bool) -> void:
	_refresh_from_fs()


func _on_scene_cache_loaded() -> void:
	_refresh_from_fs()


func _refresh_from_fs() -> void:
	if not is_instance_valid(_container) or not is_instance_valid(_container.item_list):
		return
	var fs:Variant = _get_fs_singleton()
	if not is_instance_valid(fs) or not _is_fs_ready(fs):
		return
	for i in range(_container.item_list.item_count):
		var path:Variant = _container.item_list.get_item_metadata(i)
		if not path is String or path.is_empty() or not FileAccess.file_exists(path):
			continue
		var tex:Texture2D = _get_fs_preview(fs, path)
		if is_instance_valid(tex):
			_container.item_list.set_item_icon(i, tex)


func _get_fs_preview(fs:Variant, asset_path:String) -> Texture2D:
	# Populate _scene_preview.hash_cache for PackedScene before _get_preview checks it.
	if fs.has_method("get_file_data"):
		fs.get_file_data(asset_path)
	var preview_data:Variant = null
	if fs.has_method("_get_preview"):
		preview_data = fs._get_preview(asset_path)
	elif fs.has_method("get_preview"):
		preview_data = fs.get_preview(asset_path)
	if preview_data is Dictionary:
		var tex:Variant = preview_data.get(PREVIEW_KEY)
		if tex is Texture2D:
			return tex
	return null


func _get_editor_type_icon(asset_path:String, fs:Variant) -> Texture2D:
	if is_instance_valid(fs) and fs.has_method("get_type_icon"):
		var fs_icon:Variant = fs.get_type_icon(asset_path)
		if fs_icon is Texture2D:
			return fs_icon
	var ed_interface:Variant = _get_editor_interface()
	if not is_instance_valid(ed_interface):
		return null
	var efs:Variant = ed_interface.get_resource_filesystem()
	var file_type:String = efs.get_file_type(asset_path) if is_instance_valid(efs) else ""
	var theme:Theme = ed_interface.get_editor_theme()
	if not is_instance_valid(theme):
		return null
	if not file_type.is_empty() and theme.has_icon(file_type, &"EditorIcons"):
		return theme.get_icon(file_type, &"EditorIcons")
	return null


func _get_editor_interface() -> Variant:
	if not Engine.is_editor_hint():
		return null
	return Engine.get_singleton("EditorInterface")
