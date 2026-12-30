# {
#   責務: [hide_in_shell_action: 最新予約・習得・MPを検証し、完全防御と次ターンペナルティ予約を単一予約で一度だけ適用します]
#   フィールド: [
#     _session: MP消費・完全防御・ペナルティ予約・行動予約を所有するSession（RefCounted）
#     _context: 開始時の習得・定義を保持する独立辞書（Dictionary）
#   ]
# }
extends RefCounted

const Context = preload("res://engine/heal_skill_context.gd")
const Quote = preload("res://engine/hide_in_shell_contract.gd")
var _session: RefCounted
var _context: Dictionary = {}


# {
#   責務: [_init: 更新先のSessionを保持します]
#   処理: [1: Session参照を保存します]
#   引数: [session: battle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 満資源のSessionと一致する習得・定義情報を一度だけ設定します]
#   処理: [1: 開始前であることを確認し、開始情報とスキル定義を検証して保持します]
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
		return _reject("hide_in_shell_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_hide_in_shell_only"}


# {
#   責務: [resolve: 単一予約を取得し、MP消費・完全防御設定・次ターンペナルティ予約・完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・MPを検証し、行動不能なら取消結果を返します
#     2: MPを払い、行動者本人の完全防御と次ターンペナルティを設定して予約を完了します
#   ]
#   引数: [request: ticketとskill_idだけを持つ要求（Variant）]
#   戻り値: [result: 実行結果とSessionコピー、または理由付き拒否（Dictionary）]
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
	var applied: Dictionary = _session.apply_hide_in_shell(request["ticket"], numbers["next_turn_penalty"])
	if not applied["ok"]:
		return _reject("action_application_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_hide_in_shell_only",
		"ticket": request["ticket"].duplicate(true),
		"numbers": numbers,
		"spent_mp": paid["spent"],
		"full_guard": true,
		"next_turn_penalty": applied["next_turn_penalty"],
		"session": finished["session"],
	}


# {
#   責務: [select_skill: 開始時の検証済み情報から、習得済みの完全防御スキルを読み取りだけで選びます]
#   処理: [1: 未開始・ID形式・習得済みを確認し、hide_in_shell_contract.gdで検証します]
#   引数: [
#     actor: 行動者のside/id（Dictionary）
#     skill_id: 選ぶ特技のid（Variant）
#   ]
#   戻り値: [result: 検証済みskillとnext_turn_penalty、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not skill_id is String or skill_id.is_empty():
		return _reject("invalid_skill_id")
	if skill_id in ["attack", "defend"]:
		return _reject("unsupported_action")
	var member: Dictionary = _context["members"].get(actor.get("side"), {}).get(actor.get("id"), {})
	if member.is_empty() or skill_id not in member["skill_ids"]:
		return _reject("skill_not_learned")
	var definitions: Array = _context["definitions"].get(skill_id, [])
	return Quote.prepare({"schema_version": 1, "skills": definitions}, skill_id)


# {
#   責務: [_validate: 資源と予約を消費せず、要求・習得・MPを検証します]
#   処理: [1: 要求形式・予約・習得を確認し、行動不能は取消候補にします 2: 最新MPからquoteします]
#   引数: [request: ticketとskill_idの要求（Variant）]
#   戻り値: [result: 予測numbers、行動取消候補、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary or request.size() != 2 or not request.has("ticket") or not request.has("skill_id"):
		return _reject("invalid_hide_in_shell_request")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var team: Array = _session.snapshot()["teams"][actor["side"]]
	var current_mp := 0
	for member: Dictionary in team:
		if member["identity"]["id"] == actor["id"]:
			current_mp = member["mp"]
	var numbers := Quote.quote(selected["skill"], {"current_mp": current_mp})
	if not numbers["ok"]:
		return numbers
	return {"ok": true, "numbers": numbers}


# {
#   責務: [_reject: 行動失敗を理由付きの拒否辞書として返します]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
