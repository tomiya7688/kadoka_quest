# {
#   責務: [fixed_mob_controller: Clock/RNG-injected fixed-actor rules. No I/O, UI, scene, battle or acquisition effects.]
#   フィールド: [
#     field: フィールド（RefCounted）
#     rng: 乱数供給元（RefCounted）
#     npcs: npcs（Array）
#     warnings: warnings（Array）
#     movements: movements（Array）
#     dialogue_states: 会話・states（Array）
#     movement_duration_ms: 移動・継続時間・ミリ秒（int）
#     keys: npcs と同じ順番の、消滅を記録するキー（Array）
#   ]
# }
extends RefCounted
## Clock/RNG-injected fixed-actor rules. No I/O, UI, scene, battle or acquisition effects.

const Rules = preload("res://engine/field_engine.gd")
const Dialogue = preload("res://engine/dialogue_deck.gd")
const OPPOSITE = {"left": "right", "right": "left", "back": "front", "front": "back"}
const STEPS = [[-1, 0], [1, 0], [0, -1], [0, 1]]
var field: RefCounted
var rng: RefCounted
var npcs: Array = []
var warnings: Array = []
var movements: Array = []
var dialogue_states: Array = []
var keys: Array = []
var movement_duration_ms: int


# {
#   責務: [_init: fixed・モブ・controllerが利用する初期状態と依存を設定する]
#   処理: [1: fixed・モブ・controllerが利用する初期状態と依存を設定する]
#   引数: [
#     rules: rules（RefCounted）
#     random_source: 乱数・元データ（RefCounted）
#     duration_ms: 継続時間・ミリ秒（int）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(rules: RefCounted, random_source: RefCounted, duration_ms: int = 180) -> void:
	field = rules
	rng = random_source
	movement_duration_ms = maxi(1, duration_ms)


# {
#   責務: [reset: fixed・モブ・controllerの初期状態へ戻す]
#   処理: [1: fixed・モブ・controllerの初期状態へ戻す]
#   引数: [
#     world: マップ状態（Dictionary）
#     blocks: ブロック定義（Dictionary）
#     despawned: despawned（Array）
#     player: 主人公（Array）
#     now: 現在時刻（int）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func reset(world: Dictionary, blocks: Dictionary, despawned: Array, player: Array, now: int) -> void:
	field.set_world(world, blocks)
	npcs.clear()
	movements.clear()
	dialogue_states.clear()
	keys.clear()
	warnings.clear()
	for source: Dictionary in world.get("fixed_mobs", []):
		var key := "%s:%s" % [world.get("id", ""), source.get("id", "")]
		if not bool(source.get("enabled", true)) or (
			not bool(source.get("respawn_on_map_enter", true)) and key in despawned
		):
			continue
		var npc := source.duplicate(true)
		npc.merge({
			"id": "fixed_mob_%d" % (npcs.size() + 1), "name": str(source.get("species_id", "")),
			"direction": "front", "ai": "idle", "move_interval_ms": 900, "move_chance": 100,
		}, false)
		# Never place on an occupied, blocked or out-of-bounds cell, even in edited maps.
		if not _free(int(npc["x"]), int(npc["y"]), player, npcs):
			var position := _first_free(world, player)
			if position.is_empty():
				warnings.append("固定モブ %s: 空きマスがないため配置できません。" % npc["id"])
				continue
			npc["x"] = position[0]
			npc["y"] = position[1]
		npc["move_count"] = 0
		npc["next_move_tick"] = now + maxi(100, int(npc["move_interval_ms"]))
		npcs.append(npc)
		keys.append(key)
		dialogue_states.append(Dialogue.create(source))
		movements.append({"start": Vector2(npc["x"], npc["y"]),
			"target": Vector2(npc["x"], npc["y"]), "time": now})


# {
#   責務: [find_at: atを探す]
#   処理: [1: atを探す]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#   ]
#   戻り値: [result: atを探すための結果（Dictionary）]
# }
func find_at(x: int, y: int) -> Dictionary:
	for npc: Dictionary in npcs:
		if int(npc["x"]) == x and int(npc["y"]) == y:
			return npc
	return {}


