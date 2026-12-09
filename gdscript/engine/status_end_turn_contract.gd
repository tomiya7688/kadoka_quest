# {
#   責務: [status_end_turn_contract: ターン終了時の状態異常ダメージを最新HPと状態一覧から非破壊で予測します]
#   フィールド: []
# }
extends RefCounted

const Numbers = preload("res://engine/stat_numbers.gd")
const Effects = preload("res://engine/status_effect_contract.gd")
const BLEEDING_ID := "bleeding"
const BLEEDING_RATIO := 0.02


# {
#   責務: [quote_end_turn: 状態を一覧の順に適用した場合の各ダメージ・合計・残HPを予測し、入力を変更しません]
#   処理: [
#     1: 要求キー・現在HP・最大HP・状態一覧全体を検証します
#     2: 出血だけを一覧順に適用し、各ダメージを残HPまでに制限して、HPが0になった時点で止めます
#   ]
#   引数: [request: current_hp/max_hp/status_effectsだけを持つ辞書。HPは0以上の整数値です（Variant）]
#   戻り値: [result: entries（id/requested/dealt）・total・remaining_hpの独立辞書、またはok=false/reasonだけの拒否（Dictionary）]
# }
static func quote_end_turn(request: Variant) -> Dictionary:
	# 毒など未実装の継続効果は省略して成功とせず、出血以外はPythonと同じくダメージ0として保持します。
	if not request is Dictionary:
		return _reject("invalid_end_turn_request")
	for field in request:
		if field not in ["current_hp", "max_hp", "status_effects"]:
			return _reject("unsupported_end_turn_request")
	var current := _integer(request.get("current_hp"))
	var maximum := _integer(request.get("max_hp"))
	if not current["ok"]:
		return _reject("invalid_end_turn_hp")
	if not maximum["ok"]:
		return _reject("invalid_end_turn_max_hp")
	if not Effects.valid_effects(request.get("status_effects")):
		return _reject("invalid_status_effects")
	# Python end_turn_status_damageと同じく、最大HPは最低1として2%を切り捨てます。
	var damage := maxi(1, int(float(maxi(1, maximum["value"])) * BLEEDING_RATIO))
	var hp: int = current["value"]
	var entries: Array = []
	var total := 0
	for effect in request["status_effects"]:
		if hp <= 0:
			break
		if Effects.effect_id(effect) != BLEEDING_ID:
			continue
		var dealt := mini(hp, damage)
		hp -= dealt
		total += dealt
		entries.append({"id": BLEEDING_ID, "requested": damage, "dealt": dealt})
	return {"ok": true, "scope": "status_end_turn_quote", "entries": entries, "total": total, "remaining_hp": hp}


# {
#   責務: [_integer: HP候補を0以上かつJSON整数精度内の整数値に限定します]
#   処理: [1: bool・文字列・小数部分・非有限値・精度超過を拒否します]
#   引数: [value: 現在HPまたは最大HPの候補（Variant）]
#   戻り値: [result: ok=trueとvalue、または拒否のok=false（Dictionary）]
# }
static func _integer(value: Variant) -> Dictionary:
	if not (value is int or value is float):
		return {"ok": false}
	var converted := Numbers.integer_value(value)
	if not converted["ok"] or float(converted["value"]) != float(value) or converted["value"] < 0:
		return {"ok": false}
	return converted


# {
#   責務: [_reject: 予測の失敗を成功と区別できる理由付き辞書へ変換します]
#   処理: [1: ok=falseと拒否理由だけを返します]
#   引数: [reason: 拒否した具体的理由（String）]
#   戻り値: [result: ok=falseとreasonを持つ辞書（Dictionary）]
# }
static func _reject(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
