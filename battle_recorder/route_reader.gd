extends Node

const SNAPSHOT := "user://route_preview.json"
const ShrineRoll = preload("res://game/scripts/data/shrine_roll.gd")
var panel: Control
var last_write := -10000
var last_state := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	var existing := get_tree().root.find_child("ForkPanel", true, false) as Control
	if existing != null:
		_on_node_added(existing)

func _on_node_added(node: Node) -> void:
	if node.name == &"ForkPanel" and node is Control:
		panel = node

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - last_write < 1000:
		return
	last_write = now
	var state := {"waiting": false}
	if is_instance_valid(panel) and panel.is_visible_in_tree() and not panel.is_queued_for_deletion():
		var crawl := panel.get_parent()
		while crawl != null and not crawl.has_method("qa_paths"):
			crawl = crawl.get_parent()
		if crawl != null:
			var offered: Dictionary = crawl.get("_ahead")
			if not offered.is_empty():
				state = describe(offered, crawl)
	if not state.waiting and last_state == "idle":
		return
	var temp := SNAPSHOT + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(state))
	file.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(SNAPSHOT)) == OK:
		last_state = "waiting" if state.waiting else "idle"

func describe(ahead: Dictionary, crawl: Node = null) -> Dictionary:
	var layout = ahead.layout
	var result := {"waiting": true, "floor": ahead.floor, "source": "live", "paths": []}
	var types: Dictionary = layout.get_script().get_script_constant_map()["Content"]
	var context := {}
	var game := get_node_or_null("/root/Global")
	var coop := get_node_or_null("/root/Coop")
	if crawl != null and crawl.has_method("_shrine_roll_context") and game != null and coop != null:
		var run = game.get("current_run")
		if run != null and run.is_roguelite and not run.is_draft and not coop.in_run:
			context = crawl.call("_shrine_roll_context", false)
			context.floor = ahead.floor
	for lane in ahead.plan.all_routes().size():
		var slot := 0
		var lane_context := context.duplicate()
		var cells: Array = layout.route_cells([lane])
		var planned: Array = ahead.plan.path_stops(lane)
		var path := {"number": lane + 1, "gold": null, "stops": []}
		if not cells.is_empty():
			path.gold = ahead.gold.get(cells.back())
		for cell in cells:
			var kind: int = layout.content_at(cell)
			if cell == cells[0] or kind == types.NONE:
				continue
			var index: int = path.stops.size()
			var hidden: bool = index < planned.size() and planned[index].kind == kind and planned[index].unknown
			var stop := {"kind": types.find_key(kind), "label": ahead.labels.get(cell, ""),
				"unknown": hidden, "x": cell.x, "y": cell.y}
			if kind == types.SHRINE:
				var named: Array = ahead.get("shrines", {}).get(lane, [])
				var id := -2
				if slot < named.size():
					id = int(named[slot])
					stop["shrine_source"] = "named"
				elif not lane_context.is_empty():
					# Match the next floor's encounter stream using an independent RNG.
					var floor_key: int = game.floor_key(slot) + (int(ahead.floor) - game.current_run.floor_number) * 1000000
					var key: int = crawl.shrine_stream_key(floor_key, lane, ahead.plan.plain)
					var dice := RandomNumberGenerator.new()
					dice.seed = game._derive_seed("encounter", key)
					id = ShrineRoll.roll(lane_context, dice)
					stop["shrine_source"] = "prediction"
				if id >= -1:
					stop["shrine_id"] = id
					stop["shrine_kind"] = "EMPTY" if id == -1 else ShrineRoll.Kind.find_key(id)
					if id >= 0 and not lane_context.is_empty():
						lane_context.last = id
				slot += 1
			path.stops.append(stop)
		result.paths.append(path)
	return result