# {
#   責務: [talk: 正面の固定モブに話しかけた結果を、会話または戦闘の要求として返します]
#   処理: [
#     1: 対象が一覧にいなければ会話の失敗を返します
#     2: 向きを反転し、interactionがbattleなら会話も乱数も消費せず、種族とレベルを持つ戦闘の要求を返します
#     3: talk以外の未対応の操作は、これまでどおり未移植の理由を返します
#     4: talkなら会話のカードを1枚引き、消滅の設定があるかを添えます
#   ]
#   引数: [
#     npc: npc（Dictionary）
#     player_direction: 主人公・direction（String）
#   ]
#   戻り値: [result: dialogue・npc_battle・dialogue_errorのいずれか（Dictionary）]
# }
func talk(npc: Dictionary, player_direction: String) -> Dictionary:
	var index := npcs.find(npc)
	if index < 0:
		return {"kind": "dialogue_error", "name": "固定モブ", "error": "not_present",
			"message": "対象の固定モブがいません。"}
	npc["direction"] = OPPOSITE.get(player_direction, "front")
	var result := {"kind": "dialogue", "npc_id": npc["id"], "name": npc["name"]}
	var interaction := str(npc.get("interaction", "talk"))
	if interaction == "battle":
		# Python版のnpc_battleと同じく、名前は「名前『……』」で表示し、レベルは1〜100に収めます。
		var level := clampi(int(npc.get("level", 1)), 1, 100)
		return {
			"kind": "npc_battle",
			"npc_id": npc["id"],
			"name": npc["name"],
			"species_id": str(npc.get("species_id", "")),
			"level": level,
		}
	if interaction != "talk":
		result.merge({"kind": "dialogue_error", "error": "unported_interaction",
			"message": "[未移植: %s] この固定モブの操作はまだ接続されていません。" % interaction}, true)
		return result  # Do not consume dialogue/RNG or pretend to start a battle.
	var line: Dictionary = Dialogue.next_line(dialogue_states[index], rng)
	result.merge(line, true)
	if not line["ok"]:
		result["kind"] = "dialogue_error"
	else:
		result["unported_despawn"] = bool(npc.get("despawn_after_interaction", npc.get("despawn_after_talk", false)))
	return result


# {
#   責務: [despawn: 指定した固定モブをマップから取り除き、消滅を記録するキーを返します]
#   処理: [
#     1: 同じ辞書の個体を一覧から探し、見つからなければ何も変えずに失敗を返します
#     2: 個体・会話の状態・移動の記録から同じ位置の項目を除きます
#     3: 消滅を記録するキーと、入り直しても消えたままかを返します。元のidが無い個体は、キーが「地図ID:」で終わり同じキーの他の個体まで巻き込むため、入り直しても消えたままにはせず記録しません（persistentは偽）
#   ]
#   引数: [npc: 取り除く固定モブの辞書。find_at や npcs の要素を渡します（Dictionary）]
#   戻り値: [result: 成功時はok・id・key・persistent、見つからない時はok・error・message（Dictionary）]
# }
func despawn(npc: Dictionary) -> Dictionary:
	# 同じ内容の別個体と取り違えないよう、参照が同じ要素を探します。
	var index := -1
	for candidate in npcs.size():
		if is_same(npcs[candidate], npc):
			index = candidate
			break
	if index < 0:
		return {"ok": false, "error": "not_present", "message": "対象の固定モブがいません。"}
	var key := str(keys[index])
	# 元のidが無い固定モブのキーは「地図ID:」で終わります。これを記録すると同じ地図のid無しの個体が全部消えるため、記録しません。
	# その場では消えますが、入り直すと戻ります（設計の「idの無い固定モブは記録せず、入り直すと戻ります」）。
	var persistent := not bool(npc.get("respawn_on_map_enter", true)) and not key.ends_with(":")
	npcs.remove_at(index)
	dialogue_states.remove_at(index)
	movements.remove_at(index)
	keys.remove_at(index)
	return {"ok": true, "id": str(npc["id"]), "key": key, "persistent": persistent}


# {
#   責務: [_free: fixed・モブ・controllerのfreeを求める]
#   処理: [1: fixed・モブ・controllerのfreeを求める]
#   引数: [
#     x: X座標（int）
#     y: Y座標（int）
#     player: 主人公（Array）
#     others: others（Array）
#   ]
#   戻り値: [result: fixed・モブ・controllerのfreeを求めるための結果（bool）]
# }
func _free(x: int, y: int, player: Array, others: Array) -> bool:
	if x == int(player[0]) and y == int(player[1]):
		return false
	return field.resolve_player_move(x, y, 0, 0, "front", others, [])["kind"] == "moved"


# {
#   責務: [_first_free: fixed・モブ・controllerのfirst・freeを求める]
#   処理: [1: fixed・モブ・controllerのfirst・freeを求める]
#   引数: [
#     world: マップ状態（Dictionary）
#     player: 主人公（Array）
#   ]
#   戻り値: [result: fixed・モブ・controllerのfirst・freeを求めるための結果（Array）]
# }
func _first_free(world: Dictionary, player: Array) -> Array:
	for y in int(world["height"]):
		for x in int(world["width"]):
			if _free(x, y, player, npcs):
				return [x, y]
	return []


