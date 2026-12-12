extends Node

## Restores combat equipment scheduling after an in-battle revive.
##
## The game rebuilds the fighter after a revive, but some versions leave the
## resolver's growth/timer lists in the post-death state. This watcher only
## acts after observing a fighter transition from dead to alive during an
## active battle. It calls zero-argument resolver methods discovered at
## runtime, so a renamed or incompatible private method is skipped safely.

const LOG_PATH := "user://growth_recovery.log"
const POLL_SECONDS := 0.05

var _poll_left := 0.0
var _last_player_id := 0
var _last_hp := -1.0
var _death_seen := false
var _repair_count := 0
var _bus_connected := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_connect_bus()


func _connect_bus() -> void:
	if _bus_connected:
		return
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		return
	for signal_info in bus.get_signal_list():
		if signal_info.name not in [&"player_died", &"hero_fell"]:
			continue
		var args: Array = signal_info.args
		match args.size():
			0:
				bus.connect(signal_info.name, _mark_death)
			1:
				bus.connect(signal_info.name, func(_a): _mark_death())
			2:
				bus.connect(signal_info.name, func(_a, _b): _mark_death())
			3:
				bus.connect(signal_info.name, func(_a, _b, _c): _mark_death())
	_bus_connected = true


func _mark_death() -> void:
	_death_seen = true


func _process(delta: float) -> void:
	_connect_bus()
	_poll_left -= delta if delta > 0.0 else POLL_SECONDS
	if _poll_left > 0.0:
		return
	_poll_left = POLL_SECONDS
	_check_player()


func _check_player() -> void:
	var global := get_node_or_null("/root/Global")
	var run = global.get("current_run") if global != null else null
	var player = run.get("player") if run != null else null
	if player == null or not is_instance_valid(player):
		return

	var player_id := player.get_instance_id()
	var hp_value = player.get("current_hp") if "current_hp" in player else null
	if typeof(hp_value) not in [TYPE_INT, TYPE_FLOAT]:
		return
	var hp := float(hp_value)

	if _last_player_id != 0 and player_id != _last_player_id:
		_death_seen = true
		_write("player runtime replaced id=%s -> %s hp=%s" % [_last_player_id, player_id, hp])
	if hp <= 0.0:
		_death_seen = true
	if _death_seen and hp > 0.0 and _battle_active():
		_repair(player)
		_death_seen = false

	_last_player_id = player_id
	_last_hp = hp


func _battle_active() -> bool:
	var root := get_tree().root
	var resolver := _find_resolver(root)
	if resolver == null:
		return false
	var state = resolver.get("state") if "state" in resolver else null
	if typeof(state) == TYPE_INT and state in [1, 2]:
		return false
	return true


func _find_resolver(node: Node, depth := 0):
	if node == null or depth > 8:
		return null
	var script := node.get_script()
	if script != null and str(script.resource_path).ends_with("combat_resolver.gd"):
		return node
	for child in node.get_children():
		var found = _find_resolver(child, depth + 1)
		if found != null:
			return found
	return null


func _repair(_player: Object) -> void:
	var resolver := _find_resolver(get_tree().root)
	if resolver == null:
		_write("revive detected but combat resolver was not found")
		return

	var called: Array[String] = []
	# Rebuild placement order before restarting clocks. Both methods are private
	# game APIs and are invoked only when the current build exposes zero-arg forms.
	for method_name in ["rebuild_sweep", "_wind_clocks"]:
		if _zero_arg_method(resolver, method_name):
			resolver.call(method_name)
			called.append(method_name)

	_repair_count += 1
	_write("revive repair #%d methods=%s" % [_repair_count, called])


func _zero_arg_method(object: Object, method_name: String) -> bool:
	if not object.has_method(method_name):
		return false
	for method in object.get_method_list():
		if method.get("name") == method_name:
			var args = method.get("args", [])
			return args is Array and args.is_empty()
	return false


func _write(message: String) -> void:
	var file := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("%s %s" % [Time.get_datetime_string_from_system(true), message])
	file.close()
