# {
#   責務: [party_item_action: 味方の手番の予約を検査し、claimから生存味方全員の回復、finishへ進めます。所持品の読み書きはしません]
#   フィールド: [_session: 資源と行動予約を所有する戦闘Session（RefCounted）]
# }
# 設計書: docs/GDScript戦闘どうぐ設計.md
extends RefCounted

const HEAL_RATE := 0.2
var _session: RefCounted


# {
#   責務: [_init: 戦闘Sessionへの依存を受け取ります]
#   処理: [1: Sessionの参照を保持します]
#   引数: [session: 行動予約と資源を所有する戦闘Session（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [inspect: 何も消費せずに、道具を使える予約と行動者かを検査します]
#   処理: [
#     1: ticketだけの要求か確認し、味方以外の手番を拒否します
#     2: Sessionで提示中の予約と行動者の実行可否を確認します
#   ]
#   引数: [request: ticketだけを持つ要求（Variant）]
#   戻り値: [result: 使える場合はok、それ以外はok=falseとreason（Dictionary）]
# }
func inspect(request: Variant) -> Dictionary:
	if not request is Dictionary or request.size() != 1 or not request.has("ticket"):
		return _failure("invalid_item_request")
	var checked: Dictionary = _session.inspect_ticket(request["ticket"])
	if not checked["ok"]:
		return checked
	if request["ticket"]["actor"]["side"] != "allies":
		return _failure("item_actor_not_ally")
	# 行動できない予約はclaimで取り消されるため、道具を消費する前に拒否します。
	if not checked["eligibility"]["can_act"]:
		return _failure("item_actor_cannot_act")
	return {"ok": true}


# {
#   責務: [resolve: 予約を一度だけ取得し、生存味方全員を回復して手番を終えます]
#   処理: [
#     1: 予約と行動者を検査して取得します
#     2: 生存味方ごとに最大HPの20%（整数化、最低1）を回復します
#     3: 予約を完了します
#   ]
#   引数: [request: ticketだけを持つ要求（Variant）]
#   戻り値: [result: 実行結果と個体別の実回復量とsession、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	var checked := inspect(request)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "reason": claimed["reason"], "session": claimed["session"]}
	var healed: Array = []
	for member: Dictionary in _session.snapshot()["teams"]["allies"]:
		# HPの加算は生死を見ないため、戦闘不能の味方はここで除きます。
		if not member["alive"]:
			continue
		var amount := maxi(1, int(float(member["stats"]["hp"]) * HEAL_RATE))
		var id: String = member["identity"]["id"]
		var applied: Dictionary = _session.heal({"side": "allies", "id": id}, amount)
		if not applied["ok"]:
			return _failure("action_application_failed")
		healed.append({"id": id, "healed": applied["healed"]})
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failure("action_finish_failed")
	return {"ok": true, "executed": true, "healed": healed, "session": finished["session"]}


# {
#   責務: [_failure: 行動の拒否を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
