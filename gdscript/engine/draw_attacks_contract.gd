# {
#   責務: [draw_attacks_contract: 相手の単体攻撃を引きつける防御特技の定義とMPを検証します。状態変更・I/O・乱数は持ちません]
#   フィールド: [DEFINITION_FIELDS: 定義に許可するキー]
# }
extends RefCounted

const Numbers = preload("res://engine/attack_numbers.gd")
const StatNumbers = preload("res://engine/stat_numbers.gd")
const Selection = preload("res://engine/magic_skill_contract.gd")
const DEFINITION_FIELDS := [
	"id",
	"display_name",
	"description",
	"kind",
	"damage_multiplier",
	"draw_attacks",
	"mp_cost",
]


# {
#   責務: [prepare: スキル一覧から指定IDの一意な標的集中スキル定義を選んで検証します]
#   処理: [1: 共用の一覧選択へ委譲し、選んだ定義を検証へ渡します]
#   引数: [
#     document: schema_version=1とskills配列を持つ一覧（Variant）
#     skill_id: 選択する文字列ID（Variant）
#   ]
#   戻り値: [result: 正規化したskillとguard倍率、または理由付き拒否（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	var selected := Selection.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return validate_definition(selected["skill"])


# {
#   責務: [validate_definition: draw_attacksが真の防御スキル定義を検証して正規化します]
#   処理: [
#     1: 未対応のキー・区分・文字列・draw_attacks!=trueを拒否します
#     2: 非負整数MPと有限の正のdamage_multiplier（省略時は1.0）を確認します
#   ]
#   引数: [definition: スキル定義辞書（Variant）]
#   戻り値: [result: ok=true/skill/guard、または理由付き拒否（Dictionary）]
# }
static func validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	for field: Variant in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_draw_attacks_skill")
	if not definition.get("id") is String or definition["id"].is_empty() or definition["id"] in ["attack", "defend"]:
		return _reject("invalid_skill_id")
	if not definition.get("display_name") is String or definition["display_name"].is_empty():
		return _reject("invalid_skill_text")
	if definition.has("description") and not definition["description"] is String:
		return _reject("invalid_skill_text")
	if not definition.get("kind") is String or definition["kind"] != "defend":
		return _reject("unsupported_draw_attacks_skill")
	if not definition.get("draw_attacks") is bool or not definition["draw_attacks"]:
		return _reject("unsupported_draw_attacks_skill")
	var cost := StatNumbers.integer_value(definition.get("mp_cost", 0))
	if not cost["ok"] or cost["value"] < 0:
		return _reject("invalid_draw_attacks_numbers")
	var guard_result: Dictionary
	if definition.has("damage_multiplier"):
		guard_result = Numbers.defend_multiplier(definition)
	else:
		guard_result = {"ok": true, "guard": 1.0}
	if not guard_result["ok"]:
		return guard_result
	var skill: Dictionary = definition.duplicate(true)
	skill["mp_cost"] = cost["value"]
	skill["damage_multiplier"] = guard_result["guard"]
	return {"ok": true, "skill": skill, "guard": guard_result["guard"]}


# {
#   責務: [_reject: 検査の失敗を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
