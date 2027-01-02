# {
#   責務: [hidden_enemy_place: 隠れ敵の初期配置を、並べ替え済みの候補マスと抽選の乱数値から組み立てる純粋契約です]
#   フィールド: []
# }
# 設計書: docs/GDScript隠れ敵出現契約.md
extends RefCounted

const Contract = preload("res://engine/hidden_enemy_contract.gd")


# {
#   責務: [place: 隠れ敵の初期配置を、Python版のresetと同じ順・同じ式で作ります]
#   処理: [
#     1: 出現候補が無ければ空を返します
#     2: 候補マスの先頭から、数の上限と候補数の小さい方だけを枠として順に処理します
#     3: 枠ごとに出現抽選を行い、出現したらフィールドAIを選び、x・y・spawn・ai・向き・次の移動時刻を持つ辞書を作ります
#     4: 乱数は枠ごとに渡された値を使い、引数以外から引きません
#   ]
#   引数: [
#     world: 地図の定義（Dictionary）
#     flags: 進行フラグ（Dictionary）
#     shuffled_tiles: 乱数で並べ替えた候補マスの [x, y] の並び（Array）
#     now: 現在時刻（int）
#     wander_interval_ms: 徘徊の間隔（int）
#     slot_rolls: 枠ごとの pop・pick・level を持つ辞書の並び（Array）
#     ai_rolls: 枠ごとのフィールドAI抽選の乱数値の並び（Array）
#     species_ai_weights: 種族IDから重み表への辞書（Dictionary）
#   ]
#   戻り値: [result: 隠れ敵の並び。各要素は x・y・spawn・ai・direction・next_move_tick（Array）]
# }
static func place(
	world: Dictionary,
	flags: Dictionary,
	shuffled_tiles: Array,
	now: int,
	wander_interval_ms: int,
	slot_rolls: Array,
	ai_rolls: Array,
	species_ai_weights: Dictionary = {}
) -> Array:
	var monsters: Array = []
	var options: Array = Contract.spawn_options(world, flags)
	if options.is_empty():
		return monsters
	var limit := mini(shuffled_tiles.size(), Contract.population_limit(world))
	var rate: Variant = world.get("pop_rate", 100)
	for index in limit:
		var tile: Variant = shuffled_tiles[index]
		if not tile is Array or tile.size() < 2:
			continue
		var rolls: Dictionary = {}
		if index < slot_rolls.size() and slot_rolls[index] is Dictionary:
			rolls = slot_rolls[index]
		var drawn: Dictionary = Contract.draw_spawn(options, rate, rolls)
		if not drawn["ok"] or drawn["spawn"] == null:
			continue
		var spawn: Dictionary = drawn["spawn"]
		var ai_roll := float(ai_rolls[index]) if index < ai_rolls.size() else 0.0
		var species_id := str(spawn.get("species_id", ""))
		var sources: Array = [
			spawn.get("field_ai_weights"),
			world.get("field_ai_weights"),
			species_ai_weights.get(species_id) if species_ai_weights.has(species_id) else null,
		]
		(
			monsters
			. append(
				{
					"x": int(tile[0]),
					"y": int(tile[1]),
					"spawn": spawn,
					"ai": Contract.choose_field_ai(sources, ai_roll),
					"direction": "front",
					"next_move_tick": now + wander_interval_ms,
				}
			)
		)
	return monsters
