# {
#   責務: [attack_boost_action: 最新予約・習得・MP・生存対象を検証し、攻撃力強化の特技を単一予約で一度だけ実行します]
#   フィールド: [
#     _session: MP消費・倍率の付与・行動予約を所有する戦闘Session（RefCounted）
#     _context: 開始時の習得・許可装備・定義を保持する独立辞書（Dictionary）
#   ]
# }
extends RefCounted
const Context = preload("res://engine/heal_skill_context.gd")
const Quote = preload("res://engine/attack_boost_contract.gd")
var _session: RefCounted
var _context: Dictionary = {}


# {
#   責務: [_init: 更新先のSessionを保持します]
#   処理: [1: 参照だけを設定します]
#   引数: [session: battle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 満HP/MPのSessionと一致する習得・許可装備・定義を一度だけ設定します]
#   処理: [1: 開始前であることを確認し、共用の開始情報検証と数値の一致確認の後に保持します]
#   引数: [
#     teams: snapshot・skill_ids・equipmentを持つ両陣営（Variant）
#     skills: スキル一覧（Variant）
#   ]
#   戻り値: [result: 設定成功、または理由付き拒否（Dictionary）]
# }
func start(teams: Variant, skills: Variant) -> Dictionary:
	if not _context.is_empty():
		return _reject("already_initialized")
	var current: Dictionary = _session.snapshot()
	if current["phase"] != "between_rounds" or current["round"] != 0:
		return _reject("session_not_fresh")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != current["teams"]:
		return _reject("attack_boost_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_attack_boost_only"}


# {
#   責務: [resolve: 単一予約を取得し、MP消費・対象への倍率付与・完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・MP・対象を検証し、行動不能ならSessionへ取消を委譲します
#     2: MPを払い、選んだ対象へ大きい方の倍率を残して予約を完了します
#   ]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・対象・更新前後の倍率とSession、行動取消、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	var checked := _validate(request)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var numbers: Dictionary = checked["numbers"]
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], numbers["mp_cost"])
	if not paid["ok"]:
		return _reject("action_payment_failed")
	var applied: Dictionary = _session.apply_attack_multiplier(
		request["ticket"],
		checked["target"],
		numbers["multiplier"],
		numbers["duration_mode"] == "next_turn"
	)
	if not applied["ok"]:
		return _reject("action_application_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_attack_boost_only",
		"ticket": request["ticket"].duplicate(true),
		"target": checked["target"].duplicate(true),
		"numbers": numbers,
		"spent_mp": paid["spent"],
		"previous_multiplier": applied["previous"],
		"multiplier": applied["multiplier"],
		"session": finished["session"]
	}


# {
#   責務: [select_skill: 開始時の検証済み情報から、攻撃力強化の特技を読み取りだけで選びます]
#   処理: [1: 未開始を拒否し、共用の習得/装備検証へ委譲します]
#   引数: [
#     actor: 行動者のside/id（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: 検証済みの特技、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	return Context.select_attack_boost(_context, actor, skill_id)


# {
#   責務: [_validate: 資源と予約を消費せず、要求・習得・MP・対象を検証します]
#   処理: [1: 要求形式・予約・習得を確認し、行動不能は取消候補にします 2: 最新MPの予測と対象の選択を行います]
#   引数: [request: ticketとskill_idの要求（Variant）]
#   戻り値: [result: numbers/target、行動取消候補、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary or request.size() != 2 or not request.has("ticket") or not request.has("skill_id"):
		return _reject("invalid_attack_boost_request")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	# 行動不能はMP不足に置き換えず、claimの取消規則へ渡します。
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var team: Array = _session.snapshot()["teams"][actor["side"]]
	var current_mp := 0
	for member: Dictionary in team:
		if member["identity"]["id"] == actor["id"]:
			current_mp = member["mp"]
	var numbers := Quote.quote_buff(selected["skill"], {"current_mp": current_mp})
	if not numbers["ok"]:
		return numbers
	var target := _select_target(selected["target_policy"], actor, team)
	if target.is_empty():
		return _reject("target_missing")
	return {"ok": true, "numbers": numbers, "target": target}


# {
#   責務: [_select_target: 本人、または生存する味方のうち倍率が一番低い個体を選びます]
#   処理: [1: selfは行動者、それ以外は生存者の最小倍率の先頭を返します（Pythonのminと同じ）]
#   引数: [
#     policy: 対象方針（String）
#     actor: 行動者のside/id（Dictionary）
#     team: 行動者の陣営の最新の参加者列（Array）
#   ]
#   戻り値: [result: 対象のside/id、または空辞書（Dictionary）]
# }
func _select_target(policy: String, actor: Dictionary, team: Array) -> Dictionary:
	if policy == "self":
		return {"side": actor["side"], "id": actor["id"]}
	var best: Dictionary = {}
	var best_multiplier := 0.0
	for member: Dictionary in team:
		if not member["alive"]:
			continue
		var key := {"side": actor["side"], "id": member["identity"]["id"]}
		var value: float = _session.attack_multiplier(key)
		if best.is_empty() or value < best_multiplier:
			best = key
			best_multiplier = value
	return best


# {
#   責務: [_reject: 攻撃力強化の行動の失敗を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
