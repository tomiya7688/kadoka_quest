# {
#   責務: [balance_economy: バランス分析のお金の収支を、店・果物・ドロップ表の文書から純粋に計算します。ファイルは読まず、戦闘も行いません]
#   フィールド: []
# }
# 設計書: docs/GDScriptバランス分析設計.md
extends RefCounted
## 買値の最安・売値の最高・回復に使える果物を求め、勝った戦闘の減ったHP割合から収支の行を作ります。

const Shops = preload("res://engine/shop_contract.gd")
const Fruits = preload("res://engine/fruit_catalog.gd")
const Contract = preload("res://engine/balance_analysis_contract.gd")
# 費用の差がこの値以下なら同額とみなします。小数の丸め誤差で道具の順番が変わらないよう、同額は道具IDの昇順で先のものを残すための幅です。
const COST_TIE_TOLERANCE := 1e-9


# {
#   責務: [prices: 店データから、道具ごとの最安の買値と最高の売値を求めます。形が不正な店データは失敗にします]
#   処理: [
#     1: ShopContractで店データ全体を検査し、失敗なら理由を返します
#     2: 店ごとに名前と行の並びを確認し、1つでも不正な店があれば失敗にします。読めない行はShopContractの検査で除かれます
#     3: 店の行ごとに、買値の最小と売値の最大を道具IDごとに集めます
#   ]
#   引数: [document: data/items/shops.jsonの内容（Dictionary）]
#   戻り値: [result: ok=trueと道具IDから買値へのbuy・売値へのsell、失敗時はok=falseとreason（Dictionary）]
# }
static func prices(document: Dictionary) -> Dictionary:
	var checked: Dictionary = Shops.validate(document)
	if not checked["ok"]:
		return {"ok": false, "reason": "shops_invalid:" + str(checked.get("error", "unknown"))}
	var raw_shops: Dictionary = document["shops"]
	for shop_id: Variant in raw_shops:
		var shop: Variant = raw_shops[shop_id]
		# 店の名前と行の並びが無い店は、壊れた文書として分析全体を止めます。黙って0円の店にしないためです。
		if not shop is Dictionary:
			return {"ok": false, "reason": "shop_invalid:" + str(shop_id)}
		var shop_name: Variant = shop.get("name")
		if not shop_name is String or shop_name.is_empty() or not shop.get("items") is Array:
			return {"ok": false, "reason": "shop_invalid:" + str(shop_id)}
	var buy := {}
	var sell := {}
	for shop_id: String in checked["shops"]:
		var rows: Dictionary = checked["shops"][shop_id]["items"]
		for item_id: String in rows:
			var row: Dictionary = rows[item_id]
			if row.has("buy"):
				buy[item_id] = mini(int(buy.get(item_id, row["buy"])), int(row["buy"]))
			if row.has("sell"):
				sell[item_id] = maxi(int(sell.get(item_id, row["sell"])), int(row["sell"]))
	return {"ok": true, "buy": buy, "sell": sell}


# {
#   責務: [fruits: 果物カタログの文書を検査し、回復に使える果物の定義を返します]
#   処理: [1: FruitCatalogのvalidateで検査し、失敗なら理由を返し、成功なら道具IDごとの定義を返します]
#   引数: [document: data/items/fruits.jsonの内容（Dictionary）]
#   戻り値: [result: ok=trueと道具IDごとのitems、失敗時はok=falseとreason（Dictionary）]
# }
static func fruits(document: Dictionary) -> Dictionary:
	var checked: Dictionary = Fruits.validate(document)
	if not checked["ok"]:
		return {"ok": false, "reason": "fruits_invalid:" + str(checked.get("error", "unknown"))}
	return {"ok": true, "items": checked["items"]}


