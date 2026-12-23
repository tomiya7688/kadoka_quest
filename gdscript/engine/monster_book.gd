# {
#   責務: [monster_book: 図鑑の状態（種族ごとの見た・戦った・仲間にした）の検証・統合と、画面に出す項目の決定を行います。ファイルは読み書きしません]
#   フィールド: [
#     SCHEMA_VERSION: 図鑑ファイルの版（int）
#     FLAGS: 記録の種類の一覧。見た・戦った・仲間にした（Array）
#     HIDDEN_SPECIES: 図鑑に載せない種族ID（Array）
#   ]
# }
# 設計書: docs/GDScriptキャラクター図鑑設計.md
extends RefCounted
## 図鑑の純粋な計算。読み書き・画面・戦闘には触れません。

const SCHEMA_VERSION := 1
const SEEN := "seen"
const BATTLED := "battled"
const ACQUIRED := "acquired"
const FLAGS := [SEEN, BATTLED, ACQUIRED]
const HIDDEN_SPECIES := ["hero"]
const UNKNOWN_LABEL := "？？？"


# {
#   責務: [empty_state: 記録が一つも無い図鑑の状態を作ります]
#   処理: [1: 版と空の種族辞書を入れた辞書を返します]
#   引数: []
#   戻り値: [result: 空の図鑑の状態（Dictionary）]
# }
static func empty_state() -> Dictionary:
	return {"schema_version": SCHEMA_VERSION, "species": {}}


# {
#   責務: [normalize: 読んだ図鑑の文書を検証し、値を真偽値に揃えます。知らない種族IDは消さずに残します]
#   処理: [
#     1: 版を整数として読みます。今より新しい版は読まずに失敗にします
#     2: species辞書の各値を、見た・戦った・仲間にした、の3つの真偽値へ揃えます。true以外はfalseです
#     3: 戦ったか仲間にしたがtrueなら、見たもtrueにします
#   ]
#   引数: [document: 読んだJSONの辞書（Dictionary）]
#   戻り値: [result: okとstate、失敗時はerror（newer_version）とmessageを持つDictionary]
# }
static func normalize(document: Dictionary) -> Dictionary:
	var version := _as_int(document.get("schema_version", SCHEMA_VERSION))
	if version > SCHEMA_VERSION:
		return {"ok": false, "error": "newer_version", "message": "図鑑の版が新しいため、読み込みと保存を止めています。"}
	var raw: Variant = document.get("species", {})
	var species := {}
	if raw is Dictionary:
		for key in raw:
			species[str(key)] = _flags(raw[key])
	return {"ok": true, "state": {"schema_version": SCHEMA_VERSION, "species": species}}


# {
#   責務: [with_record: 種族の記録を一つ足します。既に記録があるものは消しません]
#   処理: [
#     1: 記録の種類が正しくなければ、状態を変えずに返します
#     2: 戦ったか仲間にしたは、見たも同時に記録します
#     3: 増えた項目があった時だけchangedを真にします
#   ]
#   引数: [
#     state: 図鑑の状態（Dictionary）
#     species_id: 種族ID（String）
#     kind: 記録の種類（seen・battled・acquired のいずれか）（String）
#   ]
#   戻り値: [result: stateとchangedを持つDictionary（changedは増えた時だけtrue）]
# }
static func with_record(state: Dictionary, species_id: String, kind: String) -> Dictionary:
	var updated := state.duplicate(true)
	# 主人公は図鑑に記録しないため、空のIDや記録の種類が正しくない時と同じく何も変えません。
	if species_id.is_empty() or species_id in HIDDEN_SPECIES or not kind in FLAGS:
		return {"state": updated, "changed": false}
	var species: Dictionary = updated.get("species", {})
	var flags := _flags(species.get(species_id, {}))
	var before := flags.duplicate()
	flags[kind] = true
	if kind == BATTLED or kind == ACQUIRED:
		flags[SEEN] = true
	species[species_id] = flags
	updated["species"] = species
	return {"state": updated, "changed": before != flags}


