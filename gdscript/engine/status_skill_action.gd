# {
#   責務: [status_skill_action: 最新の予約・習得・MP・対象を検証し、状態だけを付ける特技（単体敵または全体）を単一予約で一度だけ実行します]
#   フィールド: [
#     _session: MP消費・状態の付与・行動予約を所有する戦闘Session（RefCounted）
#     _context: 開始時の習得・許可装備・定義を保持する独立辞書（Dictionary）
#     _resistances: 陣営と個体idごとの状態耐性（Dictionary）
#     _element_resistances: 陣営と個体idごとの属性耐性フォールバック（Dictionary）
#   ]
# }
extends RefCounted
const Context = preload("res://engine/heal_skill_context.gd")
const Contract = preload("res://engine/status_skill_contract.gd")
const Status = preload("res://engine/status_apply_contract.gd")
const Resistance = preload("res://engine/status_resistance.gd")
const Effects = preload("res://engine/status_effect_contract.gd")
const Order = preload("res://engine/turn_order.gd")
var _session: RefCounted
var _context: Dictionary = {}
var _resistances: Dictionary = {}
var _element_resistances: Dictionary = {}


# {
#   責務: [_init: 更新先のSessionを保持します]
#   処理: [1: 参照だけを設定します]
#   引数: [session: battle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [start: 状態付きで開始したSessionと一致する習得・装備・定義・状態耐性を一度だけ設定します]
#   処理: [1: 開始前と状態の設定を確認し、共用の開始情報検証と状態耐性の検証の後に保持します]
#   引数: [
#     teams: snapshot・skill_ids・equipment・status_resistancesを持つ両陣営（Variant）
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
	if _session.statuses().is_empty():
		return _reject("status_not_configured")
	var checked := Context.prepare(teams, skills)
	if not checked["ok"]:
		return checked
	if checked["snapshots"] != current["teams"]:
		return _reject("status_skill_context_mismatch")
	var resistances := {"allies": {}, "enemies": {}}
	var element_resistances := {"allies": {}, "enemies": {}}
	for side: String in Order.SIDES:
		for member: Dictionary in teams[side]:
			var traits := Resistance.validate(member.get("status_resistances"))
			if not traits["ok"]:
				return traits
			var member_id: String = member["snapshot"]["identity"]["id"]
			resistances[side][member_id] = traits["status_resistances"]
			var raw_elem: Variant = member.get("resistances", {})
			element_resistances[side][member_id] = raw_elem.duplicate() if raw_elem is Dictionary else {}
	_context = checked["context"]
	_resistances = resistances
	_element_resistances = element_resistances
	return {"ok": true, "scope": "explicit_status_skill_only"}


# {
#   責務: [resolve: 単一予約を取得し、MP消費・状態の付与判定（単体敵または全体）・完了を同期実行します]
#   処理: [
#     1: 予約取得前に要求・習得・MP・対象を検証し、行動不能ならSessionへ取消を委譲します
#     2: MPを払い、target=allなら生存全員（使用者含む）へ個別耐性で付与を判定し、単体なら指定敵へ判定して予約を完了します
#   ]
#   引数: [request: ticket・skill_id・status_roll、および単体時は敵targetを持つ要求（Variant）]
#   戻り値: [result: 実消費MP・付与結果とSession、行動取消、または理由付き拒否（Dictionary）]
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
	var paid: Dictionary = _session.pay_mp(request["ticket"]["actor"], checked["mp_cost"])
	if not paid["ok"]:
		return _reject("action_payment_failed")
	if checked.get("target_mode", "enemy") == "all":
		var entries: Array = []
		for entry: Dictionary in checked["targets"]:
			entries.append(
				{
					"target": entry["target"],
					"request": {
						"effect": checked["effect"],
						"resistance_level": entry["resistance"],
						"roll": request["status_roll"]
					}
				}
			)
		var applied_all: Dictionary = _session.apply_status_applications(request["ticket"], entries)
		if not applied_all["ok"]:
			return _reject("action_status_failed")
		var finished_all: Dictionary = _session.finish(request["ticket"])
		if not finished_all["ok"]:
			return _reject("action_finish_failed")
		return {
			"ok": true,
			"executed": true,
			"scope": "explicit_status_skill_only",
			"target_mode": "all",
			"ticket": request["ticket"].duplicate(true),
			"targets": applied_all["targets"],
			"spent_mp": paid["spent"],
			"session": finished_all["session"]
		}
	var applied: Dictionary = _session.apply_status_application(
		request["ticket"],
		request["target"],
		{"effect": checked["effect"], "resistance_level": checked["resistance"], "roll": request["status_roll"]}
	)
	if not applied["ok"]:
		return _reject("action_status_failed")
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _reject("action_finish_failed")
	return {
		"ok": true,
		"executed": true,
		"scope": "explicit_status_skill_only",
		"ticket": request["ticket"].duplicate(true),
		"target": request["target"].duplicate(true),
		"spent_mp": paid["spent"],
		"applied_status": applied,
		"session": finished["session"]
	}


# {
#   責務: [preview_status: 指定の相手へ今使った場合の付与の見込みを、状態・MP・予約を変えずに返します]
#   処理: [1: 習得と相手の耐性・最新の状態一覧を調べ、付与の共用契約の準備結果を返します]
#   引数: [
#     actor: 行動者のside/id（Dictionary）
#     skill_id: 特技のid（String）
#     target: 相手のside/id（Dictionary）
#   ]
#   戻り値: [result: ok=trueとapply_chance・outcome、または理由付き拒否（Dictionary）]
# }
func preview_status(actor: Dictionary, skill_id: String, target: Dictionary) -> Dictionary:
	var selected := select_skill(actor, skill_id)
	if not selected["ok"]:
		return selected
	var status: Dictionary = _session.status(target)
	if not status["ok"]:
		return status
	var effect: Dictionary = selected["skill"]["status_effect"]
	var prepared := Status.prepare_application(
		{
			"effect": effect,
			"status_effects": status["snapshot"]["status_effects"],
			"resistance_level": _resistance(target, effect)
		}
	)
	if not prepared["ok"]:
		return prepared
	return {"ok": true, "apply_chance": prepared["apply_chance"], "outcome": prepared["outcome"]}