# {
#   責務: [medicines: 薬カタログの文書を検査し、回復に使える薬の定義を返します]
#   処理: [1: FruitCatalogのvalidate_medicinesで検査し、失敗なら理由を返し、成功なら道具IDごとの定義を返します]
#   引数: [document: data/items/medicines.jsonの内容（Dictionary）]
#   戻り値: [result: ok=trueと道具IDごとのitems、失敗時はok=falseとreason（Dictionary）]
# }
static func medicines(document: Dictionary) -> Dictionary:
	var checked: Dictionary = Fruits.validate_medicines(document)
	if not checked["ok"]:
		return {"ok": false, "reason": "medicines_invalid:" + str(checked.get("error", "unknown"))}
	return {"ok": true, "items": checked["items"]}


# {
#   責務: [drop_summary: ドロップ表から、種族ごとの敵1体のお金と、落とす道具の確率×売値の合計を求めます]
#   処理: [
#     1: 表の各行について、確率（1を超える時は1）×平均個数×売値（売値が無い道具は0）を種族ごとに合計します
#     2: お金は読込済みの値を複製して渡します。固定の報酬は確率が無いため、この合計に含めません
#   ]
#   引数: [
#     parsed: DropTable.parseの結果（tables、fixed、goldを持つDictionary）
#     sell: 道具IDから売値への辞書（Dictionary）
#   ]
#   戻り値: [result: goldの種族別お金と、expectedの種族別期待売値（Dictionary）]
# }
static func drop_summary(parsed: Dictionary, sell: Dictionary) -> Dictionary:
	var expected := {}
	var tables: Dictionary = parsed.get("tables", {})
	for species_id: String in tables:
		var total := 0.0
		for row: Dictionary in tables[species_id]:
			# 個数範囲（min_qty〜max_qty）の平均個数を使って期待売値を計算します。未指定なら1個として扱います。
			var min_qty := maxi(1, int(row.get("min_qty", 1)))
			var max_qty := maxi(min_qty, int(row.get("max_qty", min_qty)))
			var avg_qty := float(min_qty + max_qty) * 0.5
			total += minf(float(row["chance"]), 1.0) * avg_qty * float(sell.get(row["item_id"], 0))
		expected[species_id] = total
	return {"gold": parsed.get("gold", {}).duplicate(), "expected": expected}


# {
#   責務: [cheapest_recovery: 減った割合を戻す費用が最も安い果物を、道具IDの昇順で最初のものから選びます]
#   処理: [
#     1: 道具IDを昇順に並べ、買値があり、HPを戻す割合が正の道具だけを候補にします
#     2: 種族の回復率（好物なら好物の率）で、減った割合÷回復率×買値の費用を求めます
#     3: 費用が現在の最安より1e-9を超えて小さい時だけ入れ替えるので、同額（差が1e-9以下）なら道具IDの昇順で先のものが残ります
#   ]
#   引数: [
#     species_id: 自分の種族ID（String）
#     loss_rate: 減った割合の平均（0〜1のfloat）
#     items: 果物カタログのitems（Dictionary）
#     buy: 道具IDから最安の買値への辞書（Dictionary）
#   ]
#   戻り値: [result: item_id（候補がなければ空文字）とcost（費用。候補がなければ0.0）を持つDictionary]
# }
static func cheapest_recovery(species_id: String, loss_rate: float, items: Dictionary, buy: Dictionary) -> Dictionary:
	var best_id := ""
	var best_cost := 0.0
	var ids: Array = items.keys()
	ids.sort()
	for item_id: String in ids:
		if not buy.has(item_id):
			continue
		var rate := float(Fruits.heal_rate_for(items, item_id, species_id)["rate"])
		# HPを戻さない道具（MPだけの薬）は、割合0で0除算になるため候補から外します。
		if rate <= 0.0:
			continue
		var cost := loss_rate / rate * float(buy[item_id])
		# 浮動小数の誤差で同額の道具が入れ替わらないよう、許容幅COST_TIE_TOLERANCEを超えて小さい時だけ入れ替えます。
		if best_id.is_empty() or cost < best_cost - COST_TIE_TOLERANCE:
			best_id = item_id
			best_cost = cost
	return {"item_id": best_id, "cost": best_cost}


