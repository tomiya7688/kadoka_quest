# {
#   責務: [breath_skill_contract: 敵全体を対象とするブレス系スキルの定義を検証し、対象ごとのHP変化とMP消費を状態更新なしで予測します]
#   フィールド: [
#     DEFINITION_FIELDS: ブレス系スキル定義で許可するフィールド名一覧
#     QUOTE_FIELDS: ダメージ予測要求で許可するフィールド名一覧
#     MULTI_TARGET_MARKERS: 敵全体対象として扱うtarget指定値一覧
#   ]
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const MagicNumbers = preload("res://engine/magic_numbers.gd")
const MagicContract = preload("res://engine/magic_skill_contract.gd")
const DEFINITION_FIELDS := ["id", "display_name", "description", "kind", "target", "power", "element", "mp_cost"]
const QUOTE_FIELDS := [
	"magic", "target_hp", "target_max_hp", "current_mp", "target_resistances", "guard", "variance", "fixed_bonus_damage"
]
const MULTI_TARGET_MARKERS := ["all", "all_enemies", "all_foes", "enemies", "foes"]


# {
#   責務: [prepare: スキル一覧から指定IDの一意なブレス系スキル定義を検証して返します]
#   処理: [
#     1: 一覧の形式とIDをmagic_skill_contract.gdの選択処理で確認します
#     2: kind=breathおよび敵全体対象などのブレス定義規約を検証します
#   ]
#   引数: [
#     document: schema_version=1とskills配列を持つスキル一覧（Variant）
#     skill_id: 一覧から選択するスキルID（Variant）
#   ]
#   戻り値: [result: ok=trueと独立したskill辞書、またはok=falseと拒否理由reason（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	# 一覧からの一意選択は共用し、呪文（magic）と別系統のkind=breathだけを許可する。
	var selected := MagicContract.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return _validate_definition(selected["skill"])


# {
#   責務: [quote_damage: ブレス系スキルの対象1体に対するHP変化と支払い後MPを、入力資源を変更せず予測します]
#   処理: [
#     1: ブレス定義と予測要求の形式を検証します
#     2: MP不足を拒否し、属性耐性を参照する数値計算へ委譲します
#     3: kind=breathと対象種別を明示した予測結果を返します
#   ]
#   引数: [
#     definition: kind=breathかつ敵全体対象を持つスキル定義（Variant）
#     request: 魔力・対象HP・最大HP・現在MP・耐性辞書・揺らぎを持つ予測要求（Variant）
#   ]
#   戻り値: [result: ok=trueとHP/MP予測、またはok=falseとreason。資源更新は行いません（Dictionary）]
# }
static func quote_damage(definition: Variant, request: Variant) -> Dictionary:
	var validated := _validate_definition(definition)
	if not validated["ok"]:
		return validated
	var checked := _validate_quote(request)
	if not checked["ok"]:
		return checked
	var skill: Dictionary = validated["skill"]
	if checked["current_mp"] < skill["mp_cost"]:
		return _reject("insufficient_mp")
	# 属性耐性（weak/normal/strong/immune/absorb）と防御無視の計算をmagic_numbers.gdと共用する。
	var numbers := {
		"magic": request.get("magic"),
		"target_hp": request.get("target_hp"),
		"target_max_hp": request.get("target_max_hp"),
		"target_resistances": request.get("target_resistances", {}),
		"guard": request.get("guard", 1.0),
		"variance": request.get("variance"),
		"fixed_bonus_damage": request.get("fixed_bonus_damage", 0),
		"power": skill["power"],
		"element": skill["element"],
	}
	var result := MagicNumbers.predict(numbers)
	if not result["ok"]:
		return result
	(
		result
		. merge(
			{
				"scope": "breath_skill_quote",
				"skill_id": skill["id"],
				"kind": "breath",
				"target": skill["target"],
				"mp_cost": skill["mp_cost"],
				"remaining_mp": checked["current_mp"] - skill["mp_cost"],
			},
			true
		)
	)
	return result


# {
#   責務: [_validate_definition: ブレス系スキルの対応フィールド・対象指定・数値を検証し独立コピーを返します]
#   処理: [
#     1: 未対応フィールド・kind=breath以外・非複数対象を拒否します
#     2: MP消費・威力・属性文字列を検証して既定値を設定します
#   ]
#   引数: [definition: 選択または直接指定したスキル定義（Variant）]
#   戻り値: [result: 検証済みskill、または理由付き拒否（Dictionary）]
# }
static func _validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	for field: Variant in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_breath_skill")
	if not definition.get("id") is String or definition["id"].is_empty() or definition["id"] in ["attack", "defend"]:
		return _reject("invalid_skill_id")
	if not definition.get("kind") is String or definition["kind"] != "breath":
		return _reject("unsupported_breath_skill")
	if not definition.get("display_name") is String or definition["display_name"].is_empty():
		return _reject("invalid_skill_text")
	if definition.has("description") and not definition["description"] is String:
		return _reject("invalid_skill_text")
	var target: Variant = definition.get("target")
	if not target is String or target not in MULTI_TARGET_MARKERS:
		return _reject("unsupported_breath_target")
	var element: Variant = definition.get("element", "physical")
	if not element is String or element.is_empty():
		return _reject("invalid_skill_element")
	var cost := Numbers.integer_value(definition.get("mp_cost"))
	var power := Numbers.float_value(definition.get("power", 1.0))
	if not cost["ok"] or cost["value"] <= 0 or not power["ok"]:
		return _reject("invalid_breath_skill_numbers")
	var skill: Dictionary = definition.duplicate(true)
	skill.merge({"mp_cost": cost["value"], "power": power["value"], "element": element, "target": target}, true)
	return {"ok": true, "skill": skill}


# {
#   責務: [_validate_quote: 未対応の要求キーと不正な現在MPを拒否します]
#   処理: [
#     1: 数値要求の許可キーを確認します
#     2: 現在MPが非負の正規整数か検証します
#   ]
#   引数: [request: ブレス系スキルの数値予測要求（Variant）]
#   戻り値: [result: 検証済みcurrent_mp、または理由付き拒否（Dictionary）]
# }
static func _validate_quote(request: Variant) -> Dictionary:
	if not request is Dictionary:
		return _reject("invalid_quote_request")
	for field: Variant in request:
		if field not in QUOTE_FIELDS:
			return _reject("unsupported_quote_field")
	var mp: Variant = request.get("current_mp")
	var checked := Numbers.integer_value(mp)
	if not (mp is int or mp is float) or not checked["ok"] or checked["value"] < 0 or checked["value"] != mp:
		return _reject("invalid_current_mp")
	return {"ok": true, "current_mp": checked["value"]}


# {
#   責務: [_reject: 検証失敗を理由付きの拒否辞書として返します]
#   処理: [1: ok=falseと拒否理由を返します]
#   引数: [reason: 失敗理由（String）]
#   戻り値: [result: ok=falseとreasonを持つ辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
