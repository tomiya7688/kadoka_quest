# {
#   責務: [status_turn_action: ねむりとまひで番を使えない個体の判定条件を持ち、休んだ番を予約一回で使い終えます。乱数は持ちません]
#   フィールド: [_session: 状態・行動予約を所有する戦闘Session（RefCounted）]
# }
extends RefCounted

const Effects = preload("res://engine/status_effect_contract.gd")
const Cure = preload("res://engine/status_cure_contract.gd")
const SLEEP_ID := "sleep"
const PARALYSIS_ID := "paralysis"
const PARALYSIS_SKIP_CHANCE := 0.25
const WAKE_CHANCE := 2.0 / 3.0
var _session: RefCounted


# {
#   責務: [_init: 更新先のSessionを保持します]
#   処理: [1: 参照だけを設定します]
#   引数: [session: battle_session.gd（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(session: RefCounted) -> void:
	_session = session


# {
#   責務: [blocking_status: 番の持ち主の状態から、番の判定が必要な状態を読みます]
#   処理: [
#     1: 解除できるねむりがあれば、まひより先にねむりを返します。解除できないねむりは番を止めず、まひだけを見ます
#     2: どちらもない場合と状態を持たない戦闘は空文字です
#   ]
#   引数: [actor: 番の持ち主のside/id（Dictionary）]
#   戻り値: [result: "sleep"・"paralysis"・空文字のいずれか（String）]
# }
func blocking_status(actor: Dictionary) -> String:
	var status: Dictionary = _session.status(actor)
	if not status["ok"]:
		return ""
	var effects: Array = status["snapshot"]["status_effects"]
	# 解除できないねむりは、起きられず毎回番を失うので番を止めません。判定はstatus_cure_contractの候補選択に従います。
	var sleep_curable: bool = Cure.select_candidate(effects, SLEEP_ID).get("candidate_index", -1) >= 0
	var found := ""
	for effect: Variant in effects:
		var id: String = Effects.effect_id(effect)
		if id == SLEEP_ID and sleep_curable:
			return SLEEP_ID
		if id == PARALYSIS_ID:
			found = PARALYSIS_ID
	return found


# {
#   責務: [rest: 番の持ち主を休ませて予約を使い終え、ねむりなら番の終わりに目覚めを判定します]
#   処理: [
#     1: ねむりの場合、wake_rollが有限で0以上1未満か先に確かめ、不正なら予約を取らず拒否します
#     2: 予約を取得します。行動できない予約はSessionの取消規則に従います
#     3: ねむりの場合だけ、WAKE_CHANCEの確率でねむりを治します
#     4: 予約を完了します
#   ]
#   引数: [
#     ticket: 提示中の行動予約（Dictionary）
#     status_id: blocking_statusの結果（String）
#     wake_roll: 目覚めの判定値。0以上1未満。ねむり以外では使いません（float）
#   ]
#   戻り値: [result: ok・executed・woke、または理由付き拒否（Dictionary）]
# }
func rest(ticket: Dictionary, status_id: String, wake_roll: float = 0.0) -> Dictionary:
	if status_id != SLEEP_ID and status_id != PARALYSIS_ID:
		return {"ok": false, "reason": "unsupported_rest_status"}
	# 判定値が不正なまま予約を取ると、予約が残って番が進まなくなるため、取得より前に確かめます。
	if status_id == SLEEP_ID and not (is_finite(wake_roll) and wake_roll >= 0.0 and wake_roll < 1.0):
		return {"ok": false, "reason": "invalid_cure_roll"}
	var claimed: Dictionary = _session.claim(ticket)
	if not claimed["ok"]:
		return claimed
	if not claimed["can_execute"]:
		return {"ok": true, "executed": false, "woke": false, "reason": claimed["reason"]}
	var woke := false
	if status_id == SLEEP_ID:
		var cured: Dictionary = _session.apply_status_cure(
			ticket, ticket["actor"], {"cure_chance": WAKE_CHANCE, "roll": wake_roll, "status_id": SLEEP_ID}
		)
		if not cured["ok"]:
			return cured
		woke = cured["cured"]
	var finished: Dictionary = _session.finish(ticket)
	if not finished["ok"]:
		return finished
	return {"ok": true, "executed": true, "woke": woke}
