# {
#   責務: [status_magic_skill_action: 最新予約・資源・状態を検証し、MP消費・単体魔法効果・非致死時の状態一件付与を同期実行します]
#   フィールド: [
#     _session: HPMP・状態・行動予約識別子ticketの所有者（RefCounted）
#     _context: 開始時の習得・装備・属性耐性・定義の独立情報（Dictionary）
#     _status_resistances: 陣営と個体IDごとの状態耐性の独立情報（Dictionary）
#   ]
# }
extends RefCounted

const Context = preload("res://engine/magic_skill_context.gd")
const Quote = preload("res://engine/status_magic_skill_contract.gd")
const StatusResistance = preload("res://engine/status_resistance.gd")
const Effects = preload("res://engine/status_effect_contract.gd")
const Order = preload("res://engine/turn_order.gd")
const Numbers = preload("res://engine/stat_numbers.gd")
const REQUEST_FIELDS := ["ticket", "target", "skill_id", "variance"]
const SCOPE := "explicit_status_magic_skill_only"
var _session: RefCounted
var _context: Dictionary = {}
var _status_resistances: Dictionary = {}


# {
#   責務: [_init: 実更新先のSession参照を保持します]
#   処理: [1: 資源や状態を複製せず、所有者参照だけを保持します]
#   引数: [session: 戦闘資源・状態・予約を所有するbattle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）。開始情報はstartで設定します]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 状態付きで開始した新鮮なSessionと一致する開始情報を一度だけ設定します]
#   処理: [
#     1: 初期化前・状態所有者の有無・開始情報の整合を確認します
#     2: 属性耐性はmagic_skill_context、状態耐性はstatus_resistanceで検証して独立保持します
#   ]
#   引数: [
#     teams: 戦闘資源・習得・許可装備・resistances・任意status_resistancesを持つ両陣営（Variant）
#     skills: schema_version=1のスキル一覧（Variant）
#   ]
#   戻り値: [result: 設定成功scope、または理由付き拒否（Dictionary）]
# }
func start(teams: Variant, skills: Variant) -> Dictionary:
	if not _context.is_empty():
		return _reject("already_initialized")
	var current: Dictionary = _session.snapshot()
	if current["phase"] != "between_rounds" or current["round"] != 0:
		return _reject("session_not_fresh")
	if _session.statuses().is_empty():
		return _reject("status_not_configured")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != current["teams"]:
		return _reject("status_magic_context_mismatch")
	var status_resistances := {"allies": {}, "enemies": {}}
	for side: String in Order.SIDES:
		for member: Dictionary in teams[side]:
			var raw: Variant = member.get("status_resistances", {})
			var validated := StatusResistance.validate(raw)
			if not validated["ok"]:
				return validated
			status_resistances[side][member["snapshot"]["identity"]["id"]] = validated["status_resistances"]
	_context = checked["context"]
	_status_resistances = status_resistances
	return {"ok": true, "scope": SCOPE}


