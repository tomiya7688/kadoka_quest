# {
#   責務: [hidden_enemy_contract: 隠れ敵の出現候補・出現抽選・フィールドAI抽選を、事前に引いた乱数値だけで決める純粋契約です]
#   フィールド: []
# }
# 設計書: docs/GDScript隠れ敵出現契約.md
extends RefCounted

const WildEncounter = preload("res://engine/wild_encounter.gd")
# Python版のFIELD_AI_TYPESと同じ順序です。抽選はこの順の累積重みで行います。
const FIELD_AI_TYPES := ["random", "chase", "idle"]
# 重みの表がどれも使えない時の既定の重みです（Python版のDEFAULT_FIELD_AI_WEIGHTSと同じ）。
const DEFAULT_FIELD_AI_WEIGHTS := [70.0, 25.0, 5.0]


# {
#   責務: [spawn_options: 隠れ敵として出現させてよい種族の項目を、地図の出現表から選びます]
#   処理: [
#     1: species_idがball_slimeの項目は除きます
#     2: requires_flagがある項目は、そのフラグが真の時だけ残します
#   ]
#   引数: [
#     world: 地図の定義（Dictionary）
#     flags: 進行フラグ（Dictionary）
#   ]
#   戻り値: [result: 出現させてよい項目の並び（Array）]
# }
static func spawn_options(world: Dictionary, flags: Dictionary) -> Array:
	var options: Array = []
	for entry: Variant in world.get("spawns", []):
		if not entry is Dictionary:
			continue
		if str(entry.get("species_id", "")) == "ball_slime":
			continue
		var required: Variant = entry.get("requires_flag")
		if required != null and str(required) != "" and not bool(flags.get(str(required), false)):
			continue
		options.append(entry)
	return options


# {
#   責務: [spawn_tiles: 隠れ敵を置けるマスの一覧を、地図の左上から順に作ります]
#   処理: [
#     1: 行の順に左から右へ、ブロックが出現可能かつ移動可能なマスを選びます
#     2: 主人公がいるマスは除きます
#   ]
#   引数: [
#     world: 地図の定義（Dictionary）
#     blocks: ブロックの定義（Dictionary）
#     player: 主人公の座標 [x, y]（Array）
#   ]
#   戻り値: [result: 置けるマスの [x, y] の並び（Array）]
# }
static func spawn_tiles(world: Dictionary, blocks: Dictionary, player: Array) -> Array:
	var tiles: Array = []
	var rows: Variant = world.get("tiles", [])
	if not rows is Array:
		return tiles
	for y in rows.size():
		var row: Variant = rows[y]
		if not row is Array:
			continue
		for x in row.size():
			var block: Dictionary = blocks.get(str(row[x]), {})
			if (
				bool(block.get("enemy_spawnable", false))
				and bool(block.get("enemy_walkable", false))
				and not (x == int(player[0]) and y == int(player[1]))
			):
				tiles.append([x, y])
	return tiles


# {
#   責務: [population_limit: 隠れ敵の数から求める上限を、Python版と同じ式で返します]
#   処理: [1: 幅×高さ÷60を12以上24以下に収めます（置けるマスが少ない時は呼び出し側で切り詰めます）]
#   引数: [world: 地図の定義（Dictionary）]
#   戻り値: [result: 上限の数（int）]
# }
static func population_limit(world: Dictionary) -> int:
	var width := int(world.get("width", 0))
	var height := int(world.get("height", 0))
	return maxi(12, mini(24, int(width * height / 60)))


# {
#   責務: [draw_spawn: 1枠分の出現抽選を、出現率・種族・レベルを表す乱数値から決めます]
#   処理: [
#     1: 重みが使えない時は出現させずに返します
#     2: 出現率が100なら乱数を使わず、それ以外はpopの乱数がrate/100未満なら出現させます。不正な率は出現させません
#     3: 種族は重み付きで選び、範囲が不正なら出現させません
#     4: レベルは下限以上上限以下の整数へlevelの乱数を写し、rolled_levelとして足します
#   ]
#   引数: [
#     options: 出現させてよい項目の並び（Array）
#     rate: 出現率0より大きく100以下。100でない時だけpopの乱数を使います（Variant）
#     rolls: pop・pick・levelの0以上1未満の乱数値（Dictionary）
#   ]
#   戻り値: [result: 成功時はokとspawn（出現なしはnull）（Dictionary）]
# }
static func draw_spawn(options: Array, rate: Variant, rolls: Dictionary) -> Dictionary:
	var weights: Variant = WildEncounter.relative_weights(options)
	if weights == null:
		return {"ok": true, "spawn": null}
	if not _pop_allowed(rate, float(rolls.get("pop", 0.0))):
		return {"ok": true, "spawn": null}
	var picked: Dictionary = WildEncounter.pick(options, _unit(rolls.get("pick", 0.0)))
	if not picked["ok"]:
		return {"ok": true, "spawn": null}
	var entry: Dictionary = picked["spawn"]
	var low := int(entry.get("min_level", 1))
	var high := int(entry.get("max_level", 1))
	var span := high - low + 1
	var level := low + mini(int(floor(_unit(rolls.get("level", 0.0)) * float(span))), span - 1)
	var spawn: Dictionary = entry.duplicate(true)
	spawn["rolled_level"] = level
	return {"ok": true, "spawn": spawn}


