# {
#   責務: [food_preference_contract: 食べ物アイテム定義と種族ごとの食嗜好計算・使用処理を担当する純粋ロジック契約。ファイルI/Oや描画は行いません]
#   フィールド: []
# }
extends RefCounted

const FOODS_PATH := "data/items/foods.json"
const DEFAULT_MULTIPLIERS := {
	"super_favorite": 1.5,
	"favorite": 1.25,
	"normal": 1.0,
	"dislike": 0.6,
}
const VALID_RANKS := ["super_favorite", "favorite", "normal", "dislike"]


# {
#   責務: [parse_catalog: foods.json相当の文書を検証・正規化し、食べ物定義と食嗜好表を返します]
#   処理: [
#     1: schema_versionとitems辞書の形式を確認します
#     2: preference_multipliersとitemsの各定義、species_preferencesを検証・正規化して返します
#   ]
#   引数: [document: 読み込んだfoods.json相当の値（Variant）]
#   戻り値: [result: ok=trueとcatalog・warnings、またはok=falseとerror・message・warnings（Dictionary）]
# }
static func parse_catalog(document: Variant) -> Dictionary:
	var warnings: Array[String] = []
	if not document is Dictionary:
		return {"ok": false, "error": "invalid_document", "message": "foods文書が辞書ではありません。", "warnings": warnings}
	if int(document.get("schema_version", 0)) != 1:
		return {"ok": false, "error": "invalid_schema", "message": "schema_versionが1ではありません。", "warnings": warnings}
	var raw_items: Variant = document.get("items")
	if not raw_items is Dictionary or raw_items.is_empty():
		return {"ok": false, "error": "missing_items", "message": "items辞書が空または不正です。", "warnings": warnings}
	var multipliers := DEFAULT_MULTIPLIERS.duplicate()
	var raw_multipliers: Variant = document.get("preference_multipliers")
	if raw_multipliers is Dictionary:
		for rank: Variant in raw_multipliers:
			var rank_key := str(rank)
			var value: Variant = raw_multipliers[rank]
			if rank_key in VALID_RANKS and _positive_number(value):
				multipliers[rank_key] = float(value)
			else:
				warnings.append("不正な好み倍率を無視しました: " + rank_key)
	var items := {}
	for food_id: Variant in raw_items:
		if not food_id is String or str(food_id).is_empty():
			return {"ok": false, "error": "invalid_food_id", "message": "不正な食べ物IDが含まれています。", "warnings": warnings}
		var normalized := _normalize_food(str(food_id), raw_items[food_id])
		if not normalized["ok"]:
			return {"ok": false, "error": "invalid_food", "message": str(normalized["message"]), "warnings": warnings}
		items[str(food_id)] = normalized["food"]
	var preferences := {}
	var raw_preferences: Variant = document.get("species_preferences", {})
	if not raw_preferences is Dictionary:
		return {"ok": false, "error": "invalid_preferences", "message": "species_preferencesが辞書ではありません。", "warnings": warnings}
	for species_id: Variant in raw_preferences:
		if not species_id is String or str(species_id).is_empty():
			warnings.append("空または非文字列の種族IDを無視しました。")
			continue
		var species_map: Variant = raw_preferences[species_id]
		if not species_map is Dictionary:
			warnings.append("種族の食嗜好定義が辞書ではありません: " + str(species_id))
			continue
		var normalized_map := {}
		for food_key: Variant in species_map:
			var food_name := str(food_key)
			var rank_value := str(species_map[food_key])
			if rank_value not in VALID_RANKS:
				warnings.append("不正な好みランクを無視しました: %s.%s" % [species_id, food_name])
				continue
			normalized_map[food_name] = rank_value
		preferences[str(species_id)] = normalized_map
	return {
		"ok": true,
		"catalog":
		{
			"schema_version": 1,
			"preference_multipliers": multipliers,
			"items": items,
			"species_preferences": preferences,
		},
		"warnings": warnings,
	}


