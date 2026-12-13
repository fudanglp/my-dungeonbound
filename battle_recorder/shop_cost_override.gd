extends Node

const POLL_SECONDS := 0.1
const OVERRIDE_COST := -1
const ITEM_COST := 1
const SPECIAL_COST := 1
const LOG_PATH := "user://shop_cost_override.log"

var _poll_left := 0.0
var _changed := {}
var _wheel_buttons := {}
var _wheel_currency_snapshots := {}
var _wheel_state_snapshots := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_poll_left -= delta if delta > 0.0 else POLL_SECONDS
	if _poll_left > 0.0:
		return
	_poll_left = POLL_SECONDS
	_apply_to_shops()
	_apply_to_special_encounters()


func _apply_to_shops() -> void:
	for shop in get_tree().root.find_children("ShopEncounter", "", true, false):
		if not is_instance_valid(shop) or shop.is_queued_for_deletion():
			continue
		_apply_to_node(shop)
		_apply_item_price(shop)
		for child in shop.find_children("*", "", true, false):
			_apply_to_node(child)
			_apply_item_price(child)


func _apply_to_node(node: Node) -> void:
	for property_info in node.get_property_list():
		var property_name := str(property_info.get("name", ""))
		if not _is_cost_property(property_name, property_info):
			continue
		var current = node.get(property_name)
		if typeof(current) not in [TYPE_INT, TYPE_FLOAT] or current == OVERRIDE_COST:
			continue
		node.set(property_name, OVERRIDE_COST)
		var key := "%s:%s" % [node.get_path(), property_name]
		if not _changed.has(key):
			_changed[key] = true
			_write("%s = %s" % [key, str(OVERRIDE_COST)])


func _apply_item_price(node: Node) -> void:
	if not _has_item(node):
		return
	var property_info := _property_info(node, "price")
	if property_info.is_empty():
		return
	var current = node.get("price")
	if typeof(current) not in [TYPE_INT, TYPE_FLOAT] or current == ITEM_COST:
		return
	node.set("price", ITEM_COST)
	var key := "%s:price" % node.get_path()
	if not _changed.has(key):
		_changed[key] = true
		_write("%s = %s" % [key, str(ITEM_COST)])


func _apply_to_special_encounters() -> void:
	for node in get_tree().root.find_children("*", "", true, false):
		if not _is_special_encounter(node):
			continue
		if _is_wheel_encounter(node):
			_track_wheel_buttons(node)
		_apply_special_node(node)
		for child in node.find_children("*", "", true, false):
			_apply_special_node(child)
	var roguelite := get_node_or_null("/root/Roguelite")
	if roguelite != null:
		_apply_wheel_state(roguelite)


func _is_wheel_encounter(node: Node) -> bool:
	if node.name == &"WheelEncounter":
		return true
	var script = node.get_script()
	if script == null:
		return false
	return str(script.resource_path).to_lower().ends_with("wheel_encounter.gd")


func _track_wheel_buttons(room: Node) -> void:
	for button in room.find_children("*", "BaseButton", true, false):
		if not is_instance_valid(button) or button.is_queued_for_deletion():
			continue
		var instance_id := button.get_instance_id()
		if _wheel_buttons.has(instance_id):
			continue
		if not _looks_like_spin_button(button):
			continue
		var down_callback := _on_wheel_button_down.bind(button)
		var pressed_callback := _on_wheel_button_pressed.bind(button)
		button.button_down.connect(down_callback)
		button.pressed.connect(pressed_callback)
		_wheel_buttons[instance_id] = true
		_write("%s: tracked spin button" % button.get_path())


func _looks_like_spin_button(button: Node) -> bool:
	var text := "%s %s %s" % [
		str(button.name).to_lower(),
		str(button.get("text")).to_lower(),
		str(button.get("tooltip_text")).to_lower()
	]
	for marker in ["spin", "roll", "wheel", "命运之轮", "转盘", "旋转"]:
		if text.contains(marker):
			return true
	return false


func _on_wheel_button_down(button: Node) -> void:
	_snapshot_wheel_spin_count(button)
	var game := get_node_or_null("/root/Global")
	if game == null or not "character_currency" in game:
		return
	var run = game.get("current_run")
	if run == null or not "character_id" in run:
		return
	var character_id := str(run.get("character_id"))
	var currencies = game.get("character_currency")
	if typeof(currencies) != TYPE_DICTIONARY or not currencies.has(character_id):
		return
	var current := int(currencies[character_id])
	if current <= SPECIAL_COST or _wheel_currency_snapshots.has(button.get_instance_id()):
		return
	_set_currency(game, currencies, character_id, SPECIAL_COST)
	_wheel_currency_snapshots[button.get_instance_id()] = {
		"game": weakref(game),
		"character_id": character_id,
		"before": current
	}
	_write("%s: temporary currency %d -> %d" % [button.get_path(), current, SPECIAL_COST])


func _on_wheel_button_pressed(button: Node) -> void:
	var instance_id := button.get_instance_id()
	if not _wheel_currency_snapshots.has(instance_id) and not _wheel_state_snapshots.has(instance_id):
		return
	var timer := get_tree().create_timer(0.05)
	timer.timeout.connect(_restore_wheel_currency.bind(instance_id), CONNECT_ONE_SHOT)


