# {
#   責務: [mp_damage_skill_action: 最新予約・習得・MP・敵対象を検証し、HPダメージや吸収を伴わないMP妨害を一度だけ適用します]
#   フィールド: [
#     _session: 戦闘資源と行動予約を所有するSession（RefCounted）
#     _context: 開始時の習得・装備・耐性・定義の独立情報（Dictionary）
#     REQUEST_FIELDS: resolve/previewで受け付ける必須キー一覧
#   ]
# }
extends RefCounted

const Context = preload("res://engine/magic_skill_context.gd")
const Quote = preload("res://engine/mp_damage_skill_contract.gd")
const Order = preload("res://engine/turn_order.gd")
const REQUEST_FIELDS := ["ticket", "target", "skill_id"]
var _session: RefCounted
var _context: Dictionary = {}


# {
#   責務: [_init: MP・行動予約の更新先Sessionを保持します]
#   処理: [1: 更新先Session参照を保存します]
#   引数: [session: 戦闘資源と行動予約の所有者（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 新鮮なSessionと一致するMP妨害用の開始情報を一度だけ設定します]
#   処理: [1: 初期化時点・開始情報・資源の一致を確認して独立情報を保持します]
#   引数: [
#     teams: 戦闘資源・習得・許可装備・耐性を持つ両陣営（Variant）
#     skills: 正規スキル一覧（Variant）
#   ]
#   戻り値: [result: 設定成功または理由付き拒否（Dictionary）]
# }
func start(teams: Variant, skills: Variant) -> Dictionary:
	if not _context.is_empty():
		return _reject("already_initialized")
	if _session.snapshot()["phase"] != "between_rounds":
		return _reject("session_not_fresh")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != _session.snapshot()["teams"]:
		return _reject("mp_damage_context_mismatch")
	_context = checked["context"]
	return {"ok": true, "scope": "explicit_mp_damage_skill_only"}


# {
#   責務: [resolve: 単一予約を取得し、術者MP消費・対象MP減少・予約完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・MP・生存敵対象を検証し、行動不能なら取消を委譲します
#     2: 術者のMPを支払い、対象MPだけを減らします（HP変化・術者MP回復なし）
#     3: 予約を完了して結果とSessionを返します
#   ]
#   引数: [request: ticket・敵target・skill_idの3キーを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・対象MP減少量・Sessionコピー、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	var checked := _validate(request)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {
			"ok": true,
			"executed": false,
			"reason": claimed["reason"],
			"session": claimed["session"],
		}
	var numbers: Dictionary = checked["numbers"]
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], numbers["mp_cost"])
	if not paid["ok"]:
		return _reject("action_payment_failed")
	var mp_loss := 0
	if int(numbers["mp_loss"]) > 0:
		var drained: Dictionary = _session.pay_mp(request["target"], int(numbers["mp_loss"]))
		if not drained["ok"]:
			return _reject("action_mp_damage_failed")
		mp_loss = int(drained["spent"])
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_mp_damage_skill_only",
		"kind": "mp_damage",
		"ticket": request["ticket"].duplicate(true),
		"target": request["target"].duplicate(true),
		"numbers": numbers,
		"spent_mp": paid["spent"],
		"mp_loss": mp_loss,
		"session": finished["session"],
	}


# {
#   責務: [preview: MP妨害を実行した場合の検査と予測数値を、状態更新なしで返します]
#   処理: [1: 実行時と同じ_validateを呼びます]
#   引数: [request: resolveと同じ形式の要求（Variant）]
#   戻り値: [result: _validateの結果（Dictionary）]
# }
func preview(request: Variant) -> Dictionary:
	return _validate(request)


# {
#   責務: [select_skill: 開始時の検証済み情報から、習得済みのMP妨害スキルを読み取りだけで選びます]
#   処理: [
#     1: 初期化済み・ID形式・習得済みを確認します
#     2: mp_damage_skill_contract.gdでkind=mp_damageを検証します
#   ]
#   引数: [
#     actor: 行動者のsideとidを持つ辞書（Dictionary）
#     skill_id: 使用するスキルID（Variant）
#   ]
#   戻り値: [result: ok=trueと独立したskill、または理由付き拒否（Dictionary）]
# }
func select_skill(actor: Dictionary, skill_id: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not skill_id is String or skill_id.is_empty():
		return _reject("invalid_skill_id")
	var side: String = str(actor.get("side", ""))
	var actor_id: String = str(actor.get("id", ""))
	var member: Dictionary = _context.get("members", {}).get(side, {}).get(actor_id, {})
	if member.is_empty():
		return _reject("unknown_participant")
	if skill_id not in member["skill_ids"]:
		return _reject("skill_not_learned")
	var definitions: Array = _context.get("definitions", {}).get(skill_id, [])
	return Quote.prepare({"schema_version": 1, "skills": definitions}, skill_id)


# {
#   責務: [_validate: 要求形式・予約・生存敵対象・習得・MP妨害予測を資源更新なしで検証します]
#   処理: [
#     1: 初期化状態・要求キー・予約形式・敵対象と生存を確認します
#     2: 習得済みのmp_damage定義を選び、最新資源からMP減少量を予測します
#   ]
#   引数: [request: ticket・target・skill_idを持つ要求（Variant）]
#   戻り値: [result: ok=trueとnumbers、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary or request.size() != REQUEST_FIELDS.size():
		return _reject("invalid_action_request")
	for field: String in REQUEST_FIELDS:
		if not request.has(field):
			return _reject("invalid_action_request")
	var ticket: Variant = request["ticket"]
	var target: Variant = request["target"]
	if not ticket is Dictionary or not target is Dictionary:
		return _reject("invalid_action_request")
	if not ticket.get("actor") is Dictionary:
		return _reject("invalid_action_request")
	var actor: Dictionary = ticket["actor"]
	var current: Dictionary = _session.snapshot()
	if current["phase"] != "round_active":
		return _reject("round_not_active")
	var actor_side: Variant = actor.get("side")
	var actor_id: Variant = actor.get("id")
	var target_side: Variant = target.get("side")
	var target_id: Variant = target.get("id")
	if not (actor_side is String and actor_side in Order.SIDES and target_side is String and target_side in Order.SIDES):
		return _reject("invalid_target")
	if target_side == actor_side:
		return _reject("invalid_target")
	var actor_state: Dictionary = current["teams"][actor_side].get(actor_id, {})
	var target_state: Dictionary = current["teams"][target_side].get(target_id, {})
	if actor_state.is_empty() or target_state.is_empty():
		return _reject("unknown_participant")
	if not target_state["alive"]:
		return _reject("target_not_alive")
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	var target_member: Dictionary = _context.get("members", {}).get(target_side, {}).get(target_id, {})
	var resistances: Dictionary = target_member.get("resistances", {})
	var quoted := (
		Quote
		. quote_mp_damage(
			selected["skill"],
			{
				"magic": actor_state["stats"]["magic"],
				"current_mp": actor_state["mp"],
				"target_mp": target_state["mp"],
				"target_resistances": resistances,
			},
		)
	)
	if not quoted["ok"]:
		return quoted
	return {"ok": true, "numbers": quoted}


# {
#   責務: [_reject: MP妨害行動の検証・適用失敗を理由付き辞書へ変換します]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