# {
#   責務: [with_ledger: 台帳にある種族の個体を、仲間にした記録へ統合します]
#   処理: [
#     1: 台帳の種族IDを一つずつ、with_recordで仲間にした記録へ足します
#     2: 一つでも増えた時だけchangedを真にします
#   ]
#   引数: [
#     state: 図鑑の状態（Dictionary）
#     species_ids: 台帳にある種族IDの一覧（Array）
#   ]
#   戻り値: [result: stateとchangedを持つDictionary]
# }
static func with_ledger(state: Dictionary, species_ids: Array) -> Dictionary:
	var current := state
	var changed := false
	for species_id in species_ids:
		if not species_id is String:
			continue
		var result := with_record(current, species_id, ACQUIRED)
		current = result["state"]
		changed = changed or result["changed"]
	return {"state": current, "changed": changed}


# {
#   責務: [rows: 図鑑の一覧に出す項目を、段階ごとの開示の決まりに従って作ります]
#   処理: [
#     1: order の種族を順に見て、隠す種族と定義が読めない種族を飛ばします
#     2: 見ていない種族は、名前・絵・IDを出さず「？？？」だけの項目にします
#     3: 見た種族は名前・系統・説明・生息地を出します。戦った種族は属性の強さと弱さを、仲間にした種族はスカウトの可否を加えます
#     4: 見つけた数と全体の数を、飛ばした種族を除いて数えます
#   ]
#   引数: [
#     state: 図鑑の状態（Dictionary）
#     species_defs: 種族IDから種族定義への辞書（読めなかった種族は含めない）（Dictionary）
#     order: 表示順の種族ID（Array）
#     habitats: 種族IDから生息地の名前の配列への辞書（Dictionary）
#   ]
#   戻り値: [result: found・total・rowsを持つDictionary]
# }
static func rows(state: Dictionary, species_defs: Dictionary, order: Array, habitats: Dictionary) -> Dictionary:
	var species: Dictionary = state.get("species", {})
	var found := 0
	var total := 0
	var items: Array = []
	for species_id in order:
		if not species_id is String or species_id in HIDDEN_SPECIES:
			continue
		var definition: Variant = species_defs.get(species_id, {})
		if not definition is Dictionary or definition.is_empty() or str(definition.get("id", "")) != species_id:
			continue
		var flags := _flags(species.get(species_id, {}))
		total += 1
		if flags[SEEN]:
			found += 1
		items.append(_row(species_id, definition, flags, habitats.get(species_id, [])))
	return {"found": found, "total": total, "rows": items}


# {
#   責務: [habitats_from: 各マップの出現表から、種族IDごとの生息地の名前を求めます]
#   処理: [
#     1: マップの順に、出現表の種族IDを取り出します
#     2: 同じ種族が同じマップに複数あっても、名前は一度だけ入れます
#   ]
#   引数: [maps: マップごとの辞書の配列。name（表示名）とspecies_ids（出現する種族IDの配列）を持つ（Array）]
#   戻り値: [result: 種族IDから生息地の名前の配列への辞書（Dictionary）]
# }
static func habitats_from(maps: Array) -> Dictionary:
	var result := {}
	for map: Variant in maps:
		if not map is Dictionary:
			continue
		var name := str(map.get("name", ""))
		for species_id in map.get("species_ids", []):
			if not species_id is String:
				continue
			var places: Array = result.get(species_id, [])
			if not name in places:
				places.append(name)
			result[species_id] = places
	return result


