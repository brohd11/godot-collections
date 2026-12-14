@tool
extends RefCounted
## Tests CollectionContainer's backup icon + path-safe preview callbacks,
## EditorPreviewAdapter's optional FileSystemSingleton integration via CheckInstance,
## and CollectionPanel's default wiring + callback injection override.

const CollectionContainer = preload("res://addons/_lib/collections/src/class/collection_container.gd")
const CollectionPanel = preload("res://addons/_lib/collections/src/class/collection_panel.gd")
const EditorPreviewAdapter = preload("res://addons/_lib/collections/src/class/editor_preview_adapter.gd")

const TEST_SINGLETON_PATH = "TestCollectionsSingletons"
const EXISTING_FILE_A = "res://addons/_lib/collections/package.cfg"
const EXISTING_FILE_B = "res://addons/_lib/collections/LICENSE"
const MISSING_FILE = "res://addons/_lib/collections/__does_not_exist__.tscn"


static func run_tests() -> Dictionary:
	var out:Array = []
	var failures:int = 0

	failures += _test_default_and_explicit_icons(out)
	failures += _test_sync_and_async_callbacks(out)
	failures += _test_adapter_no_fs_singleton(out)
	failures += _test_adapter_ready_fs_singleton(out)
	failures += _test_adapter_unready_fs_singleton(out)
	failures += _test_collection_panel_injection(out)

	out.push_front("collections preview adapter tests: %d failure(s)" % failures)
	return {"result": failures, "output": out}


static func _make_tex(r:float = 1.0) -> ImageTexture:
	var img = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(r, 0.2, 0.2, 1.0))
	return ImageTexture.create_from_image(img)


static func _test_default_and_explicit_icons(out:Array) -> int:
	var failures:int = 0
	var default_tex = _make_tex(0.1)
	var explicit_tex = _make_tex(0.9)
	var calls:Array = []

	var container = CollectionContainer.new()
	container.default_icon = default_tex
	container.request_preview_callable = func(path:String, _apply:Callable):
		calls.append(path)
	container._build_nodes()

	container._add_item(EXISTING_FILE_A)
	failures += _expect(out, "default_icon applied when icon is null",
		container.item_list.get_item_icon(0) == default_tex)
	failures += _expect(out, "request_preview_callable called for null icon",
		calls == [EXISTING_FILE_A])

	container._add_item(EXISTING_FILE_B, explicit_tex)
	failures += _expect(out, "explicit icon preserved",
		container.item_list.get_item_icon(1) == explicit_tex)
	failures += _expect(out, "request_preview_callable skipped for explicit icon",
		calls.size() == 1)

	container.free()
	return failures


static func _test_sync_and_async_callbacks(out:Array) -> int:
	var failures:int = 0
	var default_tex = _make_tex(0.1)
	var sync_tex = _make_tex(0.4)
	var async_tex_a = _make_tex(0.6)
	var async_tex_b = _make_tex(0.8)

	# Sync delivery during _add_item (metadata must be set before _request_preview).
	var sync_container = CollectionContainer.new()
	sync_container.default_icon = default_tex
	sync_container.request_preview_callable = func(_path:String, apply:Callable):
		apply.call(sync_tex)
	sync_container._build_nodes()
	sync_container._add_item(EXISTING_FILE_A)
	failures += _expect(out, "sync callback applies icon immediately",
		sync_container.item_list.get_item_icon(0) == sync_tex)
	sync_container.free()

	# Async delivery after move and remove must resolve by path, not stale index.
	var pending:Dictionary = {}
	var async_container = CollectionContainer.new()
	async_container.default_icon = default_tex
	async_container.request_preview_callable = func(path:String, apply:Callable):
		pending[path] = apply
	async_container._build_nodes()
	async_container._add_item(EXISTING_FILE_A)
	async_container._add_item(EXISTING_FILE_B)

	# Move B (index 1) -> index 0, then remove A (now at index 1).
	async_container._move_item(1, 0, false)
	async_container.remove_item([1])

	pending[EXISTING_FILE_B].call(async_tex_b)
	pending[EXISTING_FILE_A].call(async_tex_a) # Removed item: must safely no-op.

	failures += _expect(out, "async callback follows moved item by path",
		async_container.item_list.item_count == 1
		and async_container.item_list.get_item_metadata(0) == EXISTING_FILE_B
		and async_container.item_list.get_item_icon(0) == async_tex_b)

	pending.clear()
	async_container.refresh_previews()
	failures += _expect(out, "refresh_previews re-requests all items",
		pending.has(EXISTING_FILE_B) and pending.size() == 1)

	async_container.free()
	return failures