# {
#   責務: [faces_player: fixed・モブ・controllerのfaces・主人公を求める]
#   処理: [1: fixed・モブ・controllerのfaces・主人公を求める]
#   引数: [
#     npc: npc（Dictionary）
#     player: 主人公（Array）
#   ]
#   戻り値: [result: fixed・モブ・controllerのfaces・主人公を求めるための結果（bool）]
# }
func faces_player(npc: Dictionary, player: Array) -> bool:
	var front: Array = field.front_position(int(npc["x"]), int(npc["y"]), str(npc["direction"]))
	return int(front[0]) == int(player[0]) and int(front[1]) == int(player[1])


# {
#   責務: [move: fixed・モブ・controllerを移動する]
#   処理: [1: fixed・モブ・controllerを移動する]
#   引数: [
#     index: 位置番号（int）
#     player: 主人公（Array）
#     now: 現在時刻（int）
#   ]
#   戻り値: [result: fixed・モブ・controllerを移動するための結果（bool）]
# }
func move(index: int, player: Array, now: int) -> bool:
	var npc: Dictionary = npcs[index]
	if npc["ai"] == "idle" or faces_player(npc, player):
		return false
	if rng.randrange(100) >= clampi(int(npc["move_chance"]), 0, 100):
		return false
	var steps: Array = []
	if npc["ai"] == "chase":
		if int(player[0]) != int(npc["x"]):
			steps.append([1 if int(player[0]) > int(npc["x"]) else -1, 0])
		if int(player[1]) != int(npc["y"]):
			steps.append([0, 1 if int(player[1]) > int(npc["y"]) else -1])
	var fallback := STEPS.duplicate(true)
	rng.shuffle(fallback)
	for step: Array in fallback:
		if step not in steps:
			steps.append(step)
	var others: Array = []
	for other: Dictionary in npcs:
		if not is_same(other, npc):
			others.append(other)
	for step: Array in steps:
		var x := int(npc["x"]) + int(step[0])
		var y := int(npc["y"]) + int(step[1])
		if not _free(x, y, player, others):
			continue
		var start := _position(index, now)
		# Logical destination is reserved immediately; interpolation is visual only.
		npc["x"] = x
		npc["y"] = y
		npc["direction"] = Rules.direction_for_step(int(step[0]), int(step[1]))
		npc["move_count"] += 1
		movements[index] = {"start": start, "target": Vector2(x, y), "time": now}
		return true
	return false


# {
#   責務: [update: fixed・モブ・controllerを更新する]
#   処理: [1: fixed・モブ・controllerを更新する]
#   引数: [
#     player: 主人公（Array）
#     now: 現在時刻（int）
#   ]
#   戻り値: [result: fixed・モブ・controllerを更新するための結果（bool）]
# }
func update(player: Array, now: int) -> bool:
	var moved := false
	for index in npcs.size():
		var npc: Dictionary = npcs[index]
		if now < int(npc["next_move_tick"]):
			continue
		var actor_moved := move(index, player, now)
		moved = actor_moved or moved
		# One attempt per deadline, even idle/blocked/failed-roll; no catch-up burst.
		npc["next_move_tick"] = now + maxi(100, int(npc["move_interval_ms"]))
	return moved


# {
#   責務: [_position: fixed・モブ・controllerの座標を求める]
#   処理: [1: fixed・モブ・controllerの座標を求める]
#   引数: [
#     index: 位置番号（int）
#     now: 現在時刻（int）
#   ]
#   戻り値: [result: fixed・モブ・controllerの座標を求めるための結果（Vector2）]
# }
func _position(index: int, now: int) -> Vector2:
	var movement: Dictionary = movements[index]
	var progress := clampf(float(now - int(movement["time"])) / movement_duration_ms, 0.0, 1.0)
	var eased := progress * progress * (3.0 - 2.0 * progress)
	return Vector2(movement["start"]).lerp(Vector2(movement["target"]), eased)


# {
#   責務: [snapshot: fixed・モブ・controllerを状態を複製する]
#   処理: [1: fixed・モブ・controllerを状態を複製する]
#   引数: [now: 現在時刻（int）]
#   戻り値: [result: fixed・モブ・controllerを状態を複製するための結果（Array）]
# }
func snapshot(now: int) -> Array:
	var result: Array = []
	for index in npcs.size():
		var npc: Dictionary = npcs[index].duplicate(true)
		var position := _position(index, now)
		npc["display_x"] = position.x
		npc["display_y"] = position.y
		result.append(npc)
	return result
