# {
#   責務: [equipment_ledger: 装備の空きの数、選べる装備、売ってよいかを計算します。ファイルは読み書きしません]
#   フィールド: []
# }
# 設計書: docs/GDScript装備変更設計.md
extends RefCounted


# {
#   責務: [definitions: 装備一覧の文書を、装備IDから定義への辞書にします]
#   処理: [1: 形式が合う定義だけを入れます。同じIDは最後の定義を使います（能力値の補正と同じ）]
#   引数: [document: equipment.jsonの内容（Variant）]
#   戻り値: [result: 装備IDから定義への辞書。形式が不正なら空（Dictionary）]
# }
static func definitions(document: Variant) -> Dictionary:
	var result := {}
	if not document is Dictionary or not document.get("equipment") is Array:
		return result
	for entry: Variant in document["equipment"]:
		if entry is Dictionary and entry.get("id") is String and not entry["id"].is_empty():
			result[entry["id"]] = entry
	return result


# {
#   責務: [equipped_id: 個体の記録が持つ装備IDを、文字列で返します]
#   処理: [1: 文字列ならそのまま、null・欠落・他の型は空文字にします]
#   引数: [monster: 個体の記録（Dictionary）]
#   戻り値: [result: 装備ID。未装備は空文字（String）]
# }
static func equipped_id(monster: Dictionary) -> String:
	var id: Variant = monster.get("equipment_id")
	return id if id is String else ""


# {
#   責務: [worn_counts: 装備IDごとに、付けている仲間の数を数えます]
#   処理: [1: 控えを含む全個体の装備IDを数えます。未装備は数えません]
#   引数: [monsters: 個体の記録の並び（Array）]
#   戻り値: [result: 装備IDから数への辞書（Dictionary）]
# }
static func worn_counts(monsters: Array) -> Dictionary:
	var worn := {}
	for monster: Dictionary in monsters:
		var id := equipped_id(monster)
		if not id.is_empty():
			worn[id] = int(worn.get(id, 0)) + 1
	return worn


# {
#   責務: [free_count: 空いている数（所持数 − 付けている仲間の数、0未満は0）を返します]
#   処理: [1: 差を0以上に収めます]
#   引数: [
#     owned: 所持数（int）
#     worn: 付けている仲間の数（int）
#   ]
#   戻り値: [result: 空きの数（int）]
# }
static func free_count(owned: int, worn: int) -> int:
	return maxi(0, owned - worn)


# {
#   責務: [allowed: 種族がその装備を付けられるかを返します。能力値の補正（_select_equipment）と同じ判定です]
#   処理: [1: allowed_species_idsが配列で、種族IDを含む場合だけ付けられます]
#   引数: [
#     definition: 装備の定義（Dictionary）
#     species: 種族ID（String）
#   ]
#   戻り値: [result: 付けられる場合はtrue（bool）]
# }
static func allowed(definition: Dictionary, species: String) -> bool:
	var list: Variant = definition.get("allowed_species_ids", [])
	return list is Array and species in list


# {
#   責務: [blocked_reason: その装備へ付け替えられない理由を返します]
#   処理: [
#     1: 今の装備と同じなら「装備中」です
#     2: 外す以外では、定義・種族の制限・空きの数を順に確かめます
#   ]
#   引数: [
#     all: 装備IDから定義への辞書（Dictionary）
#     species: 種族ID（String）
#     current: 今の装備ID。未装備は空文字（String）
#     target: 付けたい装備ID。外すは空文字（String）
#     owned: 付けたい装備の所持数（int）
#     worn: 付けたい装備を付けている仲間の数（int）
#   ]
#   戻り値: [result: 付け替えられる場合は空文字、できない場合は理由（String）]
# }
static func blocked_reason(all: Dictionary, species: String, current: String, target: String, owned: int, worn: int) -> String:
	if target == current:
		return "装備中"
	if target.is_empty():
		return ""
	if not all.has(target):
		return "装備の定義がありません"
	if not allowed(all[target], species):
		return "この種族は装備できません"
	if free_count(owned, worn) < 1:
		return "空きがありません"
	return ""


# {
#   責務: [choices: 1体に表示する装備の選択肢を作ります]
#   処理: [
#     1: 先頭に「外す」（IDは空文字）を置きます
#     2: 定義の順に、持っている装備と今の装備を並べ、選べない理由を付けます
#     3: 今の装備の定義が無い場合も、IDのまま「装備中」として並べます
#   ]
#   引数: [
#     all: 装備IDから定義への辞書（Dictionary）
#     species: 種族ID（String）
#     current: 今の装備ID。未装備は空文字（String）
#     items: 道具IDごとの所持数（Dictionary）
#     worn: 装備IDごとの付けている仲間の数（Dictionary）
#   ]
#   戻り値: [result: id・current・reason・freeを持つ辞書の並び。reasonが空の行だけを選べます（Array）]
# }
static func choices(all: Dictionary, species: String, current: String, items: Dictionary, worn: Dictionary) -> Array:
	var ids: Array = [""]
	for id: String in all:
		if int(items.get(id, 0)) >= 1 or id == current:
			ids.append(id)
	if not current.is_empty() and not all.has(current):
		ids.append(current)
	var result: Array = []
	for id: String in ids:
		var owned := int(items.get(id, 0))
		var wearing := int(worn.get(id, 0))
		(
			result
			. append(
				{
					"id": id,
					"current": id == current,
					"reason": blocked_reason(all, species, current, id, owned, wearing),
					"free": free_count(owned, wearing),
				}
			)
		)
	return result


# {
#   責務: [sale_reason: 装備中の分を理由に、1個売れない場合の理由を返します]
#   処理: [1: 付けている仲間がいて空きが無ければ、所持数と装備中の数を添えた理由を返します]
#   引数: [
#     owned: 所持数（int）
#     worn: 付けている仲間の数（int）
#   ]
#   戻り値: [result: 売れる場合は空文字、売れない場合は理由（String）]
# }
static func sale_reason(owned: int, worn: int) -> String:
	if worn > 0 and free_count(owned, worn) < 1:
		return "装備中のため売れません（持ち%d・装備中%d）。" % [owned, worn]
	return ""
