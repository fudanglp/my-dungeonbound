extends Node

const OUTPUT := "user://battle_records"
const EVENTS := [
	"battle_started", "battle_drawn", "player_died", "squad_cleared", "turn_resolved",
	"damage_dealt", "hit_crit", "attack_dodged", "status_applied", "status_ticked",
	"status_expired", "hero_fell", "enemy_engaged", "enemy_defeated", "enemy_fled",
	"equip_piece_triggered", "equip_piece_timer_fired", "equip_piece_shattered",
	"equip_piece_stun_skipped", "equip_chain_lightning", "mana_changed", "rival_mana_changed",
	"player_attack_played", "enemy_attack_played", "mate_attack_played", "hero_attack_windup"
]
const END_EVENTS := ["battle_drawn", "player_died", "squad_cleared"]
var stream: FileAccess
var battle_number := 0
var sequence := 0
var start_us := 0
var pending_end := false
var engaged_enemies := {}

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	var log_node := get_node_or_null("/root/CombatLog")
	if bus == null or log_node == null:
		push_error("Battle recorder: missing EventBus or CombatLog")
		return
	for sig in bus.get_signal_list():
		if sig.name in EVENTS:
			subscribe(bus, sig)
	for sig in log_node.get_signal_list():
		if sig.name == &"line_added":
			subscribe(log_node, sig)

func subscribe(node: Node, sig: Dictionary) -> void:
	var name_key := String(sig.name)
	var keys: Array = sig.args.map(func(arg): return String(arg.name))
	var callback: Callable
	match keys.size():
		0: callback = func(): record(name_key, keys, [])
		1: callback = func(a): record(name_key, keys, [a])
		2: callback = func(a, b): record(name_key, keys, [a, b])
		3: callback = func(a, b, c): record(name_key, keys, [a, b, c])
		_: return
	node.connect(sig.name, callback)

# Snapshot objects at signal delivery; HP and stack values may change again in the same frame.
func snapshot(value: Variant) -> Variant:
	if value is Dictionary:
		var placement := {}
		for key in ["item", "x", "y", "rot", "grid"]:
			if value.has(key):
				placement[key] = snapshot(value[key])
		return placement
	if value is Object and is_instance_valid(value):
		var obj := {"instance_id": str(value.get_instance_id())}
		for key in ["id", "display_name", "level", "current_hp", "max_hp", "block_pool", "stacks"]:
			if key in value:
				obj[key] = value.get(key)
		if value.has_method("get_base_id"):
			obj["base_id"] = value.get_base_id()
		for key in ["rarity", "slot", "trigger_type", "trigger_effect", "trigger_amount"]:
			if key in value:
				obj[key] = value.get(key)
		if value.has_method("get_status_stacks"):
			obj["regen_stacks"] = regen_stacks(value)
		if value.has_method("get_base_id") and value.get_base_id() == "divine_spark":
			for field in ["trigger_amount", "trigger_per_rule", "trigger_per_cap", "item_crit_chance"]:
				obj[field] = value.get(field)
		return obj
	return value

func regen_stacks(fighter: Object) -> int:
	for active in fighter.get("active_statuses"):
		if active.data != null and active.data.id == "regen":
			return fighter.call("get_status_stacks", active.data.type)
	return 0

func opponent(fighter: Object) -> Dictionary:
	var info := {"kind": "unknown"}
	var source = fighter.get("source_data")
	if source != null and "id" in source:
		info["enemy_id"] = source.id
	if fighter.has_meta("rival_build"):
		var build: Dictionary = fighter.get_meta("rival_build")
		info["kind"] = "bot_build" if fighter.get_meta("rival_bot", false) else ("own_build" if build.get("own_build", false) else "rival_build")
		for field in ["character", "floor", "bid", "player_name", "relics"]:
			if build.has(field):
				info[field] = build[field]
		var board = fighter.get("rival_loadout")
		info["items"] = item_snapshots(board.get_equipped_list() if board != null else fighter.get("rival_items"))
	elif info.has("enemy_id") and info.enemy_id != "pvp_challenger":
		info["kind"] = "monster"
		var board = fighter.get("monster_loadout")
		info["items"] = item_snapshots(board.get_equipped_list()) if board != null else []
	return info

func item_snapshots(items: Variant) -> Array:
	var result: Array = []
	if items is Array:
		for item in items:
			if item is Object and is_instance_valid(item):
				var entry: Dictionary = snapshot(item)
				if item.has_method("to_spec"):
					entry["spec"] = item.to_spec()
				if item.has_method("english_description"):
					entry["description_en"] = item.english_description()
				result.append(entry)
	return result

func player_snapshot() -> Dictionary:
	var info := {}
	var game := get_node_or_null("/root/Global")
	if game == null:
		return info
	var board = game.get("inventory")
	if board != null:
		info["items"] = item_snapshots(board.get_equipped_list())
	var run = game.get("current_run")
	if run != null and run.player != null:
		info["character"] = run.character_id
		info["runtime"] = snapshot(run.player)
		for key in ["atk", "armor", "speed", "crit_chance", "dodge_chance", "magic_resist"]:
			if key in run.player:
				info[key] = run.player.get(key)
	return info

func begin() -> void:
	finish(battle_number)
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if err != OK:
		push_error("Battle recorder: " + error_string(err))
		return
	battle_number += 1
	start_us = Time.get_ticks_usec()
	sequence = 0
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var file := "%s_%d_%d_%d.jsonl" % [stamp, OS.get_process_id(), start_us, battle_number]
	stream = FileAccess.open(OUTPUT.path_join(file), FileAccess.WRITE)
	if stream == null:
		push_error("Battle recorder: " + error_string(FileAccess.get_open_error()))

func record(event: String, keys: Array, values: Array) -> void:
	if event == "battle_started":
		begin()
	if stream == null:
		return
	var row := {"seq": sequence, "elapsed_us": Time.get_ticks_usec() - start_us, "event": event}
	for i in keys.size():
		row[keys[i]] = snapshot(values[i])
	if event == "battle_started":
		row["player"] = player_snapshot()
	if event == "enemy_engaged" and is_instance_valid(values[0]):
		row["opponent"] = opponent(values[0])
		engaged_enemies[values[0].get_instance_id()] = weakref(values[0])
	if event == "damage_dealt" and not engaged_enemies.is_empty():
		var layers := {}
		for id in engaged_enemies:
			var enemy = engaged_enemies[id].get_ref()
			if enemy != null:
				layers[str(id)] = regen_stacks(enemy)
		row["enemy_regen_stacks"] = layers
	stream.store_line(JSON.stringify(row))
	sequence += 1
	if sequence == 1 or sequence % 32 == 0:
		stream.flush()
	if event in END_EVENTS and not pending_end:
		pending_end = true
		# Include synchronous follow-up signals from the resolver's final hit.
		finish.call_deferred(battle_number)

func finish(number: int) -> void:
	if number == battle_number:
		engaged_enemies.clear()
		if stream != null:
			stream.close()
			stream = null
		pending_end = false

func _exit_tree() -> void:
	finish(battle_number)
