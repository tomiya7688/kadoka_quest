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
#     2: 表の各行は、_row_acceptedで正しいと判定されたものだけを残します。min_qty/max_qtyが指定された行は個数範囲も保持します
#     3: fixedは、_fixed_acceptedで正しいと判定された報酬だけを残します
#     4: goldは、_gold_acceptedで正しいと判定された金額だけを残します。上限を超える行は除きます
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
				if _row_accepted(row):
					var entry := {"item_id": row["item_id"], "chance": float(row["chance"])}
					if row.has("min_qty") or row.has("max_qty"):
						var min_qty := int(row.get("min_qty", 1))
						var max_qty := int(row.get("max_qty", min_qty))
						entry["min_qty"] = min_qty
						entry["max_qty"] = max_qty
					rows.append(entry)
			tables[species_id] = rows
	# 固定報酬の個数を正の整数へ統一し、戦闘報酬の計算へ渡します。
	var fixed: Array = []
	var raw_fixed: Variant = document.get("fixed", [])
	if raw_fixed is Array:
		for reward: Variant in raw_fixed:
			if _fixed_accepted(reward):
				fixed.append({"item_id": reward["item_id"], "amount": int(reward["amount"])})
	# 金額は、種族idが空でなく有限で小数部のない1以上の数で、上限以下のものだけ残します。上限の比較は整数へ変換する前にfloatで行います。
	var gold := {}
	var raw_gold: Variant = document.get("gold", {})
	if raw_gold is Dictionary:
		for species_id: Variant in raw_gold:
			var amount: Variant = raw_gold[species_id]
			if _gold_accepted(species_id, amount):
				gold[species_id] = int(amount)
	return {"tables": tables, "fixed": fixed, "gold": gold}


# {
#   責務: [issues: ドロップ表の文書のうち、parseが除く不正な部分の場所を返します。正しい文書では空の配列を返します。項目が無いことは不正にしません]
#   処理: [
#     1: tablesが辞書でなければ"tables"、種族の値が配列でなければ"tables.種族"、行が不正なら"tables.種族[番号]"を加えます
#     2: fixedが配列でなければ"fixed"、報酬が不正または個数が整数でなければ"fixed[番号]"を加えます。個数の小数はparseでは切り捨てて受け入れますが、ここでは不正とします
#     3: goldが辞書でなければ"gold"、金額が不正なら"gold.種族"を加えます
#   ]
#   引数: [document: drops.jsonの内容（Dictionary）]
#   戻り値: [result: 不正な場所を表す文字列の配列（Array）。正しい時は空]
# }
static func issues(document: Dictionary) -> Array:
	# 不正な場所を、tables・fixed・goldの順に集めます。項目ごとに無いことは不正にしません。
	var found: Array = []
	# tablesは、項目が無い時は検査しません。値が辞書でなければ、表全体を1つの場所として記録します。
	if document.has("tables"):
		var raw_tables: Variant = document["tables"]
		if not raw_tables is Dictionary:
			found.append("tables")
		else:
			# 種族の値が配列でなければ、その種族の行は読めないため種族の場所を記録し、次の種族へ進みます。
			for species_id: Variant in raw_tables:
				var raw_rows: Variant = raw_tables[species_id]
				if not raw_rows is Array:
					found.append("tables." + str(species_id))
					continue
				# 行は1つずつ_row_acceptedで検査し、parseが除く行の番号を記録します。
				for index in raw_rows.size():
					if not _row_accepted(raw_rows[index]):
						found.append("tables.%s[%d]" % [str(species_id), index])
	# fixedは、固定の報酬の一覧です。個数の小数は、parseでは切り捨てて残しますが、ここでは不正として記録します。所持品の個数は整数だけを扱うため、切り捨てと実際の個数がずれる値を見せるためです。
	if document.has("fixed"):
		var raw_fixed: Variant = document["fixed"]
		if not raw_fixed is Array:
			found.append("fixed")
		else:
			for index in raw_fixed.size():
				if _fixed_invalid(raw_fixed[index]):
					found.append("fixed[%d]" % index)
	# goldは、種族ごとの金額の辞書です。金額が_gold_acceptedで不正な種族の場所を記録します。
	if document.has("gold"):
		var raw_gold: Variant = document["gold"]
		if not raw_gold is Dictionary:
			found.append("gold")
		else:
			for species_id: Variant in raw_gold:
				if not _gold_accepted(species_id, raw_gold[species_id]):
					found.append("gold." + str(species_id))
	return found


