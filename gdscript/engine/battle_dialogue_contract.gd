# {
#   責務: [battle_dialogue_contract: 種族データ等の戦闘セリフ条件契約の検証とGUI非依存の評価を行う]
#   フィールド: [
#     STRING_CONDITION_KEYS: 文字列一致で判定する条件キー一覧
#     NUMERIC_CONDITION_KEYS: 数値閾値で判定する条件キー一覧
#     CONDITION_KEYS: サポートする全条件キー一覧
#   ]
# }
extends RefCounted

const STRING_CONDITION_KEYS := ["event", "skill_id", "element", "species_id"]
const NUMERIC_CONDITION_KEYS := ["min_damage", "max_damage", "min_damage_ratio", "max_hp_ratio"]
const CONDITION_KEYS := [
	"event",
	"skill_id",
	"element",
	"species_id",
	"min_damage",
	"max_damage",
	"min_damage_ratio",
	"max_hp_ratio",
]


# {
#   責務: [_is_finite_number: 値が有限のintまたはfloatかを判定する]
#   処理: [1: int/float型かつis_finiteであるかを確認する]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 有限数値ならtrue（bool）]
# }
static func _is_finite_number(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	return is_finite(float(value))


# {
#   責務: [_normalize_text: 文字列を前後空白除去して正規化する]
#   処理: [1: String型ならstrip_edgesした値を返し、それ以外は空文字を返す]
#   引数: [value: 対象の値（Variant）]
#   戻り値: [result: 正規化した文字列（String）]
# }
static func _normalize_text(value: Variant) -> String:
	if not value is String:
		return ""
	return value.strip_edges()


# {
#   責務: [_priority_value: エントリの優先度値を有限数値として取得する]
#   処理: [1: priorityが有限数値ならfloat化し、それ以外は0.0を返す]
#   引数: [entry: セリフエントリ辞書（Dictionary）]
#   戻り値: [result: 優先度値（float）]
# }
static func _priority_value(entry: Dictionary) -> float:
	if entry.has("priority") and _is_finite_number(entry["priority"]):
		return float(entry["priority"])
	return 0.0


# {
#   責務: [extract_conditions: セリフエントリから有効な条件キー辞書を抽出する]
#   処理: [
#     1: エントリ直下の条件キーを収集する
#     2: when辞書が存在する場合はwhen内の条件キーで上書き統合する
#   ]
#   引数: [entry: セリフエントリ辞書（Dictionary）]
#   戻り値: [result: 抽出された条件辞書（Dictionary）]
# }
static func extract_conditions(entry: Dictionary) -> Dictionary:
	var conditions: Dictionary = {}
	for key: String in CONDITION_KEYS:
		if entry.has(key) and entry[key] != null:
			conditions[key] = entry[key]
	if entry.has("when") and entry["when"] is Dictionary:
		var when: Dictionary = entry["when"]
		for key: String in CONDITION_KEYS:
			if when.has(key) and when[key] != null:
				conditions[key] = when[key]
	return conditions


# {
#   責務: [matches_condition: 単一のセリフエントリがbattle eventに一致するか判定する]
#   処理: [
#     1: textが空または非文字列なら不一致とする
#     2: 文字列条件キー（event/skill_id/element/species_id）の完全一致を確認する
#     3: 数値条件キー（min_damage/max_damage/min_damage_ratio/max_hp_ratio）の閾値一致を確認する
#   ]
#   引数: [
#     entry: セリフエントリ辞書（Variant）
#     event: 判定対象のbattle event辞書（Variant）
#   ]
#   戻り値: [result: 全条件に一致したらtrue（bool）]
# }
static func matches_condition(entry: Variant, event: Variant) -> bool:
	if not entry is Dictionary or not event is Dictionary:
		return false
	var entry_dict: Dictionary = entry
	var event_dict: Dictionary = event
	if _normalize_text(entry_dict.get("text", "")).is_empty():
		return false

	var conditions := extract_conditions(entry_dict)

	# 文字列一致条件（指定されたものだけAND判定）
	for key: String in STRING_CONDITION_KEYS:
		if not conditions.has(key):
			continue
		var expected := _normalize_text(conditions[key])
		if expected.is_empty():
			return false
		var actual := _normalize_text(event_dict.get(key, ""))
		if actual != expected:
			return false

	# 数値閾値条件（境界値を含むAND判定）
	var numeric_checks := [
		["min_damage", "damage", "min"],
		["max_damage", "damage", "max"],
		["min_damage_ratio", "damage_ratio", "min"],
		["max_hp_ratio", "actor_hp_ratio", "max"],
	]
	for check: Array in numeric_checks:
		var cond_key: String = check[0]
		var event_key: String = check[1]
		var mode: String = check[2]
		if not conditions.has(cond_key):
			continue
		var threshold: Variant = conditions[cond_key]
		var actual_num: Variant = event_dict.get(event_key, null)
		if not _is_finite_number(threshold) or not _is_finite_number(actual_num):
			return false
		if mode == "min" and float(actual_num) < float(threshold):
			return false
		if mode == "max" and float(actual_num) > float(threshold):
			return false

	return true


# {
#   責務: [evaluate_battle_dialogues: 種族データのbattle_dialoguesからeventに一致する候補一覧を返す]
#   処理: [
#     1: battle_dialoguesが未設定または配列以外なら空配列を返す
#     2: 条件に一致したエントリを複製して収集する
#     3: priority降順の安定挿入ソートで並べて返す
#   ]
#   引数: [
#     species_data: 種族定義辞書またはnull（Variant）
#     event: battle event辞書（Dictionary）
#   ]
#   戻り値: [result: 一致したセリフ候補配列（Array）]
# }
static func evaluate_battle_dialogues(species_data: Variant, event: Dictionary) -> Array:
	if not species_data is Dictionary:
		return []
	var data_dict: Dictionary = species_data
	if not data_dict.has("battle_dialogues") or not data_dict["battle_dialogues"] is Array:
		return []
	var matched: Array = []
	var definitions: Array = data_dict["battle_dialogues"]
	for entry: Variant in definitions:
		if entry is Dictionary and matches_condition(entry, event):
			matched.append(entry.duplicate(true))
	# priority降順の安定挿入ソート（同値では元の定義順を保持）
	for i in range(1, matched.size()):
		var item: Dictionary = matched[i]
		var item_priority := _priority_value(item)
		var j := i - 1
		while j >= 0 and _priority_value(matched[j]) < item_priority:
			matched[j + 1] = matched[j]
			j -= 1
		matched[j + 1] = item
	return matched


# {
#   責務: [select_battle_dialogue: 条件一致候補から先頭のセリフ1件を返す]
#   処理: [1: evaluate_battle_dialoguesの先頭要素を返し、候補がなければnullを返す]
#   引数: [
#     species_data: 種族定義辞書またはnull（Variant）
#     event: battle event辞書（Dictionary）
#   ]
#   戻り値: [result: 先頭の一致エントリ辞書またはnull（Variant）]
# }
static func select_battle_dialogue(species_data: Variant, event: Dictionary) -> Variant:
	var candidates := evaluate_battle_dialogues(species_data, event)
	if candidates.is_empty():
		return null
	return candidates[0]


# {
#   責務: [validate_battle_dialogues_data: battle_dialogues定義の型と必須キーを検証する]
#   処理: [
#     1: nullは未設定として問題なしとする
#     2: 配列型・各要素の辞書型・text必須・when辞書型・条件キーの型を検査する
#   ]
#   引数: [value: species.jsonのbattle_dialogues値（Variant）]
#   戻り値: [result: 問題コードと説明の一覧（Array）]
# }
static func validate_battle_dialogues_data(value: Variant) -> Array:
	if value == null:
		return []
	if not value is Array:
		return [{"code": "species.battle_dialogues_invalid", "message": "battle_dialogues は配列にしてください。"}]
	var issues: Array = []
	var entries: Array = value
	for index in range(entries.size()):
		var entry: Variant = entries[index]
		if not entry is Dictionary:
			issues.append(
				{"code": "species.battle_dialogue_entry_invalid", "message": "battle_dialogues[%d] はオブジェクトにしてください。" % index}
			)
			continue
		var entry_dict: Dictionary = entry
		if _normalize_text(entry_dict.get("text", "")).is_empty():
			issues.append(
				{
					"code": "species.battle_dialogue_text_invalid",
					"message": "battle_dialogues[%d] の text は空でない文字列にしてください。" % index
				}
			)
		if entry_dict.has("when") and entry_dict["when"] != null and not entry_dict["when"] is Dictionary:
			issues.append(
				{
					"code": "species.battle_dialogue_when_invalid",
					"message": "battle_dialogues[%d] の when はオブジェクトにしてください。" % index
				}
			)
		if entry_dict.has("priority") and entry_dict["priority"] != null and not _is_finite_number(entry_dict["priority"]):
			issues.append(
				{
					"code": "species.battle_dialogue_priority_invalid",
					"message": "battle_dialogues[%d] の priority は数値にしてください。" % index
				}
			)
		var conditions := extract_conditions(entry_dict)
		for key: String in STRING_CONDITION_KEYS:
			if conditions.has(key) and _normalize_text(conditions[key]).is_empty():
				issues.append(
					{
						"code": "species.battle_dialogue_condition_invalid",
						"message": "battle_dialogues[%d] の %s は空でない文字列にしてください。" % [index, key]
					}
				)
		for key: String in NUMERIC_CONDITION_KEYS:
			if conditions.has(key) and not _is_finite_number(conditions[key]):
				issues.append(
					{
						"code": "species.battle_dialogue_condition_invalid",
						"message": "battle_dialogues[%d] の %s は有限の数値にしてください。" % [index, key]
					}
				)
	return issues