static func _test_adapter_no_fs_singleton(out:Array) -> int:
	var failures:int = 0
	var default_tex = _make_tex(0.1)

	var container = CollectionContainer.new()
	container.default_icon = default_tex
	container._build_nodes()
	var adapter = EditorPreviewAdapter.attach(container)
	adapter.singleton_path = TEST_SINGLETON_PATH

	container._add_item(EXISTING_FILE_A)
	failures += _expect(out, "missing FileSystemSingleton keeps default_icon cleanly",
		container.item_list.get_item_icon(0) == default_tex)

	container.free()
	return failures


static func _test_adapter_ready_fs_singleton(out:Array) -> int:
	var failures:int = 0
	var root:Node = Engine.get_main_loop().root
	var holder = Node.new()
	holder.name = TEST_SINGLETON_PATH
	root.add_child(holder)

	var mock_fs = MockFileSystemSingleton.new()
	mock_fs.name = EditorPreviewAdapter.FS_SINGLETON_NAME
	mock_fs.ready_flag = true
	holder.add_child(mock_fs)

	var default_tex = _make_tex(0.1)
	var scene_tex = _make_tex(0.5)
	var type_tex = _make_tex(0.7)
	var broken_tex = _make_tex(0.2)
	var late_tex = _make_tex(0.9)

	mock_fs.previews[EXISTING_FILE_A] = {&"preview": scene_tex}
	mock_fs.type_icons[EXISTING_FILE_B] = type_tex
	mock_fs.type_icons[MISSING_FILE] = broken_tex

	var container = CollectionContainer.new()
	container.default_icon = default_tex
	container._build_nodes()
	var adapter = EditorPreviewAdapter.attach(container)
	adapter.singleton_path = TEST_SINGLETON_PATH
	adapter.bind_container(container)

	container._add_item(EXISTING_FILE_A)
	failures += _expect(out, "FS preview applied when hash populated via get_file_data",
		container.item_list.get_item_icon(0) == scene_tex)
	failures += _expect(out, "get_file_data called before _get_preview",
		mock_fs.call_log.size() >= 2
		and mock_fs.call_log[0] == "get_file_data:" + EXISTING_FILE_A
		and mock_fs.call_log[1] == "_get_preview:" + EXISTING_FILE_A)

	container._add_item(EXISTING_FILE_B)
	failures += _expect(out, "falls back to FS get_type_icon when preview is null",
		container.item_list.get_item_icon(1) == type_tex)

	mock_fs.call_log.clear()
	container._add_item(MISSING_FILE)
	failures += _expect(out, "missing file skips _get_preview and uses type icon",
		container.item_list.get_item_icon(2) == broken_tex
		and not mock_fs.call_log.has("_get_preview:" + MISSING_FILE))

	# Simulate SceneThumbnail.cache_loaded revealing a newly loaded preview for FILE_B.
	mock_fs.previews[EXISTING_FILE_B] = {&"preview": late_tex}
	mock_fs._scene_preview.cache_loaded.emit()
	failures += _expect(out, "cache_loaded signal refreshes newly cached scene preview",
		container.item_list.get_item_icon(1) == late_tex)

	# Simulate filesystem_paths_changed after generating a fresh thumbnail for FILE_A.
	var regenerated_tex = _make_tex(0.3)
	mock_fs.previews[EXISTING_FILE_A] = {&"preview": regenerated_tex}
	mock_fs.filesystem_paths_changed.emit(false)
	failures += _expect(out, "filesystem_paths_changed refreshes updated preview",
		container.item_list.get_item_icon(0) == regenerated_tex)

	container.free()
	holder.free()
	return failures


