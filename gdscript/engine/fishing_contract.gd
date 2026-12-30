# {
#   責務: [fishing_contract: 釣りシステムの純粋ロジック契約です。水域テーブル検証・釣り可能地点判定・成功/失敗判定・魚種抽選・サイズ決定・将来条件照合を担当します。ファイルI/OやUIへ依存しません]
#   フィールド: []
# }
extends RefCounted

const FISHING_PATH := "data/fishing/fishing.json"
const EVENT_TYPE := "fishing"
const DEFAULT_SUCCESS_RATE := 0.7
const DEFAULT_MIN_SUCCESS_RATE := 0.05
const DEFAULT_MAX_SUCCESS_RATE := 0.98
const DEFAULT_FISHABLE_TILES := ["water", "river", "pond", "lake", "sea"]


# {
#   責務: [validate_catalog: 釣り定義JSONを検証し、省略値を補ったカタログ辞書を返します]
#   処理: [
#     1: schema_version、fishes辞書、water_tables辞書が正しい形式か検査します
#     2: 各魚種の名前・weight・difficulty・min_cm・max_cm・uses・conditionsを検査します
#     3: 各水域テーブルの要素が既知の魚IDと正のweightを持つか検査します
#     4: rodsとfishable_tilesを検査し、省略時は安全な既定値を補います
#   ]
#   引数: [raw: JSONから読み取った釣り定義（Variant）]
#   戻り値: [result: 成功時はok=trueとcatalog、失敗時はok=falseとerrorとmessage（Dictionary）]
# }
static func validate_catalog(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return _failure("invalid_catalog", "釣り定義がオブジェクトではありません。")
	var fishes_raw: Variant = raw.get("fishes")
	if not fishes_raw is Dictionary or fishes_raw.is_empty():
		return _failure("invalid_fishes", "fishesが空または不正です。")
	var fishes := {}
	for fish_id: Variant in fishes_raw:
		if not fish_id is String or fish_id.is_empty():
			return _failure("invalid_fish_id", "魚IDが不正です: " + str(fish_id))
		var entry: Variant = fishes_raw[fish_id]
		if not entry is Dictionary:
			return _failure("invalid_fish_entry", "魚定義がオブジェクトではありません: " + fish_id)
		var name_val: Variant = entry.get("name")
		if not name_val is String or name_val.is_empty():
			return _failure("invalid_fish_name", "魚の名前が不正です: " + fish_id)
		var weight := float(entry.get("weight", 0.0))
		if not _is_number(entry.get("weight")) or not is_finite(weight) or weight <= 0.0:
			return _failure("invalid_fish_weight", "魚の出現ウェイトは正の数にしてください: " + fish_id)
		var difficulty := float(entry.get("difficulty", 0.0))
		if not _is_number(entry.get("difficulty")) or not is_finite(difficulty) or difficulty < 0.0 or difficulty > 1.0:
			return _failure("invalid_fish_difficulty", "魚の難易度は0以上1以下にしてください: " + fish_id)
		var min_cm_val: Variant = entry.get("min_cm")
		var max_cm_val: Variant = entry.get("max_cm")
		if not _is_whole_positive(min_cm_val) or not _is_whole_positive(max_cm_val) or int(max_cm_val) < int(min_cm_val):
			return _failure("invalid_fish_size", "魚のサイズ範囲が不正です: " + fish_id)
		var uses: Variant = entry.get("uses", [])
		if not uses is Array:
			return _failure("invalid_fish_uses", "魚のusesは配列にしてください: " + fish_id)
		var conditions: Variant = entry.get("conditions", {})
		if not conditions is Dictionary:
			return _failure("invalid_fish_conditions", "魚のconditionsはオブジェクトにしてください: " + fish_id)
		fishes[fish_id] = {
			"id": fish_id,
			"name": name_val,
			"description": str(entry.get("description", "")),
			"weight": weight,
			"difficulty": difficulty,
			"min_cm": int(min_cm_val),
			"max_cm": int(max_cm_val),
			"uses": uses.duplicate(true),
			"conditions": conditions.duplicate(true),
		}

	var tables_raw: Variant = raw.get("water_tables")
	if not tables_raw is Dictionary or tables_raw.is_empty():
		return _failure("invalid_water_tables", "water_tablesが空または不正です。")
	var water_tables := {}
	for water_type: Variant in tables_raw:
		if not water_type is String or water_type.is_empty():
			return _failure("invalid_water_type", "水域IDが不正です: " + str(water_type))
		var rows: Variant = tables_raw[water_type]
		if not rows is Array or rows.is_empty():
			return _failure("invalid_water_table", "水域テーブルが空または不正です: " + water_type)
		var validated_rows: Array = []
		for row: Variant in rows:
			if not row is Dictionary:
				return _failure("invalid_table_entry", "水域テーブル要素がオブジェクトではありません: " + water_type)
			var row_fish_id: Variant = row.get("fish_id")
			if not row_fish_id is String or not fishes.has(row_fish_id):
				return _failure("unknown_fish_id", "未知の魚IDを参照しています: " + str(row_fish_id))
			var row_weight_val: Variant = row.get("weight", fishes[row_fish_id]["weight"])
			var row_weight := float(row_weight_val)
			if not _is_number(row_weight_val) or not is_finite(row_weight) or row_weight <= 0.0:
				return _failure("invalid_table_weight", "テーブルのweightは正の数にしてください: " + row_fish_id)
			var row_conditions: Variant = row.get("conditions", {})
			if not row_conditions is Dictionary:
				return _failure("invalid_table_conditions", "テーブルのconditionsはオブジェクトにしてください: " + row_fish_id)
			(
				validated_rows
				. append(
					{
						"fish_id": row_fish_id,
						"weight": row_weight,
						"conditions": row_conditions.duplicate(true),
					}
				)
			)
		water_tables[water_type] = validated_rows

	var rods_raw: Variant = raw.get("rods", {})
	if not rods_raw is Dictionary:
		return _failure("invalid_rods", "rodsはオブジェクトにしてください。")
	var rods := {}
	for rod_id: Variant in rods_raw:
		if not rod_id is String or rod_id.is_empty() or not rods_raw[rod_id] is Dictionary:
			return _failure("invalid_rod_entry", "釣り竿定義が不正です: " + str(rod_id))
		var rod_entry: Dictionary = rods_raw[rod_id]
		rods[rod_id] = {
			"name": str(rod_entry.get("name", rod_id)),
			"success_bonus": float(rod_entry.get("success_bonus", 0.0)),
			"rare_weight_bonus": float(rod_entry.get("rare_weight_bonus", 1.0)),
			"max_difficulty_bonus": float(rod_entry.get("max_difficulty_bonus", 0.0)),
		}

	var fishable_raw: Variant = raw.get("fishable_tiles", DEFAULT_FISHABLE_TILES)
	if not fishable_raw is Array:
		return _failure("invalid_fishable_tiles", "fishable_tilesは配列にしてください。")
	var fishable_tiles: Array = []
	for tile_name: Variant in fishable_raw:
		if tile_name is String and not tile_name.is_empty():
			fishable_tiles.append(tile_name)

	return {
		"ok": true,
		"catalog":
		{
			"default_success_rate": float(raw.get("default_success_rate", DEFAULT_SUCCESS_RATE)),
			"min_success_rate": float(raw.get("min_success_rate", DEFAULT_MIN_SUCCESS_RATE)),
			"max_success_rate": float(raw.get("max_success_rate", DEFAULT_MAX_SUCCESS_RATE)),
			"fishable_tiles": fishable_tiles,
			"fishes": fishes,
			"water_tables": water_tables,
			"rods": rods,
		},
	}


# {
#   責務: [can_fish: 指定イベントとタイルで釣りを開始できるか判定します]
#   処理: [
#     1: eventがtype=fishingまたはkind=fishingの辞書であることを確認します
#     2: water_typeが水域テーブルに存在するか確認します
#     3: allow_any_tileがtrueでない限り、tile_idが釣り可能タイル一覧に含まれるか確認します
#   ]
#   引数: [
#     event: 調べる対象のマップイベント（Variant）
#     tile_id: 対象タイルのブロックID（String）
#     catalog: validate_catalog済みのカタログ（Dictionary）
#   ]
#   戻り値: [result: 開始可能ならok=trueとwater_type、不可ならok=falseとerrorとmessage（Dictionary）]
# }
static func can_fish(event: Variant, tile_id: String, catalog: Dictionary) -> Dictionary:
	if not event is Dictionary:
		return _failure("not_fishing_event", "ここでは釣りをできません。")
	var is_fishing: bool = event.get("type") == EVENT_TYPE or event.get("kind") == EVENT_TYPE
	if not is_fishing:
		return _failure("not_fishing_event", "釣りポイントではありません。")
	var water_type: Variant = event.get("water_type", "")
	var tables: Dictionary = catalog.get("water_tables", {})
	if not water_type is String or water_type.is_empty() or not tables.has(water_type):
		return _failure("unknown_water_type", "未知の水域です: " + str(water_type))
	var allow_any: bool = event.get("allow_any_tile", false) == true
	if not allow_any:
		var allowed_tiles: Array = event.get("fishable_tiles", catalog.get("fishable_tiles", DEFAULT_FISHABLE_TILES))
		if not allowed_tiles is Array or tile_id.is_empty() or not (tile_id in allowed_tiles):
			return _failure("not_fishable", "釣れない場所では釣りを開始できません。")
	return {"ok": true, "water_type": water_type}


# {
#   責務: [check_conditions: 将来条件（時間帯・天候・餌など）を魚データを書き直さずに照合します]
#   処理: [
#     1: requiredが空なら常にtrueを返します
#     2: 各キーについてcontextの値と一致するか、配列なら含まれるかを確認します
#   ]
#   引数: [
#     required: 魚またはテーブル行が要求する任意条件（Dictionary）
#     context: 現在の環境コンテキスト（Dictionary）
#   ]
#   戻り値: [result: 全条件を満たせばtrue、1つでも満たさなければfalse（bool）]
# }
static func check_conditions(required: Dictionary, context: Dictionary) -> bool:
	for key: Variant in required:
		if not context.has(key):
			return false
		var expected: Variant = required[key]
		var actual: Variant = context[key]
		if expected is Array:
			if not (actual in expected):
				return false
		elif actual != expected:
			return false
	return true


# {
#   責務: [filter_candidates: 水域テーブルから現在条件に合う魚候補を集め、釣り竿補正を適用します]
#   処理: [
#     1: 指定水域の各行について、魚定義側・テーブル行側のconditionsを照合します
#     2: 条件一致した候補に釣り竿のrare_weight_bonus（レア・収集枠向け）を適用して返します
#   ]
#   引数: [
#     water_type: 水域ID（String）
#     catalog: validate_catalog済みのカタログ（Dictionary）
#     context: 時間帯・天候・餌等の任意コンテキスト（Dictionary）
#     rod_id: 使用する釣り竿ID。空文字なら補正なし（String）
#   ]
#   戻り値: [result: fish_id・weight・difficultyを含む候補辞書配列（Array）]
# }
static func filter_candidates(water_type: String, catalog: Dictionary, context: Dictionary = {}, rod_id: String = "") -> Array:
	var tables: Dictionary = catalog.get("water_tables", {})
	var fishes: Dictionary = catalog.get("fishes", {})
	if not tables.has(water_type):
		return []
	var rods: Dictionary = catalog.get("rods", {})
	var rare_bonus := 1.0
	if not rod_id.is_empty() and rods.has(rod_id):
		rare_bonus = maxf(1.0, float(rods[rod_id].get("rare_weight_bonus", 1.0)))
	var candidates: Array = []
	for row: Dictionary in tables[water_type]:
		var fish_id := str(row["fish_id"])
		if not fishes.has(fish_id):
			continue
		var fish_def: Dictionary = fishes[fish_id]
		if not check_conditions(fish_def.get("conditions", {}), context):
			continue
		if not check_conditions(row.get("conditions", {}), context):
			continue
		var weight := float(row["weight"])
		var uses: Array = fish_def.get("uses", [])
		# 釣り竿を持っている場合は収集枠の出現重みへボーナスを与える（未所持でも候補から外さない）
		if rare_bonus > 1.0 and ("collection" in uses or fish_id == "rare_fish"):
			weight *= rare_bonus
		(
			candidates
			. append(
				{
					"fish_id": fish_id,
					"name": fish_def["name"],
					"weight": weight,
					"difficulty": float(fish_def["difficulty"]),
					"min_cm": int(fish_def["min_cm"]),
					"max_cm": int(fish_def["max_cm"]),
					"uses": uses.duplicate(true),
				}
			)
		)
	return candidates


# {
#   責務: [compute_success_rate: 釣り竿補正と難易度を反映した成功率を計算します]
#   処理: [1: default_success_rateから難易度補正を引き、釣り竿ボーナスを足して上下限へ丸めます]
#   引数: [
#     catalog: validate_catalog済みのカタログ（Dictionary）
#     rod_id: 使用する釣り竿ID。空文字なら補正なし（String）
#     difficulty: 対象難易度（0.0〜1.0、float）
#   ]
#   戻り値: [result: min_success_rate〜max_success_rateに収まる成功率（float）]
# }
static func compute_success_rate(catalog: Dictionary, rod_id: String = "", difficulty: float = 0.0) -> float:
	var base := float(catalog.get("default_success_rate", DEFAULT_SUCCESS_RATE))
	var bonus := 0.0
	var rods: Dictionary = catalog.get("rods", {})
	if not rod_id.is_empty() and rods.has(rod_id):
		bonus = float(rods[rod_id].get("success_bonus", 0.0))
	var min_rate := float(catalog.get("min_success_rate", DEFAULT_MIN_SUCCESS_RATE))
	var max_rate := float(catalog.get("max_success_rate", DEFAULT_MAX_SUCCESS_RATE))
	return clampf(base + bonus - clampf(difficulty, 0.0, 1.0) * 0.2, min_rate, max_rate)


# {
#   責務: [roll_success: 成功/失敗判定のみを魚種抽選から分離して実行します]
#   処理: [1: 明示的な乱数rollが成功率未満かを返します]
#   引数: [
#     success_rate: 成功率（0.0〜1.0、float）
#     roll: 0.0以上1.0未満の乱数値（float）
#   ]
#   戻り値: [result: 成功ならtrue、失敗ならfalse（bool）]
# }
static func roll_success(success_rate: float, roll: float) -> bool:
	var clamped_roll := clampf(roll, 0.0, 0.99999999)
	return clamped_roll < clampf(success_rate, 0.0, 1.0)


# {
#   責務: [pick_fish: 候補配列からウェイト付き抽選で1匹の魚を選びます]
#   処理: [
#     1: 全候補のweight合計を求めます
#     2: roll * totalの累積位置に対応する候補を返します
#   ]
#   引数: [
#     candidates: filter_candidatesが返した候補配列（Array）
#     roll: 0.0以上1.0未満の乱数値（float）
#   ]
#   戻り値: [result: 選ばれた候補辞書、候補が空なら空辞書（Dictionary）]
# }
static func pick_fish(candidates: Array, roll: float) -> Dictionary:
	if candidates.is_empty():
		return {}
	var total := 0.0
	for candidate: Dictionary in candidates:
		total += maxf(0.0, float(candidate.get("weight", 0.0)))
	if total <= 0.0:
		return {}
	var target := clampf(roll, 0.0, 0.99999999) * total
	var acc := 0.0
	for candidate: Dictionary in candidates:
		acc += maxf(0.0, float(candidate.get("weight", 0.0)))
		if target < acc:
			return candidate
	return candidates[candidates.size() - 1]


# {
#   責務: [roll_size_cm: 魚のmin_cm〜max_cmの範囲からサイズを決定します]
#   処理: [1: 明示的な乱数rollを用いて整数cmへ線形写像します]
#   引数: [
#     fish_def: min_cmとmax_cmを持つ魚定義辞書（Dictionary）
#     roll: 0.0以上1.0未満の乱数値（float）
#   ]
#   戻り値: [result: 決定されたサイズ（cm、int）]
# }
static func roll_size_cm(fish_def: Dictionary, roll: float) -> int:
	var min_cm := int(fish_def.get("min_cm", 1))
	var max_cm := int(fish_def.get("max_cm", min_cm))
	if max_cm <= min_cm:
		return min_cm
	var span := max_cm - min_cm + 1
	return min_cm + int(floorf(clampf(roll, 0.0, 0.99999999) * float(span)))


# {
#   責務: [attempt_fishing: 釣り可能判定→候補絞り込み→成功/失敗判定→魚種抽選→サイズ決定を分離実行します]
#   処理: [
#     1: can_fishで釣り可能場所を検査します
#     2: filter_candidatesで水域と将来条件に合う候補を求めます
#     3: roll_successで成否を判定し、失敗時は魚種抽選を行わず終了します
#     4: 成功時のみpick_fishとroll_size_cmで釣果を確定します
#   ]
#   引数: [
#     event: マップの釣りイベント（Variant）
#     tile_id: 対象タイルのブロックID（String）
#     catalog: validate_catalog済みのカタログ（Dictionary）
#     success_roll: 成否判定用の0.0以上1.0未満の乱数（float）
#     pick_roll: 魚種抽選用の0.0以上1.0未満の乱数（float）
#     size_roll: サイズ決定用の0.0以上1.0未満の乱数（float）
#     context: 将来拡張用の環境コンテキスト（Dictionary）
#     rod_id: 使用する釣り竿ID（String）
#   ]
#   戻り値: [result: 釣果または失敗理由をまとめた結果辞書（Dictionary）]
# }
static func attempt_fishing(
	event: Variant,
	tile_id: String,
	catalog: Dictionary,
	success_roll: float,
	pick_roll: float,
	size_roll: float,
	context: Dictionary = {},
	rod_id: String = ""
) -> Dictionary:
	var allowed := can_fish(event, tile_id, catalog)
	if not allowed["ok"]:
		return allowed
	var water_type := str(allowed["water_type"])
	var candidates := filter_candidates(water_type, catalog, context, rod_id)
	if candidates.is_empty():
		return _failure("no_candidates", "今の条件では釣れる魚がいません。")
	var success_rate := compute_success_rate(catalog, rod_id, 0.0)
	if not roll_success(success_rate, success_roll):
		return {
			"ok": true,
			"caught": false,
			"water_type": water_type,
			"success_rate": success_rate,
			"message": "魚に逃げられてしまった…",
		}
	var picked := pick_fish(candidates, pick_roll)
	if picked.is_empty():
		return _failure("pick_failed", "魚を選べませんでした。")
	var size_cm := roll_size_cm(picked, size_roll)
	return {
		"ok": true,
		"caught": true,
		"water_type": water_type,
		"fish_id": picked["fish_id"],
		"name": picked["name"],
		"size_cm": size_cm,
		"uses": picked["uses"],
		"success_rate": success_rate,
		"message": "%s（%dcm）を釣り上げた！" % [picked["name"], size_cm],
	}


# {
#   責務: [fish_names: カタログ内の全魚種からIDと表示名の辞書を返します]
#   処理: [1: fishes辞書の各要素からid->nameの写像を作ります]
#   引数: [catalog: validate_catalog済みのカタログ（Dictionary）]
#   戻り値: [result: 魚IDから表示名への辞書（Dictionary）]
# }
static func fish_names(catalog: Dictionary) -> Dictionary:
	var names := {}
	var fishes: Dictionary = catalog.get("fishes", {})
	for fish_id: String in fishes:
		names[fish_id] = str(fishes[fish_id].get("name", fish_id))
	return names


# {
#   責務: [_is_number: 値がintまたはfloatか判定します]
#   処理: [1: 型がintまたはfloatならtrueを返します]
#   引数: [value: 検証対象の値（Variant）]
#   戻り値: [result: 数値型ならtrue（bool）]
# }
static func _is_number(value: Variant) -> bool:
	return value is int or value is float


# {
#   責務: [_is_whole_positive: 値が有限の正の整数（小数部のないfloat含む）か判定します]
#   処理: [1: JSON由来のfloat整数も含め、1以上の整数であることを検証します]
#   引数: [value: 検証対象の値（Variant）]
#   戻り値: [result: 正の整数ならtrue（bool）]
# }
static func _is_whole_positive(value: Variant) -> bool:
	if not _is_number(value):
		return false
	var num := float(value)
	return is_finite(num) and num >= 1.0 and num == floorf(num)


# {
#   責務: [_failure: 理由付きの失敗結果辞書を作ります]
#   処理: [1: ok=falseとerror・messageをまとめます]
#   引数: [
#     error: エラー識別子（String）
#     message: 表示文（String）
#   ]
#   戻り値: [result: 失敗結果辞書（Dictionary）]
# }
static func _failure(error: String, message: String) -> Dictionary:
	return {"ok": false, "error": error, "message": message}
