extends Node

const POLL_SECONDS := 0.1
const OVERRIDE_COST := -1
const ITEM_COST := 1
const SPECIAL_COST := 1
const LOG_PATH := "user://shop_cost_override.log"
const WHEEL_COST_SCRIPT := preload("res://battle_recorder/wheel_cost_override.gd")

var _poll_left := 0.0
var _changed := {}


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
		_apply_wheel_script(node)
		_apply_special_node(node)
		for child in node.find_children("*", "", true, false):
			_apply_wheel_script(child)
			_apply_special_node(child)
	var roguelite := get_node_or_null("/root/Roguelite")
	if roguelite != null:
		_apply_wheel_state(roguelite)


func _is_special_encounter(node: Node) -> bool:
	if node.name in [&"AltarEncounter", &"WheelEncounter"]:
		return true
	var script = node.get_script()
	if script == null:
		return false
	var path := str(script.resource_path).to_lower()
	return path.ends_with("altar_encounter.gd") or path.ends_with("wheel_encounter.gd")


func _apply_wheel_script(node: Node) -> void:
	if not _is_wheel_node(node):
		return
	if node.get_script() == WHEEL_COST_SCRIPT:
		return
	node.set_script(WHEEL_COST_SCRIPT)
	var key := "%s:script" % node.get_path()
	if not _changed.has(key):
		_changed[key] = true
		_write("%s = fixed spin_price 1" % node.get_path())


func _is_wheel_node(node: Node) -> bool:
	if node.name == &"WheelEncounter":
		return true
	var script = node.get_script()
	if script == null:
		return false
	return str(script.resource_path).to_lower().ends_with("wheel_encounter.gd")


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
