# {
#   責務: [drop_table: 戦闘の勝利時に入るドロップ表と固定の報酬を、data/items/drops.jsonから読み込む純粋な処理です。読めない場合は空の表を返し、戦闘を止めません]
#   フィールド: []
# }
# 設計書: docs/GDScript戦闘どうぐ設計.md
extends RefCounted

const DROPS_PATH := "data/items/drops.json"
# 所持金の上限は所持品の契約と同じ値を使い、二重に書きません。
const Contract = preload("res://engine/inventory_contract.gd")


# {
#   責務: [parse: ドロップ表の文書を読み、不正な行を無視した表と固定の報酬を返します。例外は出しません]
#   処理: [
#     1: tablesの種族ごとに、配列の表だけを残します
#     2: 表の各行は、辞書でitem_idが空でなくchanceが0より大きいものだけを残します
#     3: fixedは、辞書でitem_idが空でなくamountが1以上のものだけを残します
#     4: goldは、種族idが空でなく有限で小数部のない1以上の数で、所持金の上限（inventory_contractのMAX_GOLD）以下のものだけを残します。上限を超える行は除きます
#   ]
#   引数: [document: drops.jsonの内容（Dictionary）]
#   戻り値: [result: tables（種族idから行の配列への辞書）、fixed（item_idとamountの配列）、gold（種族idから所持金（int）への辞書）を持つDictionary]
# }
static func parse(document: Dictionary) -> Dictionary:
	# 種族ごとの不正な設定を除外し、ほかの種族の有効なドロップ表を利用できるようにします。
	var tables := {}
	var raw_tables: Variant = document.get("tables", {})
	if raw_tables is Dictionary:
		for species_id: Variant in raw_tables:
			var raw_rows: Variant = raw_tables[species_id]
			if not species_id is String or not raw_rows is Array:
				continue
			var rows: Array = []
			for row: Variant in raw_rows:
				if not row is Dictionary:
					continue
				var item_id: Variant = row.get("item_id")
				var chance: Variant = row.get("chance")
				if item_id is String and not item_id.is_empty() and (chance is int or chance is float) and float(chance) > 0.0:
					rows.append({"item_id": item_id, "chance": float(chance)})
			tables[species_id] = rows
	# 固定報酬の個数を正の整数へ統一し、戦闘報酬の計算へ渡します。
	var fixed: Array = []
	var raw_fixed: Variant = document.get("fixed", [])
	if raw_fixed is Array:
		for reward: Variant in raw_fixed:
			if not reward is Dictionary:
				continue
			var item_id: Variant = reward.get("item_id")
			var amount: Variant = reward.get("amount")
			if item_id is String and not item_id.is_empty() and (amount is int or amount is float) and int(amount) > 0:
				fixed.append({"item_id": item_id, "amount": int(amount)})
	# 金額は、種族idが空でなく有限で小数部のない1以上の数で、上限以下のものだけ残します。上限の比較は整数へ変換する前にfloatで行います。
	var gold := {}
	var raw_gold: Variant = document.get("gold", {})
	if raw_gold is Dictionary:
		for species_id: Variant in raw_gold:
			var amount: Variant = raw_gold[species_id]
			if (
				species_id is String
				and not species_id.is_empty()
				and (amount is int or amount is float)
				and is_finite(float(amount))
				and float(amount) == floorf(float(amount))
				and float(amount) >= 1.0
				and float(amount) <= float(Contract.MAX_GOLD)
			):
				gold[species_id] = int(amount)
	return {"tables": tables, "fixed": fixed, "gold": gold}


# {
#   責務: [load_file: ドロップ表のJSONファイルを読み、表と固定の報酬を返します。ファイルが無い・JSONが不正な場合は空の表を返します]
#   処理: [
#     1: ファイルが無ければ空の表と空の固定報酬を返します
#     2: JSONとして解析できなければ空の表と空の固定報酬を返します
#     3: 解析できた文書をparseへ渡します
#   ]
#   引数: [path: drops.jsonのパス（String）]
#   戻り値: [result: tables、fixed、goldを持つDictionary（parseと同じ形）]
# }
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"tables": {}, "fixed": [], "gold": {}}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return {"tables": {}, "fixed": [], "gold": {}}
	return parse(parsed)
