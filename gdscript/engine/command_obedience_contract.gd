# {
#   責務: [command_obedience_contract: 個別命令の受諾・拒否・実行不能フォールバックと主人公100%従属を純粋契約として判定します]
#   フィールド: []
# }
class_name CommandObedienceContract
extends RefCounted

const SkillChoice = preload("res://engine/skill_choice_contract.gd")
const DEFAULT_COMMAND_OBEDIENCE := 0.75
const HERO_SPECIES_ID := "hero"


# {
#   責務: [clamp_command_obedience: 命令従属度を0.0〜1.0へ正規化し、欠損や不正値は既定値へ戻します]
#   処理: [
#     1: null・真偽値・非数値・非有限値を既定値へ戻します
#     2: 有限な数値を0.0〜1.0へ丸めて返します
#   ]
#   引数: [
#     value: 正規化対象の命令従属度（Variant）
#     default_value: 欠損・不正値時に使う既定値（float）
#   ]
#   戻り値: [result: 0.0〜1.0に収めた命令従属度（float）]
# }
static func clamp_command_obedience(value: Variant, default_value: float = DEFAULT_COMMAND_OBEDIENCE) -> float:
	if value == null or value is bool:
		return default_value
	var parsed := 0.0
	if value is int or value is float:
		parsed = float(value)
	elif value is String and value.is_valid_float():
		parsed = float(value)
	else:
		return default_value
	if not is_finite(parsed):
		return default_value
	return clampf(parsed, 0.0, 1.0)


# {
#   責務: [command_obedience: 個体AI辞書から命令従属度を読み取り、未設定時は既定値0.75を返します]
#   処理: [1: 辞書でなければ既定値を返し、辞書ならcommand_obedienceを0.0〜1.0へ正規化して返します]
#   引数: [ai: 個体AI辞書またはその他（Variant）]
#   戻り値: [result: 正規化済みの命令従属度（float）]
# }
static func command_obedience(ai: Variant) -> float:
	if not ai is Dictionary:
		return DEFAULT_COMMAND_OBEDIENCE
	return clamp_command_obedience(ai.get("command_obedience"), DEFAULT_COMMAND_OBEDIENCE)


# {
#   責務: [resolve: 個別命令計画・個体AI・実行可能スキル・事前乱数列から最終行動と優先対象・ログ分類を決めます]
#   処理: [
#     1: 現在MPと物理封印から実行可能スキル一覧を絞り込みます
#     2: 味方へのcommanded計画は実行可否を検証し、不可なら自律AIへフォールバックします
#     3: 主人公は乱数なしで100%受諾し、主人公以外の仲間はcommand_obedienceで抽選し、拒否時は対象を破棄して自律AIを選びます
#     4: auto・敵・計画なし時は従来通り自律AIで行動を選びます
#   ]
#   引数: [request: actor・ai・skills・command_plan・valid_target_ids・situationを含む要求辞書（Dictionary）]
#   戻り値: [result: ok・decision・log_category・log_message・skill_id・target_id・obedience_rolled・obedience、または拒否理由（Dictionary）]
# }
static func resolve(request: Dictionary) -> Dictionary:
	var actor: Dictionary = request.get("actor", {}) if request.get("actor") is Dictionary else {}
	var ai: Dictionary = request.get("ai", {}) if request.get("ai") is Dictionary else {}
	var skills: Array = request.get("skills", []) if request.get("skills") is Array else []
	var situation: Dictionary = request.get("situation", {}) if request.get("situation") is Dictionary else {}
	var command_plan: Variant = request.get("command_plan")
	var valid_target_ids: Variant = request.get("valid_target_ids")

	var actor_id := str(actor.get("id", ""))
	var actor_name := str(actor.get("name", actor_id))
	var species_id := str(actor.get("species_id", ""))
	var side := str(actor.get("side", "allies"))
	var current_mp := int(actor.get("mp", 0))
	var physical_locked := bool(actor.get("physical_locked", false))
	var usable := _usable_skills(skills, current_mp, physical_locked)
	var effective_obedience := 1.0 if species_id == HERO_SPECIES_ID else command_obedience(ai)

	if side != "enemies" and command_plan is Dictionary:
		var plan_actor_id := str(command_plan.get("actor_id", ""))
		var actor_matches := plan_actor_id.is_empty() or actor_id.is_empty() or plan_actor_id == actor_id
		var mode := str(command_plan.get("mode", "auto"))
		if actor_matches and mode == "commanded":
			var requested_skill_id: Variant = command_plan.get("skill_id")
			var commanded_skill := _find_executable_skill(usable, requested_skill_id)
			if commanded_skill.is_empty():
				# MP不足・未習得・状態制限・field_onlyで実行不能なら、クラッシュさせず通常AIへフォールバックする。
				var fallback := SkillChoice.choose(ai, usable, situation)
				if not fallback.get("ok", false):
					return fallback
				return {
					"ok": true,
					"decision": "command_fallback_unexecutable",
					"log_category": "command_fallback",
					"log_message": "%sは命令を実行できず、自律行動に切り替えた。" % actor_name,
					"skill_id": fallback.get("skill_id"),
					"target_id": null,
					"obedience_rolled": false,
					"obedience": effective_obedience,
				}

			var skill_id := str(commanded_skill.get("id", ""))
			var skill_label := str(commanded_skill.get("display_name", skill_id))
			if skill_label.is_empty():
				skill_label = skill_id
			var preferred_target: Variant = _resolve_preferred_target(command_plan.get("target_id"), valid_target_ids)

			if species_id == HERO_SPECIES_ID:
				# 主人公は従属抽選の乱数を消費せず100%命令を受諾する。
				return {
					"ok": true,
					"decision": "command_accepted_hero",
					"log_category": "command_accepted",
					"log_message": "%sは命令を受諾し、%sを実行！" % [actor_name, skill_label],
					"skill_id": skill_id,
					"target_id": preferred_target,
					"obedience_rolled": false,
					"obedience": 1.0,
				}

			var roll_state := _consume_obedience_roll(request, situation)
			if not roll_state.get("ok", false):
				return roll_state
			var roll := float(roll_state["roll"])
			if roll < effective_obedience:
				return {
					"ok": true,
					"decision": "command_accepted",
					"log_category": "command_accepted",
					"log_message": "%sは命令を受諾し、%sを実行！" % [actor_name, skill_label],
					"skill_id": skill_id,
					"target_id": preferred_target,
					"obedience_rolled": true,
					"obedience": effective_obedience,
				}

			# 命令拒否時は指定対象を破棄し、残りの乱数列で通常AI推論による自律行動を選ぶ。
			var autonomous := SkillChoice.choose(ai, usable, roll_state["remaining_situation"])
			if not autonomous.get("ok", false):
				return autonomous
			return {
				"ok": true,
				"decision": "command_refused",
				"log_category": "command_refused",
				"log_message": "%sは命令を拒否し、自律行動を選んだ！" % actor_name,
				"skill_id": autonomous.get("skill_id"),
				"target_id": null,
				"obedience_rolled": true,
				"obedience": effective_obedience,
			}

	var chosen := SkillChoice.choose(ai, usable, situation)
	if not chosen.get("ok", false):
		return chosen
	return {
		"ok": true,
		"decision": "auto",
		"log_category": "auto",
		"log_message": "",
		"skill_id": chosen.get("skill_id"),
		"target_id": null,
		"obedience_rolled": false,
		"obedience": effective_obedience,
	}