static func _test_adapter_unready_fs_singleton(out:Array) -> int:
	var failures:int = 0
	var root:Node = Engine.get_main_loop().root
	var holder = Node.new()
	holder.name = TEST_SINGLETON_PATH
	root.add_child(holder)

	var mock_fs = MockFileSystemSingleton.new()
	mock_fs.name = EditorPreviewAdapter.FS_SINGLETON_NAME
	mock_fs.ready_flag = false
	holder.add_child(mock_fs)

	var default_tex = _make_tex(0.1)
	var scene_tex = _make_tex(0.6)
	mock_fs.previews[EXISTING_FILE_A] = {&"preview": scene_tex}

	var container = CollectionContainer.new()
	container.default_icon = default_tex
	container._build_nodes()
	var adapter = EditorPreviewAdapter.attach(container)
	adapter.singleton_path = TEST_SINGLETON_PATH
	adapter.bind_container(container)

	container._add_item(EXISTING_FILE_A)
	failures += _expect(out, "unready FS singleton does not call get_file_data/_get_preview",
		mock_fs.call_log.is_empty()
		and container.item_list.get_item_icon(0) == default_tex)
	failures += _expect(out, "unready FS singleton registers call_on_ready",
		mock_fs.ready_callbacks.size() == 1)

	mock_fs.mark_ready()
	failures += _expect(out, "marking FS ready populates queued items with scene preview",
		container.item_list.get_item_icon(0) == scene_tex)

	container.free()
	holder.free()
	return failures


static func _test_collection_panel_injection(out:Array) -> int:
	var failures:int = 0
	var injected_tex = _make_tex(0.75)

	# Default: CollectionPanel attaches EditorPreviewAdapter.
	var default_panel = CollectionPanel.new()
	default_panel._build_nodes()
	failures += _expect(out, "CollectionPanel attaches EditorPreviewAdapter by default",
		is_instance_valid(default_panel.preview_adapter)
		and default_panel.collection_container.request_preview_callable.is_valid())

	# Runtime override via set_preview_callable replaces adapter and refreshes items.
	default_panel.collection_container._build_nodes()
	default_panel.collection_container._add_item(EXISTING_FILE_A)
	default_panel.set_preview_callable(func(_path:String, apply:Callable):
		apply.call(injected_tex))
	failures += _expect(out, "set_preview_callable overrides adapter and refreshes icon",
		default_panel.preview_adapter == null
		and default_panel.collection_container.item_list.get_item_icon(0) == injected_tex)
	default_panel.free()

	# Pre-build override skips creating EditorPreviewAdapter.
	var custom_panel = CollectionPanel.new()
	custom_panel.request_preview_callable = func(_path:String, apply:Callable):
		apply.call(injected_tex)
	custom_panel._build_nodes()
	failures += _expect(out, "pre-set request_preview_callable skips EditorPreviewAdapter",
		custom_panel.preview_adapter == null
		and custom_panel.collection_container.request_preview_callable == custom_panel.request_preview_callable)
	custom_panel.free()

	return failures


static func _expect(out:Array, label:String, cond:bool, detail:String = "") -> int:
	if cond:
		out.append("  PASS: %s" % label)
		return 0
	out.append("  FAIL: %s%s" % [label, "" if detail.is_empty() else " (%s)" % detail])
	return 1


class MockScenePreview extends Node:
	signal cache_loaded


class MockFileSystemSingleton extends Node:
	signal filesystem_paths_changed(changed:bool)

	var ready_flag:bool = false
	var _scene_preview:MockScenePreview
	var hashed_paths:Dictionary = {}
	var previews:Dictionary = {}
	var type_icons:Dictionary = {}
	var call_log:Array[String] = []
	var ready_callbacks:Array[Callable] = []

	func _init() -> void:
		_scene_preview = MockScenePreview.new()
		add_child(_scene_preview)

	func _get_ready_bool() -> bool:
		return ready_flag

	func call_on_ready(cb:Callable) -> void:
		if ready_flag:
			cb.call()
		else:
			ready_callbacks.append(cb)

	func mark_ready() -> void:
		ready_flag = true
		var cbs = ready_callbacks.duplicate()
		ready_callbacks.clear()
		for cb in cbs:
			cb.call()

	func get_file_data(path:String) -> Dictionary:
		call_log.append("get_file_data:" + path)
		hashed_paths[path] = true
		return {}

	func _get_preview(path:String) -> Variant:
		call_log.append("_get_preview:" + path)
		if not hashed_paths.has(path):
			return null
		return previews.get(path)

	func get_type_icon(path:String) -> Variant:
		return type_icons.get(path)