# {
#   責務: [_normalize_food: 1件の食べ物アイテム定義を検証・正規化します]
#   処理: [1: 名前・HP/MP回復量・任意のbuff・cure_status・tags・descriptionを正規化します]
#   引数: [
#     food_id: 食べ物ID（String）
#     entry: 定義候補（Variant）
#   ]
#   戻り値: [result: ok=trueとfood、またはok=falseとmessage（Dictionary）]
# }
static func _normalize_food(food_id: String, entry: Variant) -> Dictionary:
	if not entry is Dictionary:
		return {"ok": false, "message": "食べ物定義が辞書ではありません: " + food_id}
	var display_name: Variant = entry.get("name")
	if not display_name is String or str(display_name).is_empty():
		return {"ok": false, "message": "食べ物のnameが不正です: " + food_id}
	var hp_heal: Variant = entry.get("hp_heal", 0)
	var mp_heal: Variant = entry.get("mp_heal", 0)
	if not _non_negative_integer(hp_heal) or not _non_negative_integer(mp_heal):
		return {"ok": false, "message": "回復量が不正です: " + food_id}
	var buff := {}
	var raw_buff: Variant = entry.get("buff")
	if raw_buff != null:
		if not raw_buff is Dictionary:
			return {"ok": false, "message": "buffが辞書ではありません: " + food_id}
		var stat_name := str(raw_buff.get("stat", ""))
		var amount: Variant = raw_buff.get("amount", 0)
		var turns: Variant = raw_buff.get("turns", 0)
		if stat_name.is_empty() or not _positive_integer(amount) or not _positive_integer(turns):
			return {"ok": false, "message": "buffの値が不正です: " + food_id}
		buff = {"stat": stat_name, "amount": int(amount), "turns": int(turns)}
	var cure_status: Array[String] = []
	var raw_cure: Variant = entry.get("cure_status", [])
	if raw_cure is Array:
		for status_id: Variant in raw_cure:
			if status_id is String and not str(status_id).is_empty() and str(status_id) not in cure_status:
				cure_status.append(str(status_id))
	var tags: Array[String] = []
	var raw_tags: Variant = entry.get("tags", [])
	if raw_tags is Array:
		for tag: Variant in raw_tags:
			if tag is String and not str(tag).is_empty() and str(tag) not in tags:
				tags.append(str(tag))
	return {
		"ok": true,
		"food":
		{
			"id": food_id,
			"name": str(display_name),
			"hp_heal": int(hp_heal),
			"mp_heal": int(mp_heal),
			"buff": buff,
			"cure_status": cure_status,
			"tags": tags,
			"description": str(entry.get("description", "")),
		},
	}


# {
#   責務: [preference_for: 種族IDと食べ物IDから好みランク・回復倍率・メッセージ種別を決定的に求めます]
#   処理: [
#     1: itemsにfood_idが存在するか確認し、未知IDは安全に拒否します
#     2: species_preferencesからランクを取得し、未定義はnormalとして倍率とメッセージ種別を返します
#   ]
#   引数: [
#     catalog: parse_catalogで正規化したカタログ（Dictionary）
#     species_id: 対象モンスターの種族ID（String）
#     food_id: 食べ物ID（String）
#   ]
#   戻り値: [result: ok・food_id・species_id・rank・multiplier・message_type、または失敗理由（Dictionary）]
# }
static func preference_for(catalog: Dictionary, species_id: String, food_id: String) -> Dictionary:
	var items: Variant = catalog.get("items")
	if not items is Dictionary or not items.has(food_id):
		return {"ok": false, "error": "unknown_food", "message": "未知の食べ物です: " + food_id}
	var preferences: Dictionary = catalog.get("species_preferences", {})
	var species_map: Variant = preferences.get(species_id, {})
	var rank := "normal"
	if species_map is Dictionary and species_map.has(food_id):
		var candidate := str(species_map[food_id])
		if candidate in VALID_RANKS:
			rank = candidate
	var multipliers: Dictionary = catalog.get("preference_multipliers", DEFAULT_MULTIPLIERS)
	var multiplier := float(multipliers.get(rank, DEFAULT_MULTIPLIERS.get(rank, 1.0)))
	return {
		"ok": true,
		"food_id": food_id,
		"species_id": species_id,
		"rank": rank,
		"multiplier": multiplier,
		"message_type": rank,
	}


