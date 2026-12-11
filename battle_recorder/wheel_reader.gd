extends Node

const SNAPSHOT := "user://wheel_prediction.json"
const WHEEL_SCRIPT := preload("res://game/scripts/ui/wheel_encounter.gd")

var rooms: Array[WeakRef] = []
var last_poll := -1000
var last_write := -10000
var previous := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(track_room)
	for node in get_tree().root.find_children("*", "Control", true, false):
		track_room(node)

func track_room(node: Node) -> void:
	if node.get_script() == WHEEL_SCRIPT:
		rooms.append(weakref(node))

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - last_poll < 500:
		return
	last_poll = now
	var state := {"status": "outside"}
	for index in range(rooms.size() - 1, -1, -1):
		var room = rooms[index].get_ref()
		if room == null:
			rooms.remove_at(index)
		elif room.is_visible_in_tree() and not room.is_queued_for_deletion():
			state = predict(room)
			break
	if state == previous and now - last_write < 3000:
		return
	var temp := SNAPSHOT + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(state))
	file.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(SNAPSHOT)) == OK:
		previous = state
		last_write = now

func predict(room) -> Dictionary:
	if room.get("_spinning"):
		return {"status": "spinning"}
	if room.get("_used"):
		return {"status": "used"}
	var game = get_node_or_null("/root/Global")
	var run = game.current_run if game != null else null
	if game == null or run == null or game._stream_depth != 0:
		return {"status": "unavailable"}
	var roguelite = get_node_or_null("/root/Roguelite")
	var previous_spins := 0
	if roguelite != null:
		if roguelite.get("wheel_spins") != null:
			previous_spins = int(roguelite.get("wheel_spins"))
		elif roguelite.get("wheel_spins_here") != null:
			previous_spins = int(roguelite.get("wheel_spins_here"))
	var floor := int(run.get("floor_number"))
	var wave := int(run.get("wave_number"))
	if run.get("wave") != null:
		wave = int(run.get("wave"))
	var round_data = run.get("round")
	if typeof(round_data) == TYPE_DICTIONARY:
		if round_data.get("floor") != null:
			floor = int(round_data.get("floor"))
		if round_data.get("wave") != null:
			wave = int(round_data.get("wave"))
	if floor <= 0 or wave < 0:
		return {"status": "unavailable"}
	# This is the same checkpoint stream used by wheel_history.py. Calling the
	# room's own _pick keeps the game's live reward weights and exclusions.
	var sequence: Array = []
	for offset in range(10):
		var next_key: int = floor * 1000000 + wave * 1000 + previous_spins + offset
		var dice := RandomNumberGenerator.new()
		dice.seed = game._derive_seed("wheel", next_key)
		var picked = room.call("_pick", dice)
		sequence.append({"spin": previous_spins + offset + 1,
			"segment": describe_pick(room, picked)})
	var result := {"status": "ready", "floor": floor, "wave": wave,
		"spin": previous_spins + 1, "segment": sequence[0]["segment"],
		"sequence": sequence}
	if room.get("_paid") != null:
		result["reward_stake"] = int(room.get("_paid"))
	return result

func describe_pick(room, picked) -> String:
	if typeof(picked) == TYPE_STRING:
		return str(picked)
	if typeof(picked) == TYPE_DICTIONARY:
		return str(picked.get("id", picked.get("name", picked)))
	if typeof(picked) == TYPE_INT:
		var icons = room.get("_icons")
		var index := int(picked)
		if typeof(icons) == TYPE_ARRAY and index >= 0 and index < icons.size() and icons[index] is Resource:
			var path: String = icons[index].resource_path.get_file().get_basename()
			if not path.is_empty():
				return path.trim_prefix("wheel_")
		return "slot_%d" % index
	return str(picked)
