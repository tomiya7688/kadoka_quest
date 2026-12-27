# {
#   責務: [scout_action: 味方の手番のスカウトを検査し、成功率を求め、予約をclaimからfinishまで一度だけ進めます。成功時は戦闘を勝敗なしで停止します]
#   フィールド: [_session: 行動予約を所有する戦闘Session（RefCounted）]
# }
# 設計書: docs/GDScriptスカウト設計.md
extends RefCounted

const BASE_SCALE := 0.32
const MIN_RATE := 0.02
const MAX_RATE := 0.75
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
#   責務: [target: 今の戦闘で誘える敵を返します]
#   処理: [1: 先頭の立っている敵を選び、その種族の設定がscoutableかつボスでない場合だけ返します]
#   引数: [
#     state: 戦闘Sessionのsnapshot（Dictionary）
#     recruits: 種族idからrecruit設定への辞書（Dictionary）
#   ]
#   戻り値: [result: 誘える敵の個体辞書。誘えなければ空（Dictionary）]
# }
static func target(state: Dictionary, recruits: Dictionary) -> Dictionary:
	for member: Dictionary in state.get("teams", {}).get("enemies", []):
		if not _standing(member):
			continue
		# 設定が無い・型が違う場合は、誘えない側に倒します。
		var recruit: Variant = recruits.get(member["identity"]["species_id"])
		if not recruit is Dictionary:
			return {}
		var scoutable: Variant = recruit.get("scoutable", false)
		var boss: Variant = recruit.get("boss", false)
		if scoutable is bool and scoutable and boss is bool and not boss:
			return member
		return {}
	return {}


# {
#   責務: [success_rate: 味方の攻撃力と敵の能力値・残りHPから、スカウトの成功率を求めます]
#   処理: [
#     1: 立っている味方の攻撃力を合計し、敵の（攻撃力+守備力+最大HP）で割って0.32を掛けます
#     2: (2 - 残りHP/最大HP)を掛け、2%から75%の間に収めます
#   ]
#   引数: [
#     allies: 味方の個体辞書の配列（Array）
#     enemy: 対象の敵の個体辞書（Dictionary）
#   ]
#   戻り値: [result: 0.02以上0.75以下の成功率（float）]
# }
static func success_rate(allies: Array, enemy: Dictionary) -> float:
	var attack := 0
	# statsは開始時の値です。能力を上げ下げする特技の倍率は別に持つため、ここには含まれません。
	for member: Dictionary in allies:
		if _standing(member):
			attack += int(member["stats"]["attack"])
	var stats: Dictionary = enemy["stats"]
	var power := maxi(1, int(stats["attack"]) + int(stats["defense"]) + int(stats["hp"]))
	var base := float(attack) / float(power) * BASE_SCALE
	var remaining := float(enemy["hp"]) / float(maxi(1, int(stats["hp"])))
	return clampf(base * (2.0 - remaining), MIN_RATE, MAX_RATE)


# {
#   責務: [inspect: 何も消費せずに、スカウトできる予約・行動者・対象かを検査します]
#   処理: [
#     1: ticketと任意のrollだけの要求か確認し、味方以外の手番と行動できない予約を拒否します
#     2: 誘える敵がいなければ拒否し、いれば対象と成功率を返します
#   ]
#   引数: [
#     request: ticketを持つ要求（Variant）
#     recruits: 種族idからrecruit設定への辞書（Dictionary）
#   ]
#   戻り値: [result: ok・target_id・rate、またはok=falseとreason（Dictionary）]
# }
func inspect(request: Variant, recruits: Dictionary) -> Dictionary:
	if (
		not request is Dictionary
		or not request.has("ticket")
		or request.size() > 2
		or (request.size() == 2 and not request.has("roll"))
	):
		return _failure("invalid_scout_request")
	var checked: Dictionary = _session.inspect_ticket(request["ticket"])
	if not checked["ok"]:
		return checked
	if request["ticket"]["actor"]["side"] != "allies":
		return _failure("scout_actor_not_ally")
	if not checked["eligibility"]["can_act"]:
		return _failure("scout_actor_cannot_act")
	# 誘えない相手には予約を取得しないため、番は消費されません。
	var state: Dictionary = _session.snapshot()
	var enemy := target(state, recruits)
	if enemy.is_empty():
		return _failure("scout_target_unavailable")
	return {"ok": true, "target_id": enemy["identity"]["id"], "rate": success_rate(state["teams"]["allies"], enemy)}


# {
#   責務: [resolve: 予約を一度だけ取得し、乱数1回でスカウトの成否を決めて手番を終えます]
#   処理: [
#     1: 要求のrollが0以上1以下の数値であることと、予約・行動者・対象を検査します
#     2: 予約を取得し、rollが成功率より小さければ成功とします
#     3: 予約を完了し、成功なら戦闘を勝敗なしで停止します
#   ]
#   引数: [
#     request: ticketと、0以上1以下の数値rollを持つ要求（Variant）
#     recruits: 種族idからrecruit設定への辞書（Dictionary）
#   ]
#   戻り値: [result: ok・executed・scouted・target_id・rate・session、または理由付き拒否（Dictionary）]
# }
func resolve(request: Variant, recruits: Dictionary) -> Dictionary:
	if not request is Dictionary or request.size() != 2 or not request.has("roll"):
		return _failure("invalid_scout_request")
	var roll: Variant = request["roll"]
	if not (roll is float or roll is int) or not is_finite(float(roll)) or float(roll) < 0.0 or float(roll) > 1.0:
		return _failure("invalid_scout_roll")
	var checked := inspect(request, recruits)
	if not checked["ok"]:
		return checked
	var claimed: Dictionary = _session.claim(request["ticket"])
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "scouted": false, "reason": claimed["reason"], "session": claimed["session"]}
	var scouted: bool = float(roll) < float(checked["rate"])
	var finished: Dictionary = _session.finish(request["ticket"])
	if not finished["ok"]:
		return _failure("action_finish_failed")
	var result := {
		"ok": true,
		"executed": true,
		"scouted": scouted,
		"target_id": checked["target_id"],
		"rate": checked["rate"],
		"session": finished["session"],
	}
	if scouted:
		var stopped: Dictionary = _session.stop_by_scout()
		if not stopped["ok"]:
			return _failure("scout_stop_failed")
		result["session"] = stopped["session"]
	return result


# {
#   責務: [_standing: 個体が戦闘に立っているかを返します]
#   処理: [1: 生存していて逃げていなければ真にします]
#   引数: [member: 個体辞書（Dictionary）]
#   戻り値: [result: 立っていれば真（bool）]
# }
static func _standing(member: Dictionary) -> bool:
	return bool(member.get("alive", false)) and not bool(member.get("fled", false))


# {
#   責務: [_failure: 行動の拒否を理由付き辞書にします]
#   処理: [1: ok=falseと理由を返します]
#   引数: [reason: 拒否理由（String）]
#   戻り値: [result: ok=falseとreason（Dictionary）]
# }
func _failure(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