# {
#   責務: [_row_accepted: ドロップ表の1行が、戦闘の抽選に使える正しい行かを判定します]
#   処理: [
#     1: 行が辞書で、item_idが空でない文字列であることを確認します
#     2: chanceがint・floatのいずれかで0より大きいことを確認します
#     3: min_qtyとmax_qtyが指定されている場合は、どちらも有限な1以上の整数でmin_qty <= max_qtyであることを確認します
#   ]
#   引数: [row: 表の1行（Variant）]
#   戻り値: [result: 使える行ならtrue、不正ならfalse（bool）]
# }
static func _row_accepted(row: Variant) -> bool:
	# 辞書でない行は、item_idとchanceを取り出せないため、ここで不正とします。
	if not row is Dictionary:
		return false
	var item_id: Variant = row.get("item_id")
	var chance: Variant = row.get("chance")
	# item_idは空でない文字列だけを正しいとします。chanceはintかfloatで、0より大きい値だけを正しいとします。
	if not (item_id is String and not item_id.is_empty() and (chance is int or chance is float) and float(chance) > 0.0):
		return false
	if not is_finite(float(chance)):
		return false
	var has_min: bool = row.has("min_qty")
	var has_max: bool = row.has("max_qty")
	if not has_min and not has_max:
		return true
	var min_qty := 1
	if has_min:
		var raw_min: Variant = row.get("min_qty")
		if not _is_positive_int(raw_min):
			return false
		min_qty = int(raw_min)
	var max_qty := min_qty
	if has_max:
		var raw_max: Variant = row.get("max_qty")
		if not _is_positive_int(raw_max):
			return false
		max_qty = int(raw_max)
	return max_qty >= min_qty


# {
#   責務: [_is_positive_int: 値が有限で小数部のない1以上の数値かを判定します]
#   処理: [1: int・floatかつ有限で小数部がなく1以上であるかを返します]
#   引数: [value: 判定対象の値（Variant）]
#   戻り値: [result: 1以上の整数値ならtrue（bool）]
# }
static func _is_positive_int(value: Variant) -> bool:
	return (
		(value is int or value is float)
		and is_finite(float(value))
		and float(value) == floorf(float(value))
		and float(value) >= 1.0
	)


# {
#   責務: [_fixed_accepted: 固定の報酬が、parseで受け入れる正しい報酬かを判定します]
#   処理: [
#     1: 報酬が辞書で、item_idが空でない文字列であることを確認します
#     2: amountがint・floatのいずれかで、int変換後に1以上であることを確認します。小数は切り捨ててから判定します
#   ]
#   引数: [reward: 固定の報酬の1件（Variant）]
#   戻り値: [result: parseで受け入れるならtrue、不正ならfalse（bool）]
# }
static func _fixed_accepted(reward: Variant) -> bool:
	# 辞書でない報酬は、item_idとamountを取り出せないため、ここで不正とします。
	if not reward is Dictionary:
		return false
	var item_id: Variant = reward.get("item_id")
	var amount: Variant = reward.get("amount")
	# amountは、intかfloatで、小数を切り捨てたint変換後に1以上の時だけ正しいとします。0.5のような値は0になるため、ここで除かれます。
	return item_id is String and not item_id.is_empty() and (amount is int or amount is float) and int(amount) > 0


# {
#   責務: [_fixed_invalid: 固定の報酬が検査で不正とみなされるかを判定します。parseが受け入れる報酬でも、個数が整数でなければ不正です]
#   処理: [
#     1: _fixed_acceptedが偽なら不正とします
#     2: amountが小数部を持つ時は不正とします
#   ]
#   引数: [reward: 固定の報酬の1件（Variant）]
#   戻り値: [result: 不正ならtrue、正しいならfalse（bool）]
# }
static func _fixed_invalid(reward: Variant) -> bool:
	# parseで除かれる報酬は、検査でも必ず不正とします。
	if not _fixed_accepted(reward):
		return true
	# 小数部がある個数は、parseでは切り捨てて残ります。所持品の個数は整数だけを扱うため（docs/GDScript所持品設計.md）、ここでは不正として記録します。
	var amount: float = float(reward["amount"])
	return amount != floorf(amount)


# {
#   責務: [_gold_accepted: 種族ごとの所持金が、parseで受け入れる正しい金額かを判定します]
#   処理: [
#     1: 種族idが空でない文字列で、金額がint・floatのいずれかであることを確認します
#     2: 金額が有限で、小数部がなく、1以上で所持金の上限MAX_GOLD以下であることを確認します
#   ]
#   引数: [
#     species_id: 種族ID（Variant）
#     amount: 金額（Variant）
#   ]
#   戻り値: [result: 正しい金額ならtrue、不正ならfalse（bool）]
# }
static func _gold_accepted(species_id: Variant, amount: Variant) -> bool:
	# 種族idは空でない文字列で、金額はintかfloatの時だけ、後の金額の検査へ進みます。
	# 非有限値（NaN・無限大）は、小数部と範囲の比較より先に除きます。上限は所持品契約のMAX_GOLDを使い、二重に書きません。
	return (
		species_id is String
		and not species_id.is_empty()
		and (amount is int or amount is float)
		and is_finite(float(amount))
		and float(amount) == floorf(float(amount))
		and float(amount) >= 1.0
		and float(amount) <= float(Contract.MAX_GOLD)
	)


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
