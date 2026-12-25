# {
#   責務: [fruit_catalog: 果物カタログdata/items/fruits.jsonと薬カタログmedicines.jsonの検証と読込を行う純粋な処理です]
#   フィールド: []
# }
# 設計書: docs/GDScript食べ物回復設計.md
extends RefCounted

const FRUITS_PATH := "data/items/fruits.json"
# 薬の定義ファイル名です。fruits.jsonと同じフォルダに置き、load_fileが一緒に読みます。
const MEDICINES_FILE := "medicines.json"
# 薬の cures に書ける状態IDです。戦闘で治す対象の状態と一致させます。
const CURE_IDS := ["poison", "sleep", "paralysis", "bleeding"]
# 治す状態IDの表示名です。状態に表示名が無い時（IDのまま届いた時）の日本語名に使います。
const STATUS_NAMES := {"poison": "毒", "sleep": "眠り", "paralysis": "まひ", "bleeding": "出血"}
const CureContract = preload("res://engine/status_cure_contract.gd")


# {
#   責務: [validate: 果物カタログ文書を検査し、アイテムIDごとの定義を返します]
#   処理: [
#     1: schema_versionが1で、itemsが空でない辞書であることを確認します
#     2: 各果物のname、正のheal_rate、favorites（数値が正の辞書）を確認します
#   ]
#   引数: [document: fruits.jsonの内容（Dictionary）]
#   戻り値: [result: 成功時はokとitems、不正時はokとerrorとmessage（Dictionary）]
# }
static func validate(document: Dictionary) -> Dictionary:
	var version: Variant = document.get("schema_version")
	if not (version is int or version is float) or int(version) != 1 or float(version) != 1.0:
		return _failure("unsupported_schema", "未対応の果物カタログ形式です。")
	var items: Variant = document.get("items")
	if not items is Dictionary or items.is_empty():
		return _failure("invalid_items", "果物の一覧がありません。")
	var result := {}
	for item_id: Variant in items:
		var entry: Variant = items[item_id]
		if not item_id is String or item_id.is_empty() or not entry is Dictionary:
			return _failure("invalid_item", "果物の定義が不正です。")
		var name: Variant = entry.get("name")
		var rate: Variant = entry.get("heal_rate")
		var favorites: Variant = entry.get("favorites")
		if not name is String or name.is_empty():
			return _failure("invalid_name", "果物の名前がありません: " + item_id)
		if not (rate is int or rate is float) or float(rate) <= 0.0:
			return _failure("invalid_heal_rate", "回復割合は正の数にしてください: " + item_id)
		if not favorites is Dictionary:
			return _failure("invalid_favorites", "好み補正がありません: " + item_id)
		var parsed := {}
		for character_id: Variant in favorites:
			var value: Variant = favorites[character_id]
			if not character_id is String or not (value is int or value is float) or float(value) <= 0.0:
				return _failure("invalid_favorite", "好み補正が不正です: " + item_id)
			parsed[character_id] = float(value)
		result[item_id] = {"name": name, "heal_rate": float(rate), "favorites": parsed}
	return {"ok": true, "items": result}


# {
#   責務: [validate_medicines: 薬カタログ文書を検査し、アイテムIDごとの定義を果物と同じ形で返します]
#   処理: [
#     1: schema_versionが1で、itemsが空でない辞書であることを確認します
#     2: 各薬のname、hp_rate・mp_rate（0〜1の有限値）を確認します
#     3: 任意のcures（CURE_IDSの重複なし非空配列）を確認します。curesが無い薬は、HPとMPの両方が0なら拒否します
#     4: hp_rateをheal_rate、mp_rateをmp_rate、favoritesを空辞書にして返します。curesがあれば、それも返します
#   ]
#   引数: [document: medicines.jsonの内容（Dictionary）]
#   戻り値: [result: 成功時はokとitems、不正時はokとerrorとmessage（Dictionary）]
# }
static func validate_medicines(document: Dictionary) -> Dictionary:
	var version: Variant = document.get("schema_version")
	if not (version is int or version is float) or int(version) != 1 or float(version) != 1.0:
		return _failure("unsupported_medicines_schema", "未対応の薬カタログ形式です。")
	var items: Variant = document.get("items")
	if not items is Dictionary or items.is_empty():
		return _failure("invalid_medicine_items", "薬の一覧がありません。")
	var result := {}
	for item_id: Variant in items:
		var entry: Variant = items[item_id]
		if not item_id is String or item_id.is_empty() or not entry is Dictionary:
			return _failure("invalid_medicine", "薬の定義が不正です。")
		var name: Variant = entry.get("name")
		if not name is String or name.is_empty():
			return _failure("invalid_medicine_name", "薬の名前がありません: " + item_id)
		var hp_rate: Variant = entry.get("hp_rate")
		var mp_rate: Variant = entry.get("mp_rate")
		if not _is_rate(hp_rate) or not _is_rate(mp_rate):
			return _failure("invalid_medicine_rate", "回復割合は0から1の数にしてください: " + item_id)
		var cures: Array = []
		if entry.has("cures"):
			var raw_cures: Variant = entry["cures"]
			if not raw_cures is Array or raw_cures.is_empty():
				return _failure("invalid_medicine_cures", "治せる状態の指定が不正です: " + item_id)
			for cure: Variant in raw_cures:
				if not cure is String or not cure in CURE_IDS or cure in cures:
					return _failure("invalid_medicine_cures", "治せる状態の指定が不正です: " + item_id)
				cures.append(cure)
		# 治す状態がある薬は、HPとMPを増やさなくても有効です。
		if float(hp_rate) == 0.0 and float(mp_rate) == 0.0 and cures.is_empty():
			return _failure("empty_medicine_rate", "HPとMPの両方が0で治す状態もない薬は作れません: " + item_id)
		result[item_id] = {"name": name, "heal_rate": float(hp_rate), "mp_rate": float(mp_rate), "favorites": {}}
		if not cures.is_empty():
			result[item_id]["cures"] = cures
	return {"ok": true, "items": result}