# {
#   責務: [_row: 一種族の一覧項目を作ります。開示していない項目は含めません]
#   処理: [
#     1: 見ていなければ、IDと絵と名前を入れずに「？？？」だけの項目を返します
#     2: 見ていれば、名前・系統・説明・生息地を入れます
#     3: 戦っていれば属性の強さと弱さを、仲間にしていればスカウトの可否を加えます
#   ]
#   引数: [
#     species_id: 種族ID（String）
#     definition: 種族定義（Dictionary）
#     flags: 三つの記録（Dictionary）
#     habitat_names: 生息地の名前（Array）
#   ]
#   戻り値: [result: 一覧の項目（Dictionary）]
# }
static func _row(species_id: String, definition: Dictionary, flags: Dictionary, habitat_names: Array) -> Dictionary:
	var row := {
		"id": "",
		"seen": flags[SEEN],
		"battled": flags[BATTLED],
		"acquired": flags[ACQUIRED],
		"label": UNKNOWN_LABEL,
		"detail": {},
	}
	if not flags[SEEN]:
		return row
	# 見た種族だけ、IDを一覧の項目へ入れます。見ていない種族のIDは画面に出しません。
	row["id"] = species_id
	row["label"] = str(definition.get("display_name", species_id))
	var detail := {
		"name": row["label"],
		"family": str(definition.get("family", "")),
		"description": str(definition.get("description", "")),
		"habitats": habitat_names.duplicate(),
	}
	if flags[BATTLED]:
		detail["resistances"] = _resistance_lines(definition.get("resistances", {}))
		# 状態異常への耐性も戦った種族だけ出します。定義が無ければ空のままです。
		detail["status_resistances"] = _resistance_lines(definition.get("status_resistances", {}))
	if flags[ACQUIRED]:
		var recruit: Variant = definition.get("recruit", {})
		detail["scoutable"] = recruit is Dictionary and recruit.get("scoutable", false) == true
	row["detail"] = detail
	return row


# {
#   責務: [_resistance_lines: 種族の属性耐性のうち、強い・弱い・無効・吸収を表示用の行へ変えます]
#   処理: [
#     1: 属性名の順に並べます
#     2: 通常の値（normal）は省き、強い・弱い・無効・吸収だけを残します
#   ]
#   引数: [resistances: 属性名から耐性の値への辞書（Variant）]
#   戻り値: [result: elementとlevelを持つ辞書の配列（Array）]
# }
static func _resistance_lines(resistances: Variant) -> Array:
	var lines: Array = []
	if not resistances is Dictionary:
		return lines
	var elements: Array = resistances.keys()
	elements.sort()
	for element in elements:
		var level := str(resistances[element])
		if level == "normal" or level.is_empty():
			continue
		lines.append({"element": str(element), "level": level})
	return lines


# {
#   責務: [_flags: 一種族分の記録を、三つの真偽値を持つ辞書へ揃えます]
#   処理: [
#     1: 辞書でなければ、全て偽の辞書にします
#     2: 各項目は、値が真偽値のtrueの時だけtrueにします。それ以外は偽です
#     3: 戦ったか仲間にしたがtrueなら、見たもtrueにします
#   ]
#   引数: [value: 保存されていた一種族分の値（Variant）]
#   戻り値: [result: seen・battled・acquiredを持つ辞書（Dictionary）]
# }
static func _flags(value: Variant) -> Dictionary:
	var flags := {SEEN: false, BATTLED: false, ACQUIRED: false}
	if not value is Dictionary:
		return flags
	for kind in FLAGS:
		flags[kind] = typeof(value.get(kind)) == TYPE_BOOL and value.get(kind) == true
	if flags[BATTLED] or flags[ACQUIRED]:
		flags[SEEN] = true
	return flags


# {
#   責務: [_as_int: 版の値を整数として読みます。読めない値は最大値として扱い、読まない側へ倒します]
#   処理: [
#     1: 整数と小数（整数の値だけ）を整数にします
#     2: それ以外は、今の版より大きい値を返して読まない側へ倒します
#   ]
#   引数: [value: 版の値（Variant）]
#   戻り値: [result: 整数の版（int）]
# }
static func _as_int(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	return SCHEMA_VERSION + 1
