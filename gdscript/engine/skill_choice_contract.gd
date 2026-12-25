# {
#   責務: [skill_choice_contract: BattleInference.chooseの採点と選択を、事前に引いた乱数値だけで再現する純粋契約です]
#   フィールド: []
# }
class_name SkillChoiceContract
extends RefCounted

const TACTIC_TABLE := {
	"aggressive": {"physical": 0.65, "magic": 0.65, "random": 0.35, "heal": -0.25, "defend": -0.3},
	"careful": {"heal": 0.75, "defend": 0.55, "evade": 0.5, "physical": -0.1},
	"variety": {"drain_mp": 0.45, "buff": 0.45, "random": 0.45, "evade": 0.3},
	"balanced": {},
}


# {
#   責務: [choose: AIの設定・候補スキル・戦況と、事前に引いた乱数列から一つのスキルを選びます]
#   処理: [
#     1: field_only以外の候補を、種別・戦術・嗜好・文脈・MP残量で採点し、個体ごとの揺らぎを乱数列から順に取ります
#     2: 採点を降順に安定ソートし、maru型は一定確率で二番目以降から選びます
#     3: 乱数列が不足した場合は、不正確な選択を返さず拒否します
#   ]
#   引数: [
#     ai: AIの設定（Dictionary）
#     skills: 候補スキル一覧（Array）
#     situation: hp_ratio、ally_missing_hp_ratio、mp_ratio、context_tags、draws（Dictionary）
#   ]
#   戻り値: [result: ok、skill_id（候補がなければnull）、またはmissing_roll等の拒否（Dictionary）]
# }
static func choose(ai: Dictionary, skills: Array, situation: Dictionary) -> Dictionary:
	var draws: Array = situation.get("draws", [])
	var cursor := [0]
	var candidates: Array = []
	var profile := str(ai.get("profile", "normal"))
	var tactic := str(ai.get("tactic", "balanced"))
	var kind_preferences: Dictionary = ai.get("kind_preferences", {})
	var action_preferences: Dictionary = ai.get("action_preferences", {})
	var context_preferences: Dictionary = ai.get("context_preferences", {})
	var weights: Dictionary = ai.get("weights", {})
	var hp_ratio := float(situation.get("hp_ratio", 0.0))
	var ally_missing := float(situation.get("ally_missing_hp_ratio", 0.0))
	var mp_ratio := float(situation.get("mp_ratio", 0.0))
	var tags: Array = situation.get("context_tags", [])
	for skill: Dictionary in skills:
		if skill.get("field_only", false):
			continue
		var skill_id := str(skill.get("id", ""))
		var kind := str(skill.get("kind", "physical"))
		var score := 1.0 + _tactic_bonus(tactic, kind)
		score += float(action_preferences.get(skill_id, 0.0))
		score += float(kind_preferences.get(kind, 0.0))
		var context_bonus := 0.0
		for tag: String in tags:
			context_bonus += float(context_preferences.get(tag, {}).get(skill_id, 0.0))
		score += clampf(context_bonus, -1.0, 1.0)
		var mp_cost := int(skill.get("mp_cost", 0))
		if mp_cost != 0 and mp_ratio < 0.25:
			score -= 0.8 * float(weights.get("mp_care", 0.5))
		if kind == "heal":
			score += ally_missing * 2.4 - 0.65
		elif kind == "defend" or kind == "evade":
			score += maxf(0.0, 0.55 - hp_ratio) * 2.0
		elif kind == "physical" or kind == "magic" or kind == "drain_mp" or kind == "random":
			score += 0.25
		elif kind == "status":
			# 状態だけを付ける特技は、こうげきと同じ基礎点にします。低いと、敵が一度も選べないためです。
			score += 0.25
		elif kind == "buff":
			score += 0.12
		# 揺らぎは Python と同じ順序（通常→maru/kadoka）で、事前の乱数値から取ります。
		var noise: Variant = _uniform(draws, cursor, -0.12, 0.12)
		if noise == null:
			return {"ok": false, "reason": "missing_roll"}
		score += noise
		if profile == "maru":
			var wide: Variant = _uniform(draws, cursor, -0.9, 0.9)
			if wide == null:
				return {"ok": false, "reason": "missing_roll"}
			score += wide
		elif profile == "kadoka":
			var narrow: Variant = _uniform(draws, cursor, -0.35, 0.35)
			if narrow == null:
				return {"ok": false, "reason": "missing_roll"}
			score += narrow
		candidates.append({"score": score, "skill_id": skill_id})
	if candidates.is_empty():
		return {"ok": true, "skill_id": null}
	var ordered := _stable_descending(candidates)
	if profile == "maru" and ordered.size() > 1:
		var gate = _next(draws, cursor)
		if gate == null:
			return {"ok": false, "reason": "missing_roll"}
		if gate < 0.38:
			var pick = _next(draws, cursor)
			if pick == null:
				return {"ok": false, "reason": "missing_roll"}
			var rest: Array = ordered.slice(1)
			var index := mini(int(pick * rest.size()), rest.size() - 1)
			return {"ok": true, "skill_id": rest[index]["skill_id"]}
	return {"ok": true, "skill_id": ordered[0]["skill_id"]}


# {
#   責務: [_tactic_bonus: 戦術と種別に応じた採点の加算値を返します]
#   処理: [1: 戦術表を引き、未定義なら0を返します]
#   引数: [
#     tactic: 戦術名（String）
#     kind: スキル種別（String）
#   ]
#   戻り値: [bonus: 採点への加算値（float）]
# }
static func _tactic_bonus(tactic: String, kind: String) -> float:
	return float(TACTIC_TABLE.get(tactic, {}).get(kind, 0.0))


# {
#   責務: [_next: 乱数列から次の値を一つ取り出し、不足時はnullを返します]
#   処理: [1: カーソルの位置の値を返し、位置を一つ進めます]
#   引数: [
#     draws: 事前に引いた乱数列（Array）
#     cursor: 次の位置を保持する一要素の配列（Array）
#   ]
#   戻り値: [value: 取り出した乱数値（float）。不足時はnull]
# }
static func _next(draws: Array, cursor: Array):
	if cursor[0] >= draws.size():
		return null
	var value := float(draws[cursor[0]])
	cursor[0] += 1
	return value


# {
#   責務: [_uniform: Pythonのrandom.uniformと同じ式で、乱数列から範囲内の値を求めます]
#   処理: [1: 次の乱数値rを取り、low + (high - low) * r を返します]
#   引数: [
#     draws: 事前に引いた乱数列（Array）
#     cursor: 次の位置を保持する配列（Array）
#     low: 下限（float）
#     high: 上限（float）
#   ]
#   戻り値: [value: 範囲内の値（float）。不足時はnull]
# }
static func _uniform(draws: Array, cursor: Array, low: float, high: float):
	var raw = _next(draws, cursor)
	if raw == null:
		return null
	return low + (high - low) * raw


# {
#   責務: [_stable_descending: 採点を元の順序を保つ降順へ並べます]
#   処理: [1: 挿入ソートで、より大きい採点だけを前へ移し、同点は元の順序を保ちます]
#   引数: [items: score・skill_idを持つ候補（Array）]
#   戻り値: [ordered: 降順の候補（Array）]
# }
static func _stable_descending(items: Array) -> Array:
	var ordered: Array = []
	for item: Dictionary in items:
		var position := ordered.size()
		while position > 0 and item["score"] > ordered[position - 1]["score"]:
			position -= 1
		ordered.insert(position, item)
	return ordered
