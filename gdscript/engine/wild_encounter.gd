# {
#   責務: [wild_encounter: 野生の遭遇で出す敵の種族・レベルを、事前に引いた乱数値だけで決める純粋契約です]
#   フィールド: []
# }
class_name WildEncounter
extends RefCounted

const RecordContract = preload("res://engine/monster_record_contract.gd")


# {
#   責務: [relative_weights: 出現表の重みを最大値で割った相対重みにします]
#   処理: [
#     1: 重みが無い項目は1として扱います（Pythonのrelative_spawn_weightsと同じ）
#     2: 数値以外・負数・有限でない値・全て0は拒否してnullを返します
#   ]
#   引数: [spawns: 出現表（Array）]
#   戻り値: [result: 相対重みの配列。拒否する場合はnull（Variant）]
# }
static func relative_weights(spawns: Array) -> Variant:
	var weights: Array = []
	# 各項目の重みを検証します（未指定は1、数値以外・負数・非有限は拒否）。
	for entry: Variant in spawns:
		if not entry is Dictionary:
			return null
		var value: Variant = entry.get("weight", 1)
		if not (value is int or value is float):
			return null
		var number := float(value)
		if is_nan(number) or is_inf(number) or number < 0.0:
			return null
		weights.append(number)
	if weights.is_empty():
		return null
	# 最大値で割って相対重みにします（全て0なら拒否）。
	var largest := float(weights.max())
	if largest <= 0.0:
		return null
	return weights.map(func(weight: float) -> float: return weight / largest)


# {
#   責務: [pick: 重み付きの出現表から、引いた乱数値に対応する一件を選びます]
#   処理: [
#     1: 累積重みと乱数値×合計で、Pythonのrandom.choicesと同じbisect_right相当の位置を求めます
#     2: 選んだ項目のレベル範囲が1以上100以下の整数で下限が上限以下でなければ拒否します
#   ]
#   引数: [
#     spawns: 出現表（Array）
#     roll: 0以上1未満の乱数値（float）
#   ]
#   戻り値: [result: okと選んだspawn、拒否した場合はreasonを持つ辞書（Dictionary）]
# }
static func pick(spawns: Array, roll: float) -> Dictionary:
	# 入力検証: 出現表の重みと乱数値の範囲を確かめます。
	var weights: Variant = relative_weights(spawns)
	if weights == null:
		return {"ok": false, "reason": "invalid_spawn_weights"}
	if is_nan(roll) or roll < 0.0 or roll >= 1.0:
		return {"ok": false, "reason": "invalid_roll"}
	# 重み付き選択: 合計×乱数値を目標に、累積重みが超える最初の位置を選びます。
	var total := 0.0
	for weight: float in weights:
		total += weight
	var target := roll * total
	var cumulative := 0.0
	var index: int = weights.size() - 1
	for i in weights.size():
		cumulative += weights[i]
		if cumulative > target:
			index = i
			break
	# レベル範囲の検証: 整数・1以上100以下・下限が上限以下であることを確かめます。
	var entry: Dictionary = spawns[index]
	var low: Variant = entry.get("min_level", 1)
	var high: Variant = entry.get("max_level", 1)
	if not (_is_whole(low) and _is_whole(high)) or low < 1 or high > 100 or low > high:
		return {"ok": false, "reason": "invalid_spawn_level"}
	return {"ok": true, "spawn": entry.duplicate(true)}


# {
#   責務: [metal_area_level_range: メタルエリアの出現レベル範囲を先頭四体のレベルから求めます]
#   処理: [
#     1: 先頭四体のレベルを降順に並べます（kadokaとmaruは10下げて最低1）
#     2: 最高と二番目の差が20以上なら最高を、そうでなければ二番目を基準にします
#   ]
#   引数: [party: 個体レコードの配列（Array）]
#   戻り値: [result: 下限と上限を持つ配列。パーティが空なら空配列（Array）]
# }
static func metal_area_level_range(party: Array) -> Array:
	# 先頭四体のレベルを集めます（kadokaとmaruは補正で10下げる）。
	var levels: Array = []
	for record: Dictionary in party.slice(0, 4):
		var monster: Dictionary = record["monster"]
		var penalty := 10 if monster["species_id"] in ["kadoka", "maru"] else 0
		levels.append(maxi(1, int(monster["level"]) - penalty))
	if levels.is_empty():
		return []
	# 降順に並べ、最高と二番目の差で基準レベルと幅を決めます。
	levels.sort()
	levels.reverse()
	var use_highest: bool = levels.size() == 1 or levels[0] - levels[1] >= 20
	var base: int = levels[0] if use_highest else levels[1]
	var spread := 5 if use_highest else 3
	return [clampi(base - spread, 1, 100), clampi(base + spread, 1, 100)]


