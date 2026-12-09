extends Node

const SNAPSHOT := "user://forge_prediction.json"
const FORGE_SCRIPT := preload("res://game/scripts/ui/gamble_encounter.gd")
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
	if node.get_script() == FORGE_SCRIPT:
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
		elif room.is_visible_in_tree() and not room._closed and not room.is_queued_for_deletion():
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
	if room._spinning:
		return {"status": "spinning"}
	if room._used:
		return {"status": "used"}
	var game = get_node("/root/Global")
	var run = game.current_run
	if run == null or game._stream_depth != 0:
		return {"status": "unavailable"}
	var roguelite = get_node("/root/Roguelite")
	var uses: int = roguelite.room_uses() if room.paid_reuse else 0
	var item = room._staged.get("item")
	if room.at_peak(item):
		return {"status": "at_peak"}
	# GambleEncounter._act consumes four draws in this order (Steam build 27260465).
	var key: int = game.stream_key(run.found_count()) + uses * FORGE_SCRIPT.REUSE_KEY
	var dice := RandomNumberGenerator.new()
	dice.seed = game._derive_seed("gamble", key)
	var stop := dice.randf()
	var type_roll := dice.randf()
	var respin := dice.randf()
	var again := dice.randf()
	stop = room.lucky_stop(stop, respin, again, room._luck())
	var forced: String = get_node("/root/QADriver").forced_gamble
	if not forced.is_empty():
		stop = room.section_middle(forced)
	var section: String = room.outcome_at(stop)
	var result := {"status": "ready", "attempt": uses + 1, "floor": run.floor_number,
		"stop": stop, "section": section, "outcome": section, "item": ""}
	if item != null:
		result.item = item.display_title()
		if section in ["curse", "affinity"] and item.item_type == EquipmentItem.ItemType.CONSUMABLE:
			result.outcome = "upgrade"
		elif section == "affinity":
			var swap: Array = room.affinity_swap(item, roguelite.attune_types(), type_roll)
			if swap.is_empty():
				result.outcome = "upgrade"
			else:
				result["tags"] = swap
	return result