# {
#   責務: [outcome_key: レベル・勝者・敗者の組から、集計辞書のキーを作ります]
#   処理: [1: 区切り文字'|'で3つの値をつなぎます。種族IDに'|'は含まれない前提です]
#   引数: [
#     level: レベル（int）
#     species_id: 勝った側の種族ID（String）
#     enemy_id: 負けた側の種族ID（String）
#   ]
#   戻り値: [result: 集計キー（String）]
# }
static func outcome_key(level: int, species_id: String, enemy_id: String) -> String:
	return "%d|%s|%s" % [level, species_id, enemy_id]


# {
#   責務: [add_outcome: 勝った1戦闘を、勝者・敗者・レベルの組の集計へ加えます]
#   処理: [1: 勝数を1増やし、勝者の減った割合を合計へ足します]
#   引数: [
#     outcomes: 集計辞書。キーは outcome_key。更新されます（Dictionary）
#     level: レベル（int）
#     winner: 勝った側の種族ID（String）
#     loser: 負けた側の種族ID（String）
#     loss_rate: 勝者の減ったHP割合（0〜1のfloat）
#   ]
#   戻り値: [result: なし（void）]
# }
static func add_outcome(outcomes: Dictionary, level: int, winner: String, loser: String, loss_rate: float) -> void:
	var key := outcome_key(level, winner, loser)
	var entry: Dictionary = outcomes.get(key, {"wins": 0, "loss_sum": 0.0})
	entry["wins"] = int(entry["wins"]) + 1
	entry["loss_sum"] = float(entry["loss_sum"]) + loss_rate
	outcomes[key] = entry


# {
#   責務: [economy_rows: レベル・自分・敵の組ごとに、勝数・減った割合・お金の収支の行を作ります]
#   処理: [
#     1: 種族IDを昇順にし、レベル（指定順）、自分の種族ID、敵の種族IDの順に、自分と敵が異なる組を回します
#     2: 敵のお金と期待売値を加え、勝ちがあれば減った割合の平均から最安の回復果物と費用を求めます
#     3: 勝ちがなければ割合・回復・収支をnullにし、あれば収支 = お金 + 期待売値 - 回復費用 を求めます
#   ]
#   引数: [
#     levels: レベルの配列（Array）
#     species_ids: 対象の種族ID配列（Array）
#     outcomes: add_outcomeで集計した辞書（Dictionary）
#     prices: priceの結果（buyとsellを持つDictionary）
#     drops: drop_summaryの結果（goldとexpectedを持つDictionary）
#     items: 果物カタログのitems（Dictionary）
#   ]
#   戻り値: [result: economyの行の配列（Array）]
# }
static func economy_rows(
	levels: Array, species_ids: Array, outcomes: Dictionary, prices: Dictionary, drops: Dictionary, items: Dictionary
) -> Array:
	var ids: Array = species_ids.duplicate()
	ids.sort()
	var rows: Array = []
	for level: int in levels:
		for species_id: String in ids:
			for enemy_id: String in ids:
				if enemy_id == species_id:
					continue
				var gold := int(drops["gold"].get(enemy_id, 0))
				var expected := float(drops["expected"].get(enemy_id, 0.0))
				var entry: Dictionary = outcomes.get(outcome_key(level, species_id, enemy_id), {"wins": 0, "loss_sum": 0.0})
				var wins := int(entry["wins"])
				var row := {
					"level": level,
					"species_id": species_id,
					"enemy_species_id": enemy_id,
					"wins": wins,
					"average_hp_loss_rate": null,
					"gold": gold,
					"expected_drop_value": Contract.py_round(expected, 2),
					"recovery_item_id": null,
					"recovery_cost": null,
					"net_gold": null,
				}
				if wins > 0:
					var average := float(entry["loss_sum"]) / float(wins)
					row["average_hp_loss_rate"] = Contract.py_round(average, 4)
					var best := cheapest_recovery(species_id, average, items, prices["buy"])
					var best_id: String = best["item_id"]
					if not best_id.is_empty():
						var cost: float = best["cost"]
						row["recovery_item_id"] = best_id
						row["recovery_cost"] = Contract.py_round(cost, 2)
						row["net_gold"] = Contract.py_round(float(gold) + expected - cost, 2)
				rows.append(row)
	return rows