func _restore_wheel_currency(instance_id: int) -> void:
	_restore_wheel_spin_count(instance_id)
	if not _wheel_currency_snapshots.has(instance_id):
		return
	var snapshot: Dictionary = _wheel_currency_snapshots[instance_id]
	_wheel_currency_snapshots.erase(instance_id)
	var game = snapshot.game.get_ref()
	if game == null or not "character_currency" in game:
		return
	var currencies = game.get("character_currency")
	var character_id: String = snapshot.character_id
	if typeof(currencies) != TYPE_DICTIONARY or not currencies.has(character_id):
		return
	var current := int(currencies[character_id])
	var before: int = snapshot.before
	var restored := before if current == SPECIAL_COST else before - SPECIAL_COST
	_set_currency(game, currencies, character_id, restored)
	_write("currency restored to %d after spin (was %d)" % [restored, before])


func _snapshot_wheel_spin_count(button: Node) -> void:
	var roguelite := get_node_or_null("/root/Roguelite")
	if roguelite == null:
		return
	var instance_id := button.get_instance_id()
	if _wheel_state_snapshots.has(instance_id):
		return
	for property_info in roguelite.get_property_list():
		var property_name := str(property_info.get("name", ""))
		if property_name.to_lower() != "wheel_spins_here":
			continue
		var current = roguelite.get(property_name)
		if typeof(current) not in [TYPE_INT, TYPE_FLOAT]:
			continue
		_wheel_state_snapshots[instance_id] = {
			"node": weakref(roguelite),
			"property": property_name,
			"before": current
		}
		roguelite.set(property_name, 0)
		return


func _restore_wheel_spin_count(instance_id: int) -> void:
	if not _wheel_state_snapshots.has(instance_id):
		return
	var snapshot: Dictionary = _wheel_state_snapshots[instance_id]
	_wheel_state_snapshots.erase(instance_id)
	var roguelite = snapshot.node.get_ref()
	if roguelite == null:
		return
	var property_name: String = snapshot.property
	var current = roguelite.get(property_name)
	if typeof(current) not in [TYPE_INT, TYPE_FLOAT]:
		return
	var before = snapshot.before
	var delta = current
	roguelite.set(property_name, before + delta)


func _set_currency(game: Node, currencies: Dictionary, character_id: String, value: int) -> void:
	currencies[character_id] = value
	game.set("character_currency", currencies)


func _is_special_encounter(node: Node) -> bool:
	if node.name in [&"AltarEncounter", &"WheelEncounter"]:
		return true
	var script = node.get_script()
	if script == null:
		return false
	var path := str(script.resource_path).to_lower()
	return path.ends_with("altar_encounter.gd") or path.ends_with("wheel_encounter.gd")


func _apply_special_node(node: Node) -> void:
	for property_info in node.get_property_list():
		var property_name := str(property_info.get("name", ""))
		if not _is_special_cost_property(property_name, property_info):
			continue
		var current = node.get(property_name)
		if typeof(current) not in [TYPE_INT, TYPE_FLOAT] or current == SPECIAL_COST:
			continue
		node.set(property_name, SPECIAL_COST)
		var key := "%s:%s" % [node.get_path(), property_name]
		if not _changed.has(key):
			_changed[key] = true
			_write("%s = %s" % [key, str(SPECIAL_COST)])


func _apply_wheel_state(node: Node) -> void:
	for property_info in node.get_property_list():
		var property_name := str(property_info.get("name", ""))
		var name := property_name.to_lower()
		if not (name.contains("wheel") or name.contains("spin")):
			continue
		if not _is_special_cost_property(property_name, property_info):
			continue
		var current = node.get(property_name)
		if typeof(current) not in [TYPE_INT, TYPE_FLOAT] or current == SPECIAL_COST:
			continue
		node.set(property_name, SPECIAL_COST)
		var key := "%s:%s" % [node.get_path(), property_name]
		if not _changed.has(key):
			_changed[key] = true
			_write("%s = %s" % [key, str(SPECIAL_COST)])


func _is_special_cost_property(property_name: String, property_info: Dictionary) -> bool:
	var usage := int(property_info.get("usage", 0))
	if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
		return false
	var name := property_name.to_lower()
	if not (name.contains("cost") or name.contains("price")):
		return false
	return not name.contains("paid") and not name.contains("stake")


func _has_item(node: Node) -> bool:
	var property_info := _property_info(node, "item")
	if property_info.is_empty():
		return false
	var item = node.get("item")
	return typeof(item) == TYPE_OBJECT and is_instance_valid(item)


func _property_info(node: Node, property_name: String) -> Dictionary:
	for property_info in node.get_property_list():
		if str(property_info.get("name", "")) == property_name:
			return property_info
	return {}


func _is_cost_property(property_name: String, property_info: Dictionary) -> bool:
	var usage := int(property_info.get("usage", 0))
	if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
		return false
	var name := property_name.to_lower()
	var action := name.contains("reroll") or name.contains("refresh")
	var amount := name.contains("cost") or name.contains("price")
	return action and amount


func _write(message: String) -> void:
	var file := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("%s %s" % [Time.get_datetime_string_from_system(true), message])
	file.close()
