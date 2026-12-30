# {
#   責務: [hide_in_shell_contract: 完全防御スキル（殻にこもる）の定義とMP・次ターンペナルティを検証し、状態更新なしで予測します]
#   フィールド: [
#     DEFINITION_FIELDS: 定義で許可するフィールド名一覧
#     PENALTY_FIELDS: next_turn_penaltyで許可するステータス倍率キー一覧
#   ]
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const Selection = preload("res://engine/magic_skill_contract.gd")
const DEFINITION_FIELDS := [
	"id",
	"display_name",
	"description",
	"kind",
	"damage_multiplier",
	"full_guard",
	"next_turn_penalty",
	"mp_cost",
]
const PENALTY_FIELDS := ["attack_multiplier", "speed_multiplier"]


# {
#   責務: [prepare: スキル一覧から指定IDの一意な完全防御スキル定義を選んで検証します]
#   処理: [1: 共用の一覧選択へ委譲し、選んだ定義を完全防御規約で検証します]
#   引数: [
#     document: schema_version=1とskills配列を持つ一覧（Variant）
#     skill_id: 選択する文字列ID（Variant）
#   ]
#   戻り値: [result: ok=trueと独立したskill・next_turn_penalty、または理由付き拒否（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	var selected := Selection.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return validate_definition(selected["skill"])


# {
#   責務: [quote: 完全防御スキルのMP消費・倍率・次ターンペナルティを状態更新なしで予測します]
#   処理: [1: 定義と現在MPを検証し、MP不足を拒否して残りのMPとペナルティを返します]
#   引数: [
#     definition: full_guard=trueのdefendスキル定義（Variant）
#     request: current_mpだけを持つ辞書（Variant）
#   ]
#   戻り値: [result: ok=trueと予測結果、または理由付き拒否（Dictionary）]
# }
static func quote(definition: Variant, request: Variant) -> Dictionary:
	var validated := validate_definition(definition)
	if not validated["ok"]:
		return validated
	if not request is Dictionary or request.size() != 1:
		return _reject("invalid_quote_request")
	var raw_mp: Variant = request.get("current_mp")
	var current_mp := Numbers.integer_value(raw_mp)
	if (
		not (raw_mp is int or raw_mp is float)
		or not current_mp["ok"]
		or current_mp["value"] != raw_mp
		or current_mp["value"] < 0
	):
		return _reject("invalid_hide_in_shell_resources")
	var skill: Dictionary = validated["skill"]
	if current_mp["value"] < skill["mp_cost"]:
		return _reject("insufficient_mp")
	return {
		"ok": true,
		"scope": "hide_in_shell_quote",
		"skill_id": skill["id"],
		"damage_multiplier": 0.0,
		"full_guard": true,
		"next_turn_penalty": validated["next_turn_penalty"].duplicate(true),
		"mp_cost": skill["mp_cost"],
		"remaining_mp": current_mp["value"] - skill["mp_cost"],
	}


# {
#   責務: [validate_definition: 完全防御スキルのキー・数値・ペナルティ規約を検証し独立コピーを返します]
#   処理: [
#     1: counter・protect_ally等の未対応キーとdefend以外のkind、非full_guardを拒否します
#     2: 非負のMP消費と0.0のdamage_multiplierを検証します
#     3: next_turn_penaltyの各倍率を0より大きく1以下の有限数値として検証します
#   ]
#   引数: [definition: 完全防御スキルの定義辞書（Variant）]
#   戻り値: [result: ok=trueと正規化したskill・next_turn_penalty、または理由付き拒否（Dictionary）]
# }
static func validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	for field: Variant in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_hide_in_shell_skill")
	if not definition.get("id") is String or definition["id"].is_empty() or definition["id"] in ["attack", "defend"]:
		return _reject("invalid_skill_id")
	if not definition.get("display_name") is String or definition["display_name"].is_empty():
		return _reject("invalid_skill_text")
	if definition.has("description") and not definition["description"] is String:
		return _reject("invalid_skill_text")
	if not definition.get("kind") is String or definition["kind"] != "defend":
		return _reject("unsupported_hide_in_shell_skill")
	if not (definition.get("full_guard") is bool) or not definition["full_guard"]:
		return _reject("unsupported_hide_in_shell_skill")
	var damage_mult := Numbers.float_value(definition.get("damage_multiplier", 0.0))
	if not damage_mult["ok"] or damage_mult["value"] != 0.0:
		return _reject("invalid_hide_in_shell_numbers")
	var cost := Numbers.integer_value(definition.get("mp_cost", 0))
	if not cost["ok"] or cost["value"] < 0:
		return _reject("invalid_hide_in_shell_numbers")
	var penalty := _validate_penalty(definition.get("next_turn_penalty", {}))
	if not penalty["ok"]:
		return penalty
	var skill: Dictionary = definition.duplicate(true)
	(
		skill
		. merge(
			{
				"damage_multiplier": 0.0,
				"full_guard": true,
				"next_turn_penalty": penalty["penalty"].duplicate(true),
				"mp_cost": cost["value"],
			},
			true
		)
	)
	return {"ok": true, "skill": skill, "next_turn_penalty": penalty["penalty"].duplicate(true)}


# {
#   責務: [_validate_penalty: 次ターンペナルティの許可キーと倍率範囲（0<値<=1）を検証します]
#   処理: [1: 辞書形式と各許可キーの有限な負でない倍率を確認します]
#   引数: [raw_penalty: next_turn_penalty定義（Variant）]
#   戻り値: [result: ok=trueとpenalty辞書、または理由付き拒否（Dictionary）]
# }
static func _validate_penalty(raw_penalty: Variant) -> Dictionary:
	if not raw_penalty is Dictionary:
		return _reject("invalid_next_turn_penalty")
	var normalized := {}
	for key: Variant in raw_penalty:
		if not (key is String) or key not in PENALTY_FIELDS:
			return _reject("unsupported_next_turn_penalty_stat")
		var val := Numbers.float_value(raw_penalty[key])
		if not val["ok"] or val["value"] <= 0.0 or val["value"] > 1.0:
			return _reject("invalid_next_turn_penalty_value")
		normalized[key] = val["value"]
	return {"ok": true, "penalty": normalized}


# {
#   責務: [_reject: 検証失敗を理由付きの拒否辞書として返します]
#   処理: [1: ok=falseと拒否理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
