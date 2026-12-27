# {
#   責務: [location_recovery: 立てなくなった保存位置の代わりに、同じ地図で近くの立てるマスを決めます。ファイルは読みません。]
#   フィールド: []
# }
extends RefCounted
## 立てなくなった保存位置の代わりに、同じ地図で近くの立てるマスを決めます。ファイルは読みません。

const Rules = preload("res://engine/field_engine.gd")
# 位置を移した時に利用者へ出す1行の知らせ。読込と復活の両方で使います。
const NOTICE := "通れなくなった位置のため、近くのマスへ移しました。"
# 4方向の移動量。上・下・左・右の順で広げます（並べ順には影響しません）。
const STEPS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]


# {
#   責務: [find: 立てない保存位置の代わりに、startから歩いて届く立てるマスを、決まった順で1つ選びます]
#   処理: [
#     1: startが立てるマスか確かめ、立てなければ代わりのマスは無いものとして失敗を返します
#     2: startから幅優先で広げ、歩いて届くマスを集めます。踏むと別の地図へ移るマスは候補にせず、そこから先へも広げません
#     3: 保存位置を地図の範囲内に丸めてから、縦横の距離の合計が小さい順、同じ距離なら y が小さい（上）順、次に x が小さい（左）順で最初のマスを選びます
#   ]
#   引数: [
#     world: 地図定義（Dictionary）
#     blocks: ブロック定義（Dictionary）
#     x: 保存位置のX座標（int）
#     y: 保存位置のY座標（int）
#   ]
#   戻り値: [result: 成功なら{ok:true, x, y}、候補が無い時は{ok:false, error:"no_recovery_tile", message}（Dictionary）]
# }
static func find(world: Dictionary, blocks: Dictionary, x: int, y: int) -> Dictionary:
	var rules = Rules.new(world, blocks)
	var start: Dictionary = world.get("start", {})
	var origin := Vector2i(int(start.get("x", -1)), int(start.get("y", -1)))
	# 開始位置に立てない地図では、どのマスも歩いて届かないため代わりを決めません。
	if rules.resolve_player_move(origin.x, origin.y, 0, 0, "front", [], [])["kind"] != "moved":
		return {"ok": false, "error": "no_recovery_tile", "message": "地図の開始位置に立てません。"}
	# 開始位置から歩いて届くマスを、幅優先で集めます。
	var queue: Array[Vector2i] = [origin]
	var seen := {origin: true}
	var reachable: Array[Vector2i] = []
	var head := 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		# 踏むと別の地図へ移るマスは、候補にも通り道にもしません。開始位置だけは入口なので通します。
		var transition := rules.step_transition_at(cell.x, cell.y) != null
		if transition and cell != origin:
			continue
		if not transition:
			reachable.append(cell)
		for step: Vector2i in STEPS:
			var next := cell + step
			if seen.has(next):
				continue
			seen[next] = true
			if rules.resolve_player_move(cell.x, cell.y, step.x, step.y, "front", [], [])["kind"] == "moved":
				queue.append(next)
	if reachable.is_empty():
		return {"ok": false, "error": "no_recovery_tile", "message": "近くに立てるマスがありません。"}
	# 範囲外の保存位置は範囲の端へ丸めます。どの候補にも同じ量が足されるため、選ばれるマスは変わりません。
	var target := Vector2i(
		clampi(x, 0, int(world["width"]) - 1),
		clampi(y, 0, int(world["height"]) - 1),
	)
	var best := reachable[0]
	var best_distance := _distance(best, target)
	for cell: Vector2i in reachable:
		var distance := _distance(cell, target)
		# 距離が同じ時は、上（yが小さい）、次に左（xが小さい）を選びます。
		if (
			distance < best_distance
			or (distance == best_distance and (cell.y < best.y or (cell.y == best.y and cell.x < best.x)))
		):
			best = cell
			best_distance = distance
	return {"ok": true, "x": best.x, "y": best.y}


# {
#   責務: [_distance: 2つのマスの縦横の距離の合計を求めます]
#   処理: [1: x と y の差の絶対値を足します]
#   引数: [
#     from: 比べる元のマス（Vector2i）
#     to: 比べる先のマス（Vector2i）
#   ]
#   戻り値: [result: 縦横の距離の合計（int）]
# }
static func _distance(from: Vector2i, to: Vector2i) -> int:
	return absi(from.x - to.x) + absi(from.y - to.y)
