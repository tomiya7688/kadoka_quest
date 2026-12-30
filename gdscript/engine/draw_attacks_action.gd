# {
#   責務: [draw_attacks_action: 標的集中スキルの習得・MP・予約を検証し、単一予約でSessionへ引きつけ状態を一度だけ設定します]
#   フィールド: [
#     _session: 資源・引きつけ状態・行動予約を所有する戦闘Session（RefCounted）
#     _context: 開始時の習得・定義の独立辞書（Dictionary）
#   ]
# }
extends RefCounted

const Context = preload("res://engine/heal_skill_context.gd")
const Contract = preload("res://engine/draw_attacks_contract.gd")
const Order = preload("res://engine/turn_order.gd")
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
#   責務: [start: 満HP/MPのSessionと一致する習得・定義を一度だけ設定します]
#   処理: [1: 開始前であることを確認し、共用検証と数値の一致確認の後に保持します]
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
		return _reject("draw_attacks_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_draw_attacks_only"}


# {
#   責務: [select_skill: 開始時の検証済み情報から、標的集中スキルを読み取りだけで選びます]
#   処理: [1: 参加者・習得・定義を検証して返します]
#   引数: [
#     actor: 行動者のside/id（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: ok=true/skill/guard、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not Order.valid_key(actor):
		return _reject("invalid_actor_key")
	var side: Variant = _context["members"].get(actor["side"])
	if not side is Dictionary or not side.get(actor["id"]) is Dictionary:
		return _reject("actor_missing")
	if not skill_id is String or skill_id.is_empty():
		return _reject("invalid_skill_id")
	if skill_id in ["attack", "defend"]:
		return _reject("unsupported_action")
	var member: Dictionary = side[actor["id"]]
	if skill_id not in member["skill_ids"]:
		return _reject("skill_not_learned")
	var document := {"schema_version": 1, "skills": _context["definitions"].get(skill_id, [])}
	return Contract.prepare(document, skill_id)


# {
#   責務: [resolve: 単一予約を取得し、MP消費・引きつけ状態の設定・完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・MPを検証し、行動不能なら取消結果を返します
#     2: MPを払い、Sessionへdraw_attacksとguard倍率を設定して予約を完了します
#   ]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実行結果/target/spent_mp/applied_guard/session、または理由付き拒否（Dictionary）]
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
	var skill: Dictionary = checked["skill"]
	var mp_cost := int(skill["mp_cost"])
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], mp_cost)
	if not paid["ok"]:
		return _reject("action_payment_failed")
	var applied: Dictionary = _session.apply_draw_attacks(request["ticket"], checked["guard"])
	if not applied["ok"]:
		return _reject("action_application_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	var actor: Dictionary = request["ticket"]["actor"]
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_draw_attacks_only",
		"ticket": request["ticket"].duplicate(true),
		"target": actor.duplicate(true),
		"spent_mp": paid["spent"],
		"applied_guard": applied["guard"],
		"session": finished["session"],
	}


# {
#   責務: [_validate: 資源と予約を消費せず、要求・習得・MPを検証します]
#   処理: [1: 形式・予約・習得・MPの充足を順に確認します]
#   引数: [request: ticketとskill_idの要求（Variant）]
#   戻り値: [result: skill/guard、取消候補、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary or request.size() != 2 or not request.has("ticket") or not request.has("skill_id"):
		return _reject("invalid_draw_attacks_request")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var current_mp := 0
	for member: Dictionary in _session.snapshot()["teams"][actor["side"]]:
		if member["identity"]["id"] == actor["id"]:
			current_mp = int(member["mp"])
	if current_mp < int(selected["skill"]["mp_cost"]):
		return _reject("insufficient_mp")
	return {"ok": true, "skill": selected["skill"], "guard": selected["guard"]}


# {
#   責務: [_reject: 行動失敗を理由付き辞書で返します]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
