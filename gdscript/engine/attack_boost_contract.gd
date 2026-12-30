# {
#   責務: [attack_boost_contract: 攻撃力強化の特技の定義とMPを検査します。状態の変更・対象の選択・乱数は持ちません]
#   フィールド: [DEFINITION_FIELDS: 定義に許すキー。durationと速度倍率は含めず、受け付けません]
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const Selection = preload("res://engine/magic_skill_contract.gd")
const DEFINITION_FIELDS := ["id", "display_name", "description", "kind", "attack_multiplier", "duration_mode", "mp_cost", "target"]


# {
#   責務: [prepare: スキル一覧から指定IDの一意な攻撃力強化の定義を選んで検証します]
#   処理: [1: 共用の一覧選択へ委譲し、選んだ定義を攻撃力強化の検証へ渡します]
#   引数: [
#     document: schema_version=1とskills配列を持つ一覧（Variant）
#     skill_id: 選択する文字列ID（Variant）
#   ]
#   戻り値: [result: 独立したskillとtarget_policy、または理由付き拒否（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	var selected := Selection.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return validate_definition(selected["skill"])


# {
#   責務: [quote_buff: 攻撃力強化の倍率・対象方針・消費後MPを予測します]
#   処理: [1: 定義と現在MPを検証し、MP不足を拒否して残りのMPを返します]
#   引数: [
#     definition: kind=buffと正のattack_multiplier・mp_costを持つ定義（Variant）
#     request: current_mpだけを持つ辞書（Variant）
#   ]
#   戻り値: [result: 倍率・target_policy・mp_cost・remaining_mp、または理由付き拒否（Dictionary）]
# }
static func quote_buff(definition: Variant, request: Variant) -> Dictionary:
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
		return _reject("invalid_attack_boost_resources")
	var skill: Dictionary = validated["skill"]
	if current_mp["value"] < skill["mp_cost"]:
		return _reject("insufficient_mp")
	return {
		"ok": true,
		"scope": "attack_boost_quote",
		"skill_id": skill["id"],
		"multiplier": skill["attack_multiplier"],
		"duration_mode": skill.get("duration_mode", ""),
		"target_policy": validated["target_policy"],
		"mp_cost": skill["mp_cost"],
		"remaining_mp": current_mp["value"] - skill["mp_cost"]
	}


# {
#   責務: [validate_definition: 攻撃力だけを強化するMP付き定義を検証して数値を正規化します]
#   処理: [
#     1: 未対応のキー（duration・speed_multiplierを含む）・区分・文字列・対象を拒否します
#     2: 正の倍率と正の整数MPを確認し、原本から独立した定義を返します
#   ]
#   引数: [definition: 攻撃力強化の定義（Variant）]
#   戻り値: [result: 正規化したskillとtarget_policy、または理由付き拒否（Dictionary）]
# }
static func validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	for field in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_attack_boost_skill")
	if not definition.get("id") is String or definition["id"].is_empty() or definition["id"] in ["attack", "defend"]:
		return _reject("invalid_skill_id")
	if not definition.get("display_name") is String or definition["display_name"].is_empty():
		return _reject("invalid_skill_text")
	if definition.has("description") and not definition["description"] is String:
		return _reject("invalid_skill_text")
	if not definition.get("kind") is String or definition["kind"] != "buff":
		return _reject("unsupported_attack_boost_skill")
	if definition.has("target") and (not definition["target"] is String or definition["target"] != "self"):
		return _reject("unsupported_attack_boost_target")
	if (
		definition.has("duration_mode")
		and (not definition["duration_mode"] is String or definition["duration_mode"] != "next_turn")
	):
		return _reject("unsupported_attack_boost_duration_mode")
	var multiplier := Numbers.float_value(definition.get("attack_multiplier"))
	var cost := Numbers.integer_value(definition.get("mp_cost"))
	if not multiplier["ok"] or multiplier["value"] <= 0 or not cost["ok"] or cost["value"] <= 0:
		return _reject("invalid_attack_boost_numbers")
	var skill: Dictionary = definition.duplicate(true)
	skill.merge({"attack_multiplier": multiplier["value"], "mp_cost": cost["value"]}, true)
	return {"ok": true, "skill": skill, "target_policy": "self" if definition.has("target") else "lowest_attack_multiplier"}


# {
#   責務: [_reject: 攻撃力強化の検査の失敗を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