# {
#   責務: [select_skill: 開始時の検証済み情報から、状態付与の特技を読み取りだけで選びます]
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
	return Context.select_status_skill(_context, actor, skill_id)


# {
#   責務: [_validate: 資源と予約を消費せず、要求・習得・MP・対象（単体敵または生存全体）を検証します]
#   処理: [
#     1: 要求形式・判定値・予約・習得を確認し、行動不能は取消候補にします
#     2: target=allなら全生存個体（使用者含む）の耐性を収集し、単体なら敵対象を確認してMP不足を検査します
#   ]
#   引数: [request: ticket・skill_id・status_roll、および単体時はtargetを持つ要求（Variant）]
#   戻り値: [result: mp_cost・effect・target_mode・resistanceまたはtargets、行動取消候補、または理由付き拒否（Dictionary）]
# }
func _validate(request: Variant) -> Dictionary:
	if _context.is_empty():
		return _reject("not_initialized")
	if not request is Dictionary:
		return _reject("invalid_status_skill_request")
	for field in ["ticket", "skill_id", "status_roll"]:
		if not request.has(field):
			return _reject("invalid_status_skill_request")
	var roll: Variant = request["status_roll"]
	if not (roll is int or roll is float) or not is_finite(float(roll)) or roll < 0 or roll >= 1:
		return _reject("invalid_status_apply_roll")
	var inspected: Dictionary = _session.inspect_ticket(request["ticket"])
	if not inspected["ok"]:
		return inspected
	var actor: Dictionary = request["ticket"]["actor"]
	var selected := select_skill(actor, request["skill_id"])
	if not selected["ok"]:
		return selected
	var skill: Dictionary = selected["skill"]
	var target_mode := str(skill.get("target", "enemy"))
	if target_mode == "all":
		if request.size() != 3:
			return _reject("invalid_status_skill_request")
		# 行動不能はMP不足に置き換えず、claimの取消規則へ渡します。
		if not inspected["eligibility"]["can_act"]:
			return {"ok": true}
		if int(_member(actor).get("mp", 0)) < int(skill["mp_cost"]):
			return _reject("insufficient_mp")
		var all_targets: Array = []
		var teams: Dictionary = _session.snapshot()["teams"]
		for side: String in Order.SIDES:
			for member: Dictionary in teams[side]:
				if member["alive"] and not member["fled"]:
					var key := {"side": side, "id": member["identity"]["id"]}
					all_targets.append({"target": key, "resistance": _resistance(key, skill["status_effect"])})
		if all_targets.is_empty():
			return _reject("target_not_alive")
		return {
			"ok": true,
			"target_mode": "all",
			"mp_cost": int(skill["mp_cost"]),
			"effect": skill["status_effect"],
			"targets": all_targets
		}
	if request.size() != 4 or not request.has("target"):
		return _reject("invalid_status_skill_request")
	# 行動不能はMP不足に置き換えず、claimの取消規則へ渡します。
	if not inspected["eligibility"]["can_act"]:
		return {"ok": true}
	var target: Variant = request["target"]
	if not Order.valid_key(target) or target["side"] == actor["side"]:
		return _reject("target_not_enemy")
	var victim := _member(target)
	if victim.is_empty():
		return _reject("actor_missing")
	if not victim["alive"] or victim["fled"]:
		return _reject("target_not_alive")
	if int(_member(actor).get("mp", 0)) < int(skill["mp_cost"]):
		return _reject("insufficient_mp")
	return {
		"ok": true,
		"target_mode": "enemy",
		"mp_cost": int(skill["mp_cost"]),
		"effect": skill["status_effect"],
		"resistance": _resistance(target, skill["status_effect"])
	}


# {
#   責務: [_resistance: 相手の、付ける状態への耐性名を返します]
#   処理: [1: 正規化した状態IDでstatus_resistancesを引き、無ければresistances、それも無ければnormalにします]
#   引数: [
#     target: 相手のside/id（Dictionary）
#     effect: 付ける状態の定義（Dictionary）
#   ]
#   戻り値: [result: 耐性名（String）]
# }
func _resistance(target: Dictionary, effect: Dictionary) -> String:
	var id := Effects.normalized_id(effect.get("id", ""))
	var status_map: Dictionary = _resistances.get(target["side"], {}).get(target["id"], {})
	if status_map.has(id):
		return str(status_map[id])
	var elem_map: Dictionary = _element_resistances.get(target["side"], {}).get(target["id"], {})
	if elem_map.has(id):
		return str(elem_map[id])
	return "normal"


# {
#   責務: [_member: 最新のsnapshotから指定の参加者を探します]
#   処理: [1: 指定陣営でidが一致する参加者を返します]
#   引数: [key: side/id（Dictionary）]
#   戻り値: [result: 参加者の辞書。なければ空（Dictionary）]
# }
func _member(key: Dictionary) -> Dictionary:
	for member: Dictionary in _session.snapshot()["teams"][key["side"]]:
		if member["identity"]["id"] == key["id"]:
			return member
	return {}


# {
#   責務: [_reject: 状態付与の行動の失敗を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否の理由（String）]
#   戻り値: [result: ok=falseとreasonの辞書（Dictionary）]
# }
func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
