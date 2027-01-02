# {
#   責務: [party_presets: Validate catalog/new drafts and coordinate preset-only I/O; no implicit state save.]
#   フィールド: [persistence: persistence（RefCounted）]
# }
extends RefCounted
## Validate catalog/new drafts and coordinate preset-only I/O; no implicit state save.

const Contract = preload("res://engine/party_preset_contract.gd")
const Store = preload("res://data/party_preset_store.gd")
const Selection = preload("res://engine/party_selection.gd")
var persistence: RefCounted


# {
#   責務: [_init: パーティ・プリセット一覧が利用する初期状態と依存を設定する]
#   処理: [1: パーティ・プリセット一覧が利用する初期状態と依存を設定する]
#   引数: [field_persistence: フィールド・persistence（RefCounted）]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(field_persistence: RefCounted) -> void:
	persistence = field_persistence


# {
#   責務: [_profile: パーティ・プリセット一覧のプロファイルを求める]
#   処理: [1: パーティ・プリセット一覧のプロファイルを求める]
#   引数: []
#   戻り値: [result: パーティ・プリセット一覧のプロファイルを求めるための結果（Dictionary）]
# }
func _profile() -> Dictionary:
	var state: Dictionary = persistence.load_position()
	if not state["ok"]:
		return state
	return persistence.store.resolve_profile(persistence.profile_name)


# {
#   責務: [read_catalog: catalogを読み取る]
#   処理: [1: catalogを読み取る]
#   引数: []
#   戻り値: [result: catalogを読み取るための結果（Dictionary）]
# }
func read_catalog() -> Dictionary:
	var profile := _profile()
	if not profile["ok"]:
		return profile
	var scanned: Dictionary = Store.new(profile["path"]).scan_documents()
	if not scanned["ok"]:
		return scanned
	var entries: Array = []
	var warnings: Array = scanned["warnings"]
	for entry: Dictionary in scanned["entries"]:
		var valid := Contract.validate(entry["value"])
		if not valid["ok"]:
			warnings.append(entry["filename"] + ": " + str(valid["message"]))
			continue
		entries.append({"filename": entry["filename"], "name": entry["value"]["name"], "members": entry["value"]["members"]})
	return {"ok": true, "entries": entries, "warnings": warnings}


# {
#   責務: [save_new: newを保存する]
#   処理: [1: newを保存する]
#   引数: [
#     name: 名前（String）
#     members: 個体一覧（Array）
#   ]
#   戻り値: [result: newを保存するための結果（Dictionary）]
# }
func save_new(name: String, members: Array) -> Dictionary:
	var profile := _profile()
	if not profile["ok"]:
		return profile
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		return roster
	var draft = Selection.new()
	var valid: Dictionary = draft.start(members)
	if not valid["ok"]:
		return valid
	valid = draft.validate(roster["records"])
	if not valid["ok"]:
		return valid
	var document := Contract.create(name, members)
	if not document["ok"]:
		return document
	return Store.new(profile["path"]).create_new(Contract.filename_stem(document["value"]["name"]), document["value"])


# {
#   責務: [update_existing: 既存のプリセットの名前を保ったまま、内容を渡された編成で置き換えます]
#   処理: [
#     1: 対象のプリセットを読み、無い・壊れている場合は断ります
#     2: 編成の下書きと同じ規則で、重複と所有していない個体を確かめます
#     3: 元の名前のまま、同じファイルへ新しい内容を書きます
#   ]
#   引数: [
#     filename: 上書きするプリセットのファイル名（String）
#     members: 置き換える4枠の個体IDと空き枠（Array）
#   ]
#   戻り値: [result: 成功時はok・filename・name、失敗時はok・message（Dictionary）]
# }
func update_existing(filename: String, members: Array) -> Dictionary:
	var profile := _profile()
	if not profile["ok"]:
		return profile
	var store := Store.new(profile["path"])
	# 上書き対象が無い時は、新規作成せずに理由を返します（ファイルの確認はデータ層へ任せます）。
	if not store.has_document(filename):
		return {"ok": false, "message": "上書きするプリセットがありません: " + filename}
	var existing: Dictionary = store.read_document(filename)
	if not existing["ok"]:
		return existing
	var valid := Contract.validate(existing["value"])
	if not valid["ok"]:
		return valid
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		return roster
	var draft = Selection.new()
	valid = draft.start(members)
	if not valid["ok"]:
		return valid
	valid = draft.validate(roster["records"])
	if not valid["ok"]:
		return valid
	var name := str(existing["value"]["name"])
	var document := Contract.create(name, members)
	if not document["ok"]:
		return document
	# Contract.create は名前の前後の空白を消すため、今の名前を戻して、保存する内容と戻り値の名前を一致させます。
	document["value"]["name"] = name
	var written: Dictionary = store.update_document(filename, document["value"])
	if not written["ok"]:
		return written
	return {"ok": true, "filename": filename, "name": name}


# {
#   責務: [load_draft: 下書きを読み込む]
#   処理: [1: 下書きを読み込む]
#   引数: [
#     filename: filename（String）
#     editor: editor（RefCounted）
#   ]
#   戻り値: [result: 下書きを読み込むための結果（Dictionary）]
# }
func load_draft(filename: String, editor: RefCounted) -> Dictionary:
	var profile := _profile()
	if not profile["ok"]:
		return profile
	var loaded: Dictionary = Store.new(profile["path"]).read_document(filename)
	if not loaded["ok"]:
		return loaded
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		return roster
	var projected := Contract.project(loaded["value"], roster["records"])
	if not projected["ok"]:
		return projected
	var result: Dictionary = editor.replace_members(projected["members"], roster["records"], roster["warnings"])
	if result["ok"]:
		result["warnings"] = projected["warnings"]
	return result
