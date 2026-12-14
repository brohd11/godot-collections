#! namespace Collections class CollectionPanel
extends VBoxContainer

const CollectionContainer = preload("uid://xet37p8u2gvo") #! resolve Collections.CollectionContainer
const EditorPreviewAdapter = preload("res://addons/_lib/collections/src/class/editor_preview_adapter.gd") #! resolve Collections.EditorPreviewAdapter
const EditorGlobalSignals = preload("uid://0q57q1dlbmxy") #! resolve UtilE.EditorGlobalSignals

const Options = UtilR.Nodes.PopupMenus.Placer.Options
const Placer = UtilR.Nodes.PopupMenus.Placer

var right_click_handler:Placer
var collection_container:CollectionContainer
var preview_adapter:EditorPreviewAdapter
var request_preview_callable:Callable
var collections_button:Button
var options_button:Button

var _dock_data:Dictionary
var _signal_busses:Array[StringName] = [&"rt_send_asset"] # default for ray tool

func get_dock_data():
	var data = {}
	if collection_container.current_collection_valid():
		data[Data.CURRENT_COLLECTION] = collection_container.current_collection.get_collection_name()
	data[Data.SIGNAL_BUSSES] = PackedStringArray(_signal_busses)
	return data

func set_dock_data(data:Dictionary):
	_dock_data = data
	_set_signal_busses(_dock_data.get(Data.SIGNAL_BUSSES, _signal_busses))


func _ready() -> void:
	_build_nodes()
	
	var current_collection = _dock_data.get(Data.CURRENT_COLLECTION)
	if current_collection != null:
		collection_container.set_current_collection_by_name(current_collection)
	_update_collections_button()

func _build_nodes():
	if is_instance_valid(collection_container):
		return
	
	right_click_handler = Placer.new()
	add_child(right_click_handler)
	
	name = "Collection"
	
	var header_hbox = HBoxContainer.new()
	add_child(header_hbox)
	
	collections_button = _new_button("FileThumbnail", _on_collections_button_pressed)
	header_hbox.add_child(collections_button)
	collections_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	collections_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	collections_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	collections_button.clip_text = true
	
	options_button = _new_button("TripleBar", _on_options_button_pressed)
	options_button.tooltip_text = "Options"
	header_hbox.add_child(options_button)
	
	collection_container = CollectionContainer.new()
	collection_container.single_row = false
	collection_container.panel_margin = 0
	add_child(collection_container)
	if request_preview_callable.is_valid():
		collection_container.request_preview_callable = request_preview_callable
	else:
		preview_adapter = EditorPreviewAdapter.attach(collection_container)
	collection_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	collection_container.current_collection_changed.connect(_update_collections_button)
	collection_container.left_clicked.connect(_on_left_clicked)
	collection_container.right_clicked.connect(_on_right_clicked)


func set_preview_callable(callable:Callable) -> void:
	request_preview_callable = callable
	if not is_instance_valid(collection_container):
		return
	if is_instance_valid(preview_adapter):
		preview_adapter.queue_free()
		preview_adapter = null
	if request_preview_callable.is_valid():
		collection_container.request_preview_callable = request_preview_callable
	else:
		preview_adapter = EditorPreviewAdapter.attach(collection_container)
	collection_container.refresh_previews()


func _on_left_clicked():
	var selected_paths = collection_container.get_selected_paths()
	for bus_name in _signal_busses:
		EditorGlobalSignals.signal_emitv(bus_name, [selected_paths])

func _on_right_clicked():
	var options = Options.new()
	options.add_option("Remove Asset(s)", collection_container.remove_item.bind(collection_container.get_selected_indexes()), ["Clear"])
	right_click_handler.display_popup(options)


func _on_collections_button_pressed():
	var options = get_collections_options(collection_container)
	right_click_handler.display_on_control(options, collections_button)


func _on_options_button_pressed():
	var options = Options.new()
	options.add_option("Signals", _show_signal_dialog, ["Signal"])
	options.add_option_data("Signals", [Color(5,5,5)])
	right_click_handler.display_on_control(options, options_button)

func _show_signal_dialog():
	var new_signals = await EditorGlobalSignals.pick_signals_dialog(_signal_busses)
	if new_signals == null:
		return
	_set_signal_busses(new_signals)

func _set_signal_busses(new_busses):
	var busses:Array[StringName] = []
	for bus_name in new_busses:
		busses.append(StringName(bus_name))
	_signal_busses = busses


func _update_collections_button():
	var display_name = collection_container.get_current_collection_display_name()
	collections_button.text = display_name
	collections_button.tooltip_text = display_name

func _new_button(icon_name:String, callable:Callable) -> Button:
	var button = Button.new()
	button.theme_type_variation = &"FlatButton"
	button.flat = true
	button.pressed.connect(callable)
	if Engine.is_editor_hint():
		var ed_interface = Engine.get_singleton("EditorInterface")
		if is_instance_valid(ed_interface):
			button.icon = ed_interface.get_editor_theme().get_icon(icon_name, "EditorIcons")
	return button


static func get_collections_options(_collection_container:CollectionContainer):
	var options = Options.new()
	var collections = _collection_container.get_collections()
	if not collections.is_empty():
		for collection in collections:
			var _name:String = collection.get_collection_name()
			var icons = ["Load"]
			for i in range(_name.get_slice_count("/")):
				icons.append(null)
			options.add_option("Load/" + _name, _collection_container.set_current_collection.bind(collection), icons)
	
	if not _collection_container.current_collection_valid():
		options.add_option("Save New Collection", _collection_container.save_collection, ["Save"])
	
	if _collection_container.item_list.item_count > 0:
		options.add_option("New/From Current", _collection_container.unload_current_collection.bind(true), ["New", null])
	options.add_option("New/Empty", _collection_container.unload_current_collection.bind(false), ["New", null])
	
	if not collections.is_empty():
		for collection in collections:
			var _name:String = collection.get_collection_name()
			var icons = ["Remove"]
			for i in range(_name.get_slice_count("/")):
				icons.append(null)
			options.add_option("Delete/" + _name, _collection_container.erase_collection.bind(collection), icons)
	
	return options


class Data:
	const CURRENT_COLLECTION = &"collection_panel.data.current_collection"
	const SIGNAL_BUSSES = &"collection_panel.data.signal_busses"
