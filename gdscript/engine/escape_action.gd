# {
#   責務: [escape_action: 味方の手番の逃走を検査し、成否を判定して予約をclaimからfinishまで一度だけ進めます。成功時は戦闘を勝敗なしで停止します]
#   フィールド: [_session: 行動予約を所有する戦闘Session（RefCounted）]
# }
# 設計書: docs/GDScript戦闘にげる設計.md
extends RefCounted

const SUCCESS_RATE := 0.7
var _session: RefCounted


# {
#   責務: [_init: 戦闘Sessionへの依存を受け取ります]
#   処理: [1: Sessionの参照を保持します]
#   引数: [session: 行動予約を所有する戦闘Session（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [inspect: 何も消費せずに、逃げられる予約と行動者かを検査します]
#   処理: [
#     1: ticketと任意のrollだけの要求か確認し、味方以外の手番を拒否します
#     2: Sessionで提示中の予約と行動者の実行可否を確認します
#   ]
#   引数: [request: ticketを持つ要求（Variant）]
#   戻り値: [result: 逃げられる場合はok、それ以外はok=falseとreason（Dictionary）]
# }
func inspect(request: Variant) -> Dictionary:
	if (
		not request is Dictionary
		or not request.has("ticket")
		or request.size() > 2
		or (request.size() == 2 and not request.has("roll"))
	):
		return _failure("invalid_escape_request")
	var checked: Dictionary = _session.inspect_ticket(request["ticket"])
	if not checked["ok"]:
		return checked
	if request["ticket"]["actor"]["side"] != "allies":
		return _failure("escape_actor_not_ally")
	# 行動できない予約はclaimで取り消されるため、乱数を使う前に拒否します。
	if not checked["eligibility"]["can_act"]:
		return _failure("escape_actor_cannot_act")
	return {"ok": true}


# {
#   責務: [resolve: 予約を一度だけ取得し、乱数1回で逃走の成否を決めて手番を終えます]
#   処理: [
#     1: 要求のrollが0以上1未満の数値であることと、予約・行動者を検査します
#     2: 予約を取得し、roll < 0.7なら成功とします
#     3: 予約を完了し、成功なら戦闘を勝敗なしで停止します
#   ]
#   引数: [request: ticketと、0以上1未満の数値rollを持つ要求（Variant）]
#   戻り値: [result: ok・executed・escaped・session、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant) -> Dictionary:
	if not request is Dictionary or request.size() != 2 or not request.has("roll"):
		return _failure("invalid_escape_request")
	var roll: Variant = request["roll"]
	if not (roll is float or roll is int) or not is_finite(float(roll)) or float(roll) < 0.0 or float(roll) >= 1.0:
		return _failure("invalid_escape_roll")
	var checked := inspect(request)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "escaped": false, "reason": claimed["reason"], "session": claimed["session"]}
	var escaped := float(roll) < SUCCESS_RATE
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failure("action_finish_failed")
	if escaped:
		var stopped: Dictionary = _session.stop_by_escape()
		if not stopped["ok"]:
			return _failure("escape_stop_failed")
		return {"ok": true, "executed": true, "escaped": true, "session": stopped["session"]}
	return {"ok": true, "executed": true, "escaped": false, "session": finished["session"]}


# {
#   責務: [_failure: 行動の拒否を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