# {
#   責務: [load_medicines: 薬カタログのJSONを読みます。ファイルが無ければ空の一覧を成功として返します]
#   処理: [
#     1: ファイルが無ければ、薬が無いことを示す成功を返します
#     2: JSONとして解析できなければ失敗を返します
#     3: validate_medicinesへ渡します
#   ]
#   引数: [path: medicines.jsonのパス（String）]
#   戻り値: [result: 成功時はokとitems（空もあり）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func load_medicines(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": true, "items": {}}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("invalid_medicines_json", "薬カタログのJSONが不正です。")
	return validate_medicines(parsed)


# {
#   責務: [merge_medicines: 果物のitemsと薬のitemsを1つの辞書にまとめます。IDが重なれば失敗します]
#   処理: [
#     1: 果物のitemsを複製して並べます
#     2: 薬のIDが果物と重なれば失敗を返します
#     3: 重ならなければ薬を末尾へ足して返します
#   ]
#   引数: [
#     fruit_items: 検証済みの果物のitems（Dictionary）
#     medicine_items: 検証済みの薬のitems（Dictionary）
#   ]
#   戻り値: [result: 成功時はokとitems、重複時はokとerrorとmessage（Dictionary）]
# }
static func merge_medicines(fruit_items: Dictionary, medicine_items: Dictionary) -> Dictionary:
	var merged := fruit_items.duplicate(true)
	for item_id: String in medicine_items:
		if merged.has(item_id):
			return _failure("duplicate_item", "果物と薬でIDが重なっています: " + item_id)
		merged[item_id] = medicine_items[item_id].duplicate(true)
	return {"ok": true, "items": merged}


# {
#   責務: [load_file: 果物カタログと、同じフォルダの薬カタログを読み、1つのitemsにまとめて返します。例外は出しません]
#   処理: [
#     1: ファイルを開き、JSONとして解析できなければ失敗を返します
#     2: validateへ渡します
#     3: 同じフォルダのmedicines.jsonがあれば読み、果物と重なりなく合わせます。無ければ果物だけを返します
#   ]
#   引数: [path: fruits.jsonのパス（String）]
#   戻り値: [result: validateと同じ形（Dictionary）]
# }
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("missing_file", "果物カタログがありません。")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("invalid_json", "果物カタログのJSONが不正です。")
	var fruits: Dictionary = validate(parsed)
	if not fruits["ok"]:
		return fruits
	var medicines: Dictionary = load_medicines(path.get_base_dir().path_join(MEDICINES_FILE))
	if not medicines["ok"]:
		return medicines
	return merge_medicines(fruits["items"], medicines["items"])


# {
#   責務: [mp_rate_for: 道具のMP回復割合を返します。果物は0、薬は定義の値です]
#   処理: [1: 定義のmp_rateを読み、無ければ0.0を返します]
#   引数: [
#     catalog: itemsの辞書（Dictionary）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: MP回復割合（float）。定義がなければ0.0]
# }
static func mp_rate_for(catalog: Dictionary, item_id: String) -> float:
	var entry: Variant = catalog.get(item_id)
	if not entry is Dictionary:
		return 0.0
	return float(entry.get("mp_rate", 0.0))