# {
#   責務: [calculate_recovery: 食べ物定義と好み倍率から実際のHP/MP回復量と副効果を計算します]
#   処理: [1: 基礎回復量へ倍率を掛けて四捨五入し、元の回復量が正なら最低1を保証します]
#   引数: [
#     food: 正規化済み食べ物定義（Dictionary）
#     multiplier: 好み倍率（float）
#   ]
#   戻り値: [result: hp_heal・mp_heal・buff・cure_status（Dictionary）]
# }
static func calculate_recovery(food: Dictionary, multiplier: float) -> Dictionary:
	var base_hp := int(food.get("hp_heal", 0))
	var base_mp := int(food.get("mp_heal", 0))
	var hp_heal := 0
	if base_hp > 0:
		hp_heal = maxi(1, int(round(float(base_hp) * multiplier)))
	var mp_heal := 0
	if base_mp > 0:
		mp_heal = maxi(1, int(round(float(base_mp) * multiplier)))
	return {
		"hp_heal": hp_heal,
		"mp_heal": mp_heal,
		"buff": food.get("buff", {}).duplicate(true),
		"cure_status": food.get("cure_status", []).duplicate(),
	}


# {
#   責務: [use_food: 食べ物アイテムを1つ消費し、対象へのHP/MP回復と副効果適用を新しい辞書として返します]
#   処理: [
#     1: 未知ID・所持不足・HP0戦闘不能対象を安全に拒否します
#     2: 種族の食嗜好から倍率とメッセージ種別を求め、HP/MP・状態異常回復・一時強化を適用します
#     3: 元の辞書を書き換えずに新しいinventoryとtargetを返します
#   ]
#   引数: [
#     catalog: parse_catalogで正規化したカタログ（Dictionary）
#     inventory: 現在の所持品辞書（Dictionary）
#     target: 対象モンスター状態辞書（species_id/hp/max_hpと任意のmp/max_mp/statuses/active_buffs）（Dictionary）
#     food_id: 使用する食べ物ID（String）
#   ]
#   戻り値: [result: ok=trueと更新後inventory・target・回復量・好み情報、またはok=falseとerror・message（Dictionary）]
# }
static func use_food(catalog: Dictionary, inventory: Dictionary, target: Dictionary, food_id: String) -> Dictionary:
	var items: Variant = catalog.get("items")
	if not items is Dictionary or not items.has(food_id):
		return {"ok": false, "error": "unknown_food", "message": "未知の食べ物です: " + food_id}
	var owned := int(inventory.get(food_id, 0))
	if owned <= 0:
		return {"ok": false, "error": "insufficient_item", "message": "食べ物を所持していません: " + food_id}
	if not target.has("hp") or not target.has("max_hp"):
		return {"ok": false, "error": "invalid_target", "message": "対象の状態が不正です。"}
	var current_hp := int(target.get("hp", 0))
	var max_hp := int(target.get("max_hp", 0))
	if max_hp <= 0:
		return {"ok": false, "error": "invalid_target", "message": "対象の最大HPが不正です。"}
	if current_hp <= 0:
		return {"ok": false, "error": "target_fainted", "message": "戦闘不能の対象には食べ物を与えられません。"}
	var species_id := str(target.get("species_id", ""))
	var pref := preference_for(catalog, species_id, food_id)
	if not pref["ok"]:
		return pref
	var food: Dictionary = items[food_id]
	var recovery := calculate_recovery(food, float(pref["multiplier"]))
	var next_target := target.duplicate(true)
	var next_hp := mini(max_hp, current_hp + int(recovery["hp_heal"]))
	var hp_gained := next_hp - current_hp
	next_target["hp"] = next_hp
	var mp_gained := 0
	if int(recovery["mp_heal"]) > 0 and next_target.has("mp") and next_target.has("max_mp"):
		var current_mp := int(next_target.get("mp", 0))
		var max_mp := int(next_target.get("max_mp", 0))
		var next_mp := mini(max_mp, current_mp + int(recovery["mp_heal"]))
		mp_gained = next_mp - current_mp
		next_target["mp"] = next_mp
	var cured_statuses: Array[String] = []
	var cure_list: Array = recovery["cure_status"]
	if not cure_list.is_empty() and next_target.get("statuses") is Array:
		var remaining_statuses: Array = []
		for status_item: Variant in next_target["statuses"]:
			var status_name := str(status_item)
			if status_name in cure_list:
				if status_name not in cured_statuses:
					cured_statuses.append(status_name)
			else:
				remaining_statuses.append(status_item)
		next_target["statuses"] = remaining_statuses
	var applied_buff := {}
	var buff: Dictionary = recovery["buff"]
	if not buff.is_empty():
		var active_buffs: Array = []
		if next_target.get("active_buffs") is Array:
			active_buffs = next_target["active_buffs"].duplicate(true)
		active_buffs.append(buff.duplicate(true))
		next_target["active_buffs"] = active_buffs
		applied_buff = buff.duplicate(true)
	var next_inventory := inventory.duplicate(true)
	var remaining := owned - 1
	if remaining > 0:
		next_inventory[food_id] = remaining
	else:
		next_inventory.erase(food_id)
	return {
		"ok": true,
		"food_id": food_id,
		"food_name": str(food["name"]),
		"species_id": species_id,
		"rank": str(pref["rank"]),
		"multiplier": float(pref["multiplier"]),
		"message_type": str(pref["message_type"]),
		"hp_gained": hp_gained,
		"mp_gained": mp_gained,
		"cured_statuses": cured_statuses,
		"applied_buff": applied_buff,
		"inventory": next_inventory,
		"target": next_target,
		"message": _build_message(str(food["name"]), str(pref["message_type"])),
	}