# {
#   責務: [resolve: 検証済みの付与付き単体魔法を、予約取得からMP消費・HP効果・任意付与・完了まで同期実行します]
#   処理: [
#     1: 最新状態と要求を非消費で検証し、行動不能ならSessionへ取消を委譲します
#     2: 予約を一回取得してMPを支払い、暗闇で外れた場合は効果なしで完了します。当たればHP効果（吸収は回復）を資源所有者へ渡します
#     3: 正の実ダメージ後も生存する対象だけへ状態一件を適用し、予約完了後の独立結果を返します
#   ]
#   引数: [request: ticket・敵target・skill_id・varianceと任意status_roll、暗闇の時に必須の命中判定値accuracy_roll(0以上1未満)を持つ要求（Variant）]
#   戻り値: [result: 実消費MP・HP結果・付与結果・Session/状態コピー、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	# 命中判定値は行動の要求本体と分け、本体は従来のキーだけで検査します。
	var body: Variant = request
	if request is Dictionary:
		body = request.duplicate()
		body.erase("accuracy_roll")
	var checked := _validate(body)
	if not checked["ok"]:
		return checked
	# 判定値の不備は予約やMPを変える前に拒否します。
	var judged: Dictionary = _session.judge_accuracy(request["ticket"], [request.get("accuracy_roll")], 1)
	if not judged["ok"]:
		return judged
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var numbers: Dictionary = checked["numbers"]
	var magic: Dictionary = numbers["magic"]
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], magic["mp_cost"])
	if not paid["ok"]:
		return _failed_update("action_payment_failed")
	# 外れた場合もMPは支払い済みのまま手番を終え、ダメージや追加効果は起こしません。
	if judged["missed"][0]:
		return _session.finish_missed(request["ticket"], request["target"], paid["spent"])
	var effect_result: Dictionary
	var dealt := 0
	if magic["resistance_kind"] == "absorb":
		effect_result = _session.heal(request["target"], magic["recovery"])
		if not effect_result["ok"]:
			return _failed_update("action_application_failed")
		dealt = -int(effect_result["healed"])
	else:
		effect_result = _session.take_damage(request["target"], magic["damage"])
		if not effect_result["ok"]:
			return _failed_update("action_application_failed")
		dealt = int(effect_result["dealt"])
	var applied: Dictionary = {}
	if numbers["status_eligible"] and dealt > 0:
		applied = _session.apply_status_application(
			request["ticket"],
			request["target"],
			{"effect": checked["effect"], "resistance_level": checked["resistance"], "roll": request.get("status_roll")}
		)
		if not applied["ok"]:
			return _failed_update("action_status_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failed_update("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": SCOPE,
		"ticket": request["ticket"].duplicate(true),
		"target": request["target"].duplicate(true),
		"numbers": numbers,
		"spent_mp": paid["spent"],
		"dealt": dealt,
		"applied_status": applied,
		"session": finished["session"],
		"statuses": _session.statuses()
	}


# {
#   責務: [preview: 行動を実行した場合の検査と数値を、予約・HP・MP・状態を変えずに返します]
#   処理: [1: 実行時と同じ検査と数値計算(_validate)を呼びます]
#   引数: [request: resolveと同じ形式の要求（Variant）]
#   戻り値: [result: _validateの結果。行動できる場合はnumbersを持ちます（Dictionary）]
# }
func preview(request: Variant) -> Dictionary:
	return _validate(request)


# {
#   責務: [select_skill: 開始時の検証済み情報から、付与付き単体魔法を読み取りだけで選びます]
#   処理: [
#     1: 未開始・不正ID・未習得を拒否します
#     2: status_magic_skill_contract.prepareで定義を検証して返します
#   ]
#   引数: [
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: 検証済みskillと固定加算、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not skill_id is String or skill_id.is_empty():
		return _reject("invalid_skill_id")
	if skill_id in ["attack", "defend"]:
		return _reject("unsupported_action")
	var member: Dictionary = _context["members"][actor["side"]][actor["id"]]
	if skill_id not in member["skill_ids"]:
		return _reject("skill_not_learned")
	var selected := Quote.prepare({"schema_version": 1, "skills": _context["definitions"].get(skill_id, [])}, skill_id)
	if not selected["ok"]:
		return selected
	var equipment: Dictionary = member["equipment"]
	var modifier: Variant = equipment.get("skill_modifiers", {}).get(skill_id, {})
	if not modifier is Dictionary:
		return _reject("invalid_magic_equipment")
	for field: Variant in modifier:
		if field != "power_multiplier":
			return _reject("unsupported_magic_equipment")
	var power := Numbers.float_value(modifier.get("power_multiplier", 1.0))
	var bonus := Numbers.integer_value(equipment.get("fixed_bonus_damage", 0))
	if not power["ok"] or not bonus["ok"]:
		return _reject("invalid_magic_equipment")
	return {"ok": true, "skill": selected["skill"], "fixed_bonus_damage": bonus["value"]}