# {
#   責務: [cures_for: 道具が治せる状態IDの配列を、定義の順のまま返します]
#   処理: [
#     1: 定義がなければ空配列を返します
#     2: 定義のcures（無ければ空）の複製を返します
#   ]
#   引数: [
#     catalog: itemsの辞書（Dictionary）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: 治せる状態IDの配列（Array）。治す状態が無ければ空]
# }
static func cures_for(catalog: Dictionary, item_id: String) -> Array:
	var entry: Variant = catalog.get(item_id)
	if not entry is Dictionary:
		return []
	var cures: Array = entry.get("cures", [])
	return cures.duplicate()


# {
#   責務: [cure_targets: 道具が治せる状態のうち、対象の状態一覧に解除できるものがあるIDだけを定義の順に返します]
#   処理: [
#     1: 道具の治せる状態IDを順に見ます
#     2: 対象の状態一覧で解除可能な候補があるIDだけを残します。一覧が不正なら候補なしとして扱います
#   ]
#   引数: [
#     catalog: itemsの辞書（Dictionary）
#     item_id: 道具のID（String）
#     effects: 対象の状態一覧（Array）
#   ]
#   戻り値: [result: 治せる状態IDの配列（Array）。無ければ空]
# }
static func cure_targets(catalog: Dictionary, item_id: String, effects: Array) -> Array:
	var found: Array = []
	for status_id: Variant in cures_for(catalog, item_id):
		var selected: Dictionary = CureContract.select_candidate(effects, status_id)
		if selected.get("candidate_index", -1) >= 0:
			found.append(status_id)
	return found


# {
#   責務: [is_cure_only: 道具がHPもMPも回復せず、状態を治すだけかを返します]
#   処理: [
#     1: 定義があり、治せる状態が1つ以上あることを確認します
#     2: HPの回復割合とMPの回復割合が両方0以下なら真を返します
#   ]
#   引数: [
#     catalog: itemsの辞書（Dictionary）
#     item_id: 道具のID（String）
#   ]
#   戻り値: [result: 治すだけの道具なら真（bool）]
# }
static func is_cure_only(catalog: Dictionary, item_id: String) -> bool:
	var entry: Variant = catalog.get(item_id)
	if not entry is Dictionary or cures_for(catalog, item_id).is_empty():
		return false
	return float(entry.get("heal_rate", 0.0)) <= 0.0 and mp_rate_for(catalog, item_id) <= 0.0


# {
#   責務: [_is_rate: 値が0以上1以下の有限な数かを返します]
#   処理: [1: int・floatで、0以上1以下、かつ有限なら真を返します]
#   引数: [value: 検査する値（Variant）]
#   戻り値: [result: 条件を満たせば真（bool）]
# }
static func _is_rate(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number >= 0.0 and number <= 1.0


# {
#   責務: [heal_rate_for: 果物と使用対象キャラから回復割合を決めます]
#   処理: [
#     1: カタログに果物がなければ失敗を返します
#     2: 対象キャラの好み補正があればその割合、なければ基準のheal_rateを返します
#   ]
#   引数: [
#     catalog: validateが返したitems辞書（Dictionary）
#     item_id: 果物のID（String）
#     character_id: 使用対象のキャラID（String）
#   ]
#   戻り値: [result: 成功時はok=trueとrate（float）、果物がなければok=falseとerror（Dictionary）]
# }
static func heal_rate_for(catalog: Dictionary, item_id: String, character_id: String) -> Dictionary:
	var entry: Variant = catalog.get(item_id)
	if not entry is Dictionary:
		return {"ok": false, "rate": 0.0, "error": "unknown_item"}
	var favorites: Dictionary = entry.get("favorites", {})
	if favorites.has(character_id):
		return {"ok": true, "rate": float(favorites[character_id]), "error": ""}
	return {"ok": true, "rate": float(entry.get("heal_rate", 0.0)), "error": ""}


# {
#   責務: [heal_amount: 最大HPと回復割合から回復量を計算します]
#   処理: [1: 最大HPに割合を掛けて切り捨て、最低1にします]
#   引数: [
#     max_hp: 対象の最大HP（int、1以上を前提とする。0以下は呼出し側の不正として扱う）
#     rate: 回復割合（float、正の値を前提とする）
#   ]
#   戻り値: [result: 回復量。結果は常に1以上（int）]
# }
static func heal_amount(max_hp: int, rate: float) -> int:
	return maxi(1, int(float(max_hp) * rate))


# {
#   責務: [_failure: 失敗結果を作ります]
#   処理: [1: ok=falseの辞書を返します]
#   引数: [
#     error: 失敗の種類（String）
#     message: 説明（String）
#   ]
#   戻り値: [result: 失敗結果（Dictionary）]
# }
static func _failure(error: String, message: String) -> Dictionary:
	return {"ok": false, "error": error, "message": message}
