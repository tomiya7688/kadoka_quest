# {
#   責務: [battle_attack_boost_state: 戦闘の個体ごとの攻撃倍率を持ちます。期間・MP・行動予約は扱いません]
#   フィールド: [
#     _by_id: 陣営と個体IDごとの倍率。1が強化なしです（Dictionary）
#     _last_ticket: 直近に付与へ使った行動票の独立コピー（Dictionary）
#   ]
# }
extends RefCounted

var _by_id: Dictionary = {"allies": {}, "enemies": {}}
var _last_ticket: Dictionary = {}


# {
#   責務: [_init: 全参加者の倍率を1で用意します]
#   処理: [1: 陣営ごとの個体IDへ倍率1を割り当てます]
#   引数: [by_id: Sessionが持つ陣営と個体IDの索引（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _init(by_id: Dictionary) -> void:
	for side: String in _by_id:
		for id: String in by_id[side]:
			_by_id[side][id] = 1.0


# {
#   責務: [snapshot: 全参加者の倍率を独立コピーで返します]
#   処理: [1: 陣営別の倍率を複製します]
#   引数: []
#   戻り値: [result: teamsのside/id別倍率とscope=battle_attack_boost_only（Dictionary）]
# }
func snapshot() -> Dictionary:
	return {"teams": _by_id.duplicate(true), "scope": "battle_attack_boost_only"}


# {
#   責務: [multiplier: 指定した参加者の倍率を返します]
#   処理: [1: 陣営と個体IDで読み取り、不明な参加者は1にします]
#   引数: [key: 参加者のside/id（Dictionary）]
#   戻り値: [result: 攻撃倍率（float）]
# }
func multiplier(key: Dictionary) -> float:
	return _by_id.get(key.get("side"), {}).get(key.get("id"), 1.0)


# {
#   責務: [apply: 一予約一回だけ、今の倍率と新しい倍率の大きい方を残します]
#   処理: [1: 同じ行動票の再送を拒否し、倍率を大きい方へ更新して行動票を記録します]
#   引数: [
#     ticket: Sessionが照合済みの取得済み行動票（Dictionary）
#     target: 存在を確認済みの対象のside/id（Dictionary）
#     value: 検証済みの正の倍率（float）
#   ]
#   戻り値: [result: 更新前後の倍率previous/multiplier、または理由付き拒否（Dictionary）]
# }
func apply(ticket: Dictionary, target: Dictionary, value: float) -> Dictionary:
	if ticket == _last_ticket:
		return {"ok": false, "reason": "attack_multiplier_already_applied"}
	var previous := multiplier(target)
	_by_id[target["side"]][target["id"]] = maxf(previous, value)
	_last_ticket = ticket.duplicate(true)
	return {"ok": true, "previous": previous, "multiplier": multiplier(target)}


# {
#   責務: [consume: 物理攻撃で使った参加者の倍率を1へ戻します]
#   処理: [1: 指定した参加者の倍率を1にします]
#   引数: [key: Sessionが照合済みの行動者のside/id（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func consume(key: Dictionary) -> void:
	_by_id[key["side"]][key["id"]] = 1.0