# {
#   責務: [_usable_skills: 現在MPと物理封印条件から使用可能なスキル一覧を絞り込みます]
#   処理: [1: MPが足り、物理封印中ならphysical種別を除いたスキルだけを返します]
#   引数: [
#     skills: 習得スキル一覧（Array）
#     current_mp: 現在MP（int）
#     physical_locked: 物理行動が封印中かどうか（bool）
#   ]
#   戻り値: [usable: 実行条件を満たすスキル配列（Array）]
# }
static func _usable_skills(skills: Array, current_mp: int, physical_locked: bool) -> Array:
	var usable: Array = []
	for item: Variant in skills:
		if not item is Dictionary:
			continue
		if int(item.get("mp_cost", 0)) > current_mp:
			continue
		if physical_locked and str(item.get("kind", "physical")) == "physical":
			continue
		usable.append(item)
	return usable


# {
#   責務: [_find_executable_skill: 使用可能スキル一覧から命令された戦闘用スキルを探します]
#   処理: [1: 空でない文字列IDに一致し、field_onlyでないスキルを返します]
#   引数: [
#     usable: 実行可能スキル一覧（Array）
#     requested_skill_id: 命令されたスキルID（Variant）
#   ]
#   戻り値: [skill: 一致したスキル辞書。見つからなければ空辞書（Dictionary）]
# }
static func _find_executable_skill(usable: Array, requested_skill_id: Variant) -> Dictionary:
	if not requested_skill_id is String or requested_skill_id.is_empty():
		return {}
	for item: Dictionary in usable:
		if item.get("field_only", false):
			continue
		if str(item.get("id", "")) == requested_skill_id:
			return item
	return {}


# {
#   責務: [_resolve_preferred_target: 指定対象IDが有効な対象候補に含まれる場合だけ採用します]
#   処理: [1: 非空文字列であり、valid_target_ids指定時はその中に含まれる場合のみ返します]
#   引数: [
#     requested_target: 命令で指定された対象ID（Variant）
#     valid_target_ids: 生存中の有効対象ID配列またはnull（Variant）
#   ]
#   戻り値: [target_id: 有効な対象ID、またはnull（Variant）]
# }
static func _resolve_preferred_target(requested_target: Variant, valid_target_ids: Variant) -> Variant:
	if not requested_target is String or requested_target.is_empty():
		return null
	if valid_target_ids is Array:
		return requested_target if valid_target_ids.has(requested_target) else null
	return requested_target


# {
#   責務: [_consume_obedience_roll: 従属判定に使う1回分の乱数値を取り出し、自律AI用の残りsituationを作ります]
#   処理: [
#     1: 明示的なobedience_rollがあればそれを使い、situationはそのまま引き継ぎます
#     2: なければsituation.drawsの先頭を1つ消費し、残りをコピーしたsituationを返します
#   ]
#   引数: [
#     request: 要求辞書（Dictionary）
#     situation: 事前乱数列を含む戦況辞書（Dictionary）
#   ]
#   戻り値: [result: ok・roll・remaining_situation、またはmissing_roll拒否（Dictionary）]
# }
static func _consume_obedience_roll(request: Dictionary, situation: Dictionary) -> Dictionary:
	var explicit: Variant = request.get("obedience_roll")
	if (explicit is int or explicit is float) and not (explicit is bool) and is_finite(float(explicit)):
		return {"ok": true, "roll": float(explicit), "remaining_situation": situation}
	var draws: Array = situation.get("draws", []) if situation.get("draws") is Array else []
	if draws.is_empty():
		return {"ok": false, "reason": "missing_roll"}
	var remaining := situation.duplicate(true)
	remaining["draws"] = draws.slice(1)
	return {"ok": true, "roll": float(draws[0]), "remaining_situation": remaining}