# {
#   責務: [_validate: 厳密な要求と最新予約・資源・状態を確認し、付与付き単体魔法の統合予測を返します]
#   処理: [
#     1: 必須/任意キー・対象・揺らぎ・予約・習得を検証します
#     2: 行動可能時は最新資源・属性耐性・状態耐性から純粋予測へ委譲します
#   ]
#   引数: [request: 明示された付与付き魔法行動要求（Variant）]
#   戻り値: [result: numbers/effect/resistance、行動取消用の成功、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary:
		return _reject("invalid_status_magic_request")
	for field in request:
		if field not in REQUEST_FIELDS and field != "status_roll":
			return _reject("invalid_status_magic_request")
	for field in REQUEST_FIELDS:
		if not request.has(field):
			return _reject("invalid_status_magic_request")
	if not Order.valid_key(request["target"]):
		return _reject("invalid_target_key")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var target: Dictionary = request["target"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	if actor["side"] == target["side"]:
		return _reject("target_not_enemy")
	var teams: Dictionary = _session.snapshot()["teams"]
	var defender := _member(teams[target["side"]], target["id"])
	if defender.is_empty():
		return _reject("target_missing")
	var variance := Numbers.float_value(request["variance"])
	if not variance["ok"] or variance["value"] < 0.92 or variance["value"] > 1.08:
		return _reject("invalid_variance")
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	if not defender["alive"]:
		return _reject("target_not_alive")
	var attacker := _member(teams[actor["side"]], actor["id"])
	var target_status: Dictionary = _session.status(target)
	if not target_status["ok"]:
		return target_status
	var status_id := Effects.normalized_id(selected["skill"]["status_effect"].get("id", ""))
	var resistance := _status_resistance_level(target["side"], target["id"], status_id)
	var forecast := {
		"magic": attacker["stats"]["magic"],
		"target_hp": defender["hp"],
		"target_max_hp": defender["stats"]["hp"],
		"current_mp": attacker["mp"],
		"target_resistances": _context["members"][target["side"]][target["id"]]["resistances"],
		"variance": request["variance"],
		"fixed_bonus_damage": selected["fixed_bonus_damage"],
		"status_effects": target_status["snapshot"]["status_effects"],
		"status_resistance_level": resistance
	}
	if request.has("status_roll"):
		forecast["status_roll"] = request["status_roll"]
	var numbers := Quote.quote_damage(selected["skill"], forecast)
	if not numbers["ok"]:
		return numbers
	return {"ok": true, "numbers": numbers, "effect": selected["skill"]["status_effect"], "resistance": resistance}


# {
#   責務: [_status_resistance_level: 状態付与判定に使用する対象の耐性段階を返します]
#   処理: [1: status_resistancesに個別設定があれば優先し、無ければ同名属性耐性（例: poison）を参照します]
#   引数: [
#     side: 対象の陣営（String）
#     id: 対象の個体ID（String）
#     status_id: 正規化済み状態ID（String）
#   ]
#   戻り値: [result: 耐性段階文字列。未設定時はnormal（String）]
# }
func _status_resistance_level(side: String, id: String, status_id: String) -> String:
	var status_map: Dictionary = _status_resistances[side][id]
	if status_map.has(status_id):
		return str(status_map[status_id])
	var elem_map: Dictionary = _context["members"][side][id]["resistances"]
	return str(elem_map.get(status_id, "normal"))


# {
#   責務: [_member: 参加チームから指定IDの最新戦闘資源を取り出します]
#   処理: [1: 個体IDを照合し、一致した資源または空辞書を返します]
#   引数: [
#     team: 最新snapshotの参加チーム（Array）
#     id: 検索する個体ID（String）
#   ]
#   戻り値: [result: 一致した個体の資源または空辞書（Dictionary）]
# }
func _member(team: Array, id: String) -> Dictionary:
	for member: Dictionary in team:
		if member["identity"]["id"] == id:
			return member
	return {}


# {
#   責務: [_failed_update: 予約取得後の内部適用失敗を、再実行できない拒否として明示します]
#   処理: [1: 具体的な失敗理由とaction_consumed=trueを返します]
#   引数: [reason: 内部拒否理由（String）]
#   戻り値: [result: ok=false/reason/action_consumedの辞書（Dictionary）]
# }
func _failed_update(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "action_consumed": true}


# {
#   責務: [_reject: 行動要求の失敗を、資源や予約を消費しない理由付き辞書として返します]
#   処理: [1: ok=falseと具体的なreasonを返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=false/reasonの辞書（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
