# {
#   責務: [battle_rewards: 戦闘の勝利時に入手する道具（敵ごとのドロップ表の抽選と固定の報酬）を、保存せずに計画する純粋ロジックです。]
#   フィールド: [
#     DROP_TABLES: 敵の種族idごとのドロップ表。各行は道具idとドロップ確率（0〜1）。値は仮でバランスは後で決める
#   ]
# }
extends RefCounted

# 仮の値。slimeがりんごを30%で落とします。バランス分析で後から決め直します。
const DROP_TABLES := {"slime": [{"item_id": "apple", "chance": 0.3}]}


# {
#   責務: [seeded_roll: 種を固定した0以上1未満の乱数を返す関数を作り、抽選の結果を再現できるようにします。]
#   処理: [1: 種を設定した乱数生成器を作り、呼ぶたびに次の値を返す関数にします]
#   引数: [seed_value: 乱数の種（int）]
#   戻り値: [result: 呼ぶたびに0以上1未満のfloatを返すCallable]
# }
static func seeded_roll(seed_value: int) -> Callable:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return func() -> float: return rng.randf()


# {
#   責務: [plan: 倒した敵の種族と固定の報酬から、入手する道具の並びを決めます。何も保存しません。]
#   処理: [
#     1: 固定の報酬を、そのままの順で先頭に入れます
#     2: 敵1体ごとに、種族のドロップ表の各行について乱数が確率未満なら1個を入れます
#     3: 表のない種族と、不正な行（道具idが空・確率が0以下）は無視します
#   ]
#   引数: [
#     enemy_species: 倒した敵の種族idの並び（Array）
#     tables: 種族idからドロップ表（Array）への辞書（Dictionary）
#     fixed: 固定の報酬。item_idとamountを持つ辞書の並び（Array）
#     roll: 0以上1以下の乱数を返す関数（Callable）
#   ]
#   戻り値: [result: item_idとamountを持つ辞書の並び（Array）]
# }
static func plan(enemy_species: Array, tables: Dictionary, fixed: Array, roll: Callable) -> Array:
	var gains: Array = []
	for reward: Variant in fixed:
		if reward is Dictionary and not str(reward.get("item_id", "")).is_empty() and int(reward.get("amount", 0)) > 0:
			gains.append({"item_id": str(reward["item_id"]), "amount": int(reward["amount"])})
	for species_id: Variant in enemy_species:
		for row: Variant in tables.get(str(species_id), []):
			if not row is Dictionary or str(row.get("item_id", "")).is_empty() or float(row.get("chance", 0.0)) <= 0.0:
				continue
			# 確率の行ごとに1回だけ乱数を引き、結果を並びの順で決めます。
			if float(roll.call()) < float(row["chance"]):
				gains.append({"item_id": str(row["item_id"]), "amount": 1})
	return gains
