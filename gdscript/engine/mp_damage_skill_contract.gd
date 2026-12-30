# {
#   責務: [mp_damage_skill_contract: HPダメージやMP吸収を伴わない単体MP妨害スキルの定義とMP減少量を、入力を変更せず予測します]
#   フィールド: [DEFINITION_FIELDS: 定義に許すキー]
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const MagicContract = preload("res://engine/magic_skill_contract.gd")
const DEFINITION_FIELDS := [
	"id",
	"display_name",
	"description",
	"kind",
	"mp_power",
	"element",
	"mp_cost",
]


# {
#   責務: [prepare: 一覧から指定IDの一意なMP妨害スキルを選び、定義と数値を検証します]
#   処理: [
#     1: 共用の一覧選択でIDの欠落・重複を拒否します
#     2: MP妨害定義を検証して原本と独立した定義を返します
#   ]
#   引数: [
#     document: schema_version=1とskills配列を持つスキル一覧（Variant）
#     skill_id: 使用する空でない文字列ID（Variant）
#   ]
#   戻り値: [result: ok=trueと独立したskill、または理由付き拒否（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	var selected := MagicContract.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return _validate_definition(selected["skill"])


# {
#   責務: [quote_mp_damage: 単体MP妨害の対象MP減少量と術者の支払い後MPを、入力資源を変更せず予測します]
#   処理: [
#     1: 定義と両者のMP資源・魔力を検証します
#     2: MP不足を拒否し、耐性に応じてMP減少上限を求めます
#     3: 対象MPを0未満にせず、術者の支払い後MPと減少量を返します
#   ]
#   引数: [
#     definition: kind=mp_damageとmp_power・mp_costを持つ単体スキル定義（Variant）
#     request: magic・current_mp・target_mp・任意のtarget_resistancesを持つ辞書（Variant）
#   ]
#   戻り値: [result: ok=trueとMP予測、または理由付き拒否。実資源は変更しません（Dictionary）]
# }
static func quote_mp_damage(definition: Variant, request: Variant) -> Dictionary:
	var validated := _validate_definition(definition)
	if not validated["ok"]:
		return validated
	var checked := _validate_request(request)
	if not checked["ok"]:
		return checked
	var skill: Dictionary = validated["skill"]
	if checked["current_mp"] < skill["mp_cost"]:
		return _reject("insufficient_mp")
	var element: String = skill["element"]
	var resistances: Dictionary = checked["target_resistances"]
	var resistance_kind := str(resistances.get(element, "normal"))
	var blocked := resistance_kind in ["immune", "absorb"]
	var limit := 0
	if not blocked:
		var amount := Numbers.integer_value(checked["magic"] * skill["mp_power"])
		if not amount["ok"]:
			return _reject("invalid_mp_damage_numbers")
		limit = maxi(1, amount["value"])
	var mp_loss: int = mini(checked["target_mp"], limit)
	return {
		"ok": true,
		"scope": "mp_damage_skill_quote",
		"skill_id": skill["id"],
		"element": element,
		"resistance_kind": resistance_kind,
		"mp_damage_blocked": blocked,
		"mp_power": skill["mp_power"],
		"mp_damage_limit": limit,
		"mp_loss": mp_loss,
		"remaining_target_mp": checked["target_mp"] - mp_loss,
		"mp_cost": skill["mp_cost"],
		"remaining_mp": checked["current_mp"] - skill["mp_cost"],
	}


# {
#   責務: [_validate_definition: kind=mp_damageの定義のキー・MP消費・mp_power・属性を検証します]
#   処理: [
#     1: 未知キーやkind不一致を拒否します
#     2: 非負整数mp_costと正の有限mp_power・空でないelementを検証します
#     3: 正規化した独立コピーを返します
#   ]
#   引数: [definition: 選択または直接指定したMP妨害スキル定義（Variant）]
#   戻り値: [result: 検証済みskill、または理由付き拒否（Dictionary）]
# }
static func _validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	if not definition.get("kind") is String or definition["kind"] != "mp_damage":
		return _reject("unsupported_mp_damage_skill")
	for field: Variant in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_skill_definition")
	var raw_id: Variant = definition.get("id")
	if not raw_id is String or raw_id.is_empty():
		return _reject("invalid_skill_id")
	var raw_cost: Variant = definition.get("mp_cost")
	var cost := Numbers.integer_value(raw_cost)
	if (
		not (raw_cost is int or raw_cost is float)
		or not cost["ok"]
		or cost["value"] != raw_cost
		or cost["value"] < 0
	):
		return _reject("invalid_mp_damage_cost")
	var power := Numbers.float_value(definition.get("mp_power", 0.08))
	if not power["ok"] or power["value"] <= 0.0:
		return _reject("invalid_mp_damage_power")
	var element: Variant = definition.get("element", "mental")
	if not element is String or element.is_empty():
		return _reject("invalid_mp_damage_element")
	var skill: Dictionary = definition.duplicate(true)
	skill["mp_cost"] = cost["value"]
	skill["mp_power"] = power["value"]
	skill["element"] = element
	return {"ok": true, "skill": skill}


# {
#   責務: [_validate_request: 予測要求のmagic・current_mp・target_mp・耐性辞書を検証します]
#   処理: [
#     1: magicとcurrent_mpとtarget_mpが非負の正規整数であることを確認します
#     2: target_resistancesが辞書または未指定であることを確認します
#   ]
#   引数: [request: MP妨害予測の要求辞書（Variant）]
#   戻り値: [result: 正規化した数値と耐性辞書、または理由付き拒否（Dictionary）]
# }
static func _validate_request(request: Variant) -> Dictionary:
	if not request is Dictionary:
		return _reject("invalid_quote_request")
	var result := {"ok": true}
	for field in ["magic", "current_mp", "target_mp"]:
		var value: Variant = request.get(field)
		var checked := Numbers.integer_value(value)
		if (
			not (value is int or value is float)
			or not checked["ok"]
			or checked["value"] != value
			or checked["value"] < 0
		):
			return _reject("invalid_mp_damage_resources")
		result[field] = checked["value"]
	var raw_resistances: Variant = request.get("target_resistances", {})
	if not raw_resistances is Dictionary:
		return _reject("invalid_mp_damage_resistances")
	result["target_resistances"] = raw_resistances
	return result


# {
#   責務: [_reject: MP妨害定義・資源の失敗を理由付き辞書へ変換します]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
