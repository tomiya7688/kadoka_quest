# {
#   責務: [status_skill_contract: ダメージを与えず状態だけを付ける特技の定義とMPを検査します。状態の変更・対象の選択・乱数は持ちません]
#   フィールド: [DEFINITION_FIELDS: 定義に許すキー]
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const Selection = preload("res://engine/magic_skill_contract.gd")
const Status = preload("res://engine/status_apply_contract.gd")
const DEFINITION_FIELDS := ["id", "display_name", "description", "kind", "target", "mp_cost", "status_effect"]
const TARGET_MODES := ["enemy", "all"]


# {
#   責務: [prepare: スキル一覧から指定IDの一意な状態付与の定義を選んで検証します]
#   処理: [1: 共用の一覧選択へ委譲し、選んだ定義を状態付与の検証へ渡します]
#   引数: [
#     document: schema_version=1とskills配列を持つ一覧（Variant）
#     skill_id: 選択する文字列ID（Variant）
#   ]
#   戻り値: [result: 独立したskill、または理由付き拒否（Dictionary）]
# }
static func prepare(document: Variant, skill_id: Variant) -> Dictionary:
	var selected := Selection.select_definition(document, skill_id)
	if not selected["ok"]:
		return selected
	return validate_definition(selected["skill"])


# {
#   責務: [validate_definition: kind=statusの定義のキー・target・MP・付与する状態を検証します]
#   処理: [
#     1: 未知のキー、kind違い、未対応target、非負整数でないMPを拒否します
#     2: status_effectは付与の共用契約で検査し、IDのない状態を拒否します
#   ]
#   引数: [definition: id・kind・mp_cost・status_effect・任意のtargetを持つ定義（Variant）]
#   戻り値: [result: mp_costを整数にした独立skill、または理由付き拒否（Dictionary）]
# }
static func validate_definition(definition: Variant) -> Dictionary:
	if not definition is Dictionary:
		return _reject("invalid_skill_definition")
	if not definition.get("kind") is String or definition["kind"] != "status":
		return _reject("unsupported_skill_kind")
	for field in definition:
		if field not in DEFINITION_FIELDS:
			return _reject("unsupported_skill_definition")
	if definition.has("target"):
		var raw_target: Variant = definition["target"]
		if not raw_target is String or raw_target not in TARGET_MODES:
			return _reject("unsupported_skill_definition")
	var raw_cost: Variant = definition.get("mp_cost")
	var cost := Numbers.integer_value(raw_cost)
	if not (raw_cost is int or raw_cost is float) or not cost["ok"] or cost["value"] != raw_cost or cost["value"] < 0:
		return _reject("invalid_status_skill_cost")
	var checked := Status.prepare_application({"effect": definition.get("status_effect"), "status_effects": []})
	if not checked["ok"]:
		return checked
	if checked["status_id"].is_empty():
		return _reject("invalid_status_definition")
	var skill: Dictionary = definition.duplicate(true)
	skill["mp_cost"] = cost["value"]
	return {"ok": true, "skill": skill}


# {
#   責務: [_reject: 状態付与の定義の失敗を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
