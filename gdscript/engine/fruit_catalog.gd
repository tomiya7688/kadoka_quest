# {
#   責務: [fruit_catalog: 果物カタログdata/items/fruits.jsonの検証と読込を行う純粋な処理です。戦闘にはまだ接続しません]
#   フィールド: []
# }
# 設計書: docs/GDScript食べ物回復設計.md
extends RefCounted

const FRUITS_PATH := "data/items/fruits.json"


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
#   責務: [load_file: 果物カタログのJSONファイルを読み、検査結果を返します。例外は出しません]
#   処理: [1: ファイルを開き、JSONとして解析できなければ失敗を返します 2: validateへ渡します]
#   引数: [path: fruits.jsonのパス（String）]
#   戻り値: [result: validateと同じ形（Dictionary）]
# }
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("missing_file", "果物カタログがありません。")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("invalid_json", "果物カタログのJSONが不正です。")
	return validate(parsed)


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