# {
#   責務: [level_for: 選ばれた出現項目の遭遇レベルを決めます]
#   処理: [
#     1: 通常マップは出現表の範囲、メタルエリアはパーティ依存の範囲を使います
#     2: 通常マップで出現時に引いたrolled_levelが範囲内ならそれを採用します（Pythonのwild_encounter_levelと同じ）
#     3: それ以外は両端を含む範囲へ乱数値を写します
#   ]
#   引数: [
#     spawn: 選んだ出現項目（Dictionary）
#     party: メタルエリアの計算に使う個体レコード（Array）
#     context: 遭遇の文脈。normalまたはmetal_area（String）
#     roll: 0以上1未満の乱数値（float）
#   ]
#   戻り値: [result: okとlevel、拒否した場合はreasonを持つ辞書（Dictionary）]
# }
static func level_for(spawn: Dictionary, party: Array, context: String, roll: float) -> Dictionary:
	# 既定は出現表の範囲、メタルエリアのみパーティ依存の範囲へ置き換えます。
	var range_pair: Array = [int(spawn.get("min_level", 1)), int(spawn.get("max_level", 1))]
	if context == "metal_area":
		range_pair = metal_area_level_range(party)
		if range_pair.is_empty():
			return {"ok": false, "reason": "metal_area_requires_party"}
	var low: int = range_pair[0]
	var high: int = range_pair[1]
	# 出現時に決まったレベルが範囲内なら乱数を使わずそれを採用します。
	var rolled: Variant = spawn.get("rolled_level")
	if context != "metal_area" and _is_whole(rolled) and rolled >= low and rolled <= high:
		return {"ok": true, "level": int(rolled)}
	# 乱数値を検証し、両端を含む範囲へ写します。
	if is_nan(roll) or roll < 0.0 or roll >= 1.0:
		return {"ok": false, "reason": "invalid_roll"}
	return {"ok": true, "level": low + mini(int(floor(roll * float(high - low + 1))), high - low)}


# {
#   責務: [build_enemy: 選んだ出現項目と種族定義から、野生の敵の個体レコードを作ります]
#   処理: [1: レベルを決め、MonsterRecordContract.create_recordにsourceをwildとして渡します]
#   引数: [
#     spawn: 選んだ出現項目（Dictionary）
#     species: 読込済みの種族定義（Dictionary）
#     party: メタルエリアの計算に使う個体レコード（Array）
#     context: 遭遇の文脈（String）
#     level_roll: 0以上1未満の乱数値（float）
#     id: 敵個体のid（String）
#   ]
#   戻り値: [result: okとrecord（monsterとai）、拒否した場合はreasonを持つ辞書（Dictionary）]
# }
static func build_enemy(
	spawn: Dictionary, species: Dictionary, party: Array, context: String, level_roll: float, id: String
) -> Dictionary:
	# 種族定義が出現項目と一致しなければ拒否します。
	if species.is_empty() or species.get("id") != spawn.get("species_id"):
		return {"ok": false, "reason": "species_mismatch"}
	# レベルを決め、拒否された場合はその理由をそのまま返します。
	var leveled: Dictionary = level_for(spawn, party, context, level_roll)
	if not leveled["ok"]:
		return leveled
	return {"ok": true, "record": RecordContract.create_record(id, species, "", leveled["level"], "wild")}


# {
#   責務: [_is_whole: JSONから読んだ数値が整数として扱えるか判定します]
#   処理: [1: intか、有限で小数部分のないfloat（JSONの整数はGodotではfloatになる）を整数とみなします]
#   引数: [value: 判定する値（Variant）]
#   戻り値: [result: 整数として扱える場合はtrue（bool）]
# }
static func _is_whole(value: Variant) -> bool:
	# JSON由来のfloatは小数部分が無ければ整数として扱います。
	if value is int:
		return true
	return value is float and not is_nan(value) and not is_inf(value) and floor(value) == value