# {
#   責務: [_build_message: 好みランクのメッセージ種別に応じた短い反応文を返します]
#   処理: [1: message_typeに応じて反応文を組み立てます]
#   引数: [
#     food_name: 食べ物の表示名（String）
#     message_type: 好みランクに対応するメッセージ種別（String）
#   ]
#   戻り値: [result: 表示用の反応文（String）]
# }
static func _build_message(food_name: String, message_type: String) -> String:
	match message_type:
		"super_favorite":
			return "%sは大好物以上だ！すごくうれしそうに食べた。" % food_name
		"favorite":
			return "%sはお気に入りのようだ！おいしそうに食べた。" % food_name
		"dislike":
			return "%sは少し苦手なようだ…" % food_name
		_:
			return "%sを食べた。" % food_name


# {
#   責務: [_positive_integer: 値が有限で小数部のない正の整数か確認します]
#   処理: [1: 型・有限性・小数部の有無・符号を確認します]
#   引数: [value: 検証対象の値（Variant）]
#   戻り値: [result: 正の整数ならtrue（bool）]
# }
static func _positive_integer(value: Variant) -> bool:
	return (
		(value is int or value is float)
		and is_finite(float(value))
		and float(value) > 0
		and float(value) == floorf(float(value))
	)


# {
#   責務: [_non_negative_integer: 値が有限で小数部のない0以上の整数か確認します]
#   処理: [1: 型・有限性・小数部の有無・符号を確認します]
#   引数: [value: 検証対象の値（Variant）]
#   戻り値: [result: 0以上の整数ならtrue（bool）]
# }
static func _non_negative_integer(value: Variant) -> bool:
	return (
		(value is int or value is float)
		and is_finite(float(value))
		and float(value) >= 0
		and float(value) == floorf(float(value))
	)


# {
#   責務: [_positive_number: 値が有限な正の数か確認します]
#   処理: [1: 型・有限性・符号を確認します]
#   引数: [value: 検証対象の値（Variant）]
#   戻り値: [result: 正の数ならtrue（bool）]
# }
static func _positive_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) > 0.0