# {
#   責務: [field_ai_weights: フィールドAIの重み表を検査し、最大値で割った相対重みにします]
#   処理: [
#     1: 辞書でない・空・未知のキーがある表は使えないものとします
#     2: random・chase・idleの値が真偽値でない数値で、有限で負でないことを確かめます
#     3: 全部0なら使えないものとし、そうでなければ最大値で割ります
#   ]
#   引数: [source: 重み表（Variant）]
#   戻り値: [result: random・chase・idleの順の相対重み。使えない時はnull（Variant）]
# }
static func field_ai_weights(source: Variant) -> Variant:
	if not source is Dictionary or source.is_empty():
		return null
	for key: Variant in source:
		if not str(key) in FIELD_AI_TYPES:
			return null
	var values: Array = []
	for name: String in FIELD_AI_TYPES:
		var value: Variant = source.get(name, 0)
		if value is bool or not (value is int or value is float):
			return null
		var number := float(value)
		if is_nan(number) or is_inf(number) or number < 0.0:
			return null
		values.append(number)
	var largest := float(values.max())
	if largest <= 0.0:
		return null
	return values.map(func(value: float) -> float: return value / largest)


# {
#   責務: [choose_field_ai: 使える最初の重み表で、隠れ敵のフィールドAIを1つ選びます]
#   処理: [
#     1: 渡された順に重み表を検査し、最初に使える表で抽選します
#     2: どの表も使えない時は、既定の重みで抽選します
#   ]
#   引数: [
#     sources: 出現項目・地図・種族の順に並べた重み表の候補（Array）
#     roll: 0以上1未満の乱数値（float）
#   ]
#   戻り値: [result: random・chase・idleのいずれか（String）]
# }
static func choose_field_ai(sources: Array, roll: float) -> String:
	for source: Variant in sources:
		var weights: Variant = field_ai_weights(source)
		if weights != null:
			return _weighted(FIELD_AI_TYPES, weights, roll)
	return _weighted(FIELD_AI_TYPES, DEFAULT_FIELD_AI_WEIGHTS, roll)


# {
#   責務: [_pop_allowed: 出現率から、この枠に出現させるかを決めます]
#   処理: [
#     1: 真偽値や数値でない率、0以下100超の率は出現なしとします（乱数は使いません）
#     2: 率が100なら、乱数を使わず出現ありとします
#     3: それ以外は、popの乱数がrate/100未満なら出現ありとします
#   ]
#   引数: [
#     rate: 出現率（Variant）
#     roll: popの0以上1未満の乱数値（float）
#   ]
#   戻り値: [result: 出現させるならtrue（bool）]
# }
static func _pop_allowed(rate: Variant, roll: float) -> bool:
	if rate is bool or not (rate is int or rate is float):
		return false
	var number := float(rate)
	if is_nan(number) or is_inf(number) or number <= 0.0 or number > 100.0:
		return false
	if number == 100.0:
		return true
	return roll < number / 100.0


# {
#   責務: [_weighted: 名前と重みの表から、乱数値に対応する1つをPythonのchoicesと同じ式で選びます]
#   処理: [1: 重みの合計に乱数値を掛け、累積が初めて超える名前を返します。超えなければ最後の名前を返します]
#   引数: [
#     names: 候補の名前（Array）
#     weights: 名前と同じ順の重み（Array）
#     roll: 0以上1未満の乱数値（float）
#   ]
#   戻り値: [result: 選んだ名前（String）]
# }
static func _weighted(names: Array, weights: Array, roll: float) -> String:
	var total := 0.0
	for weight: Variant in weights:
		total += float(weight)
	var target := _unit(roll) * total
	var cumulative := 0.0
	for index in names.size():
		cumulative += float(weights[index])
		if cumulative > target:
			return str(names[index])
	return str(names[names.size() - 1])


# {
#   責務: [_unit: 乱数値を0以上1未満に収めます]
#   処理: [1: 真偽値や数値でない値と有限でない値は0とし、0以上1未満へ丸めます]
#   引数: [value: 乱数値（Variant）]
#   戻り値: [result: 0以上1未満の値（float）]
# }
static func _unit(value: Variant) -> float:
	if value is bool or not (value is int or value is float):
		return 0.0
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return 0.0
	return clampf(number, 0.0, 0.99999999)
