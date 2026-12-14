# {
#   責務: [inventory: 名前付きセーブのitems/items.jsonを読込・検証し、入手と消費を保存します]
#   フィールド: [
#     store: セーブ保存先（RefCounted）
#     profile_name: セーブ名（String）
#   ]
# }
# 設計書: docs/GDScript所持品設計.md
extends RefCounted

const Contract = preload("res://engine/inventory_contract.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")
const Documents = preload("res://data/json_documents.gd")
var store: RefCounted
var profile_name: String


# {
#   責務: [_init: 保存先とセーブ名を保持します]
#   処理: [1: 引数をそのまま保持します。ファイルは読みません]
#   引数: [
#     saves: field_save_store（RefCounted）
#     name: セーブ名（String）
#   ]
#   戻り値: []
# }
func _init(saves: RefCounted, name: String) -> void:
	store = saves
	profile_name = name


# {
#   責務: [load_items: セーブを確認して所持品を読み込みます。ファイルは作成も変更もしません]
#   処理: [
#     1: state.jsonの存在と形式を確認します
#     2: items/items.jsonを読み、欠落は初期値にせずmissing_itemsで返します
#     3: 所持品文書を検証します
#   ]
#   引数: []
#   戻り値: [result: 成功時はokとitemsとdocumentとdigest、失敗時はokとerrorとmessage（Dictionary）]
# }
func load_items() -> Dictionary:
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	var state := Documents.read_object(profile["path"].path_join("state.json"))
	if not state["ok"]:
		return state
	var valid: Dictionary = SaveContract.validate_document(state["value"])
	if not valid["ok"]:
		return valid
	var read := _read_file(profile["path"])
	if not read["ok"]:
		return read
	var checked: Dictionary = Contract.validate(read["value"])
	if not checked["ok"]:
		return checked
	return {"ok": true, "items": checked["document"]["items"], "document": checked["document"], "digest": read["digest"]}


# {
#   責務: [gain: アイテムを入手して保存します]
#   処理: [1: 所持品を読み込み、増やした文書を読込時のdigestを条件に保存します]
#   引数: [
#     item_id: アイテムID（String）
#     amount: 増やす数（Variant）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func gain(item_id: String, amount: Variant = 1) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	return _commit(Contract.gain(loaded["document"], item_id, amount), loaded["digest"])


# {
#   責務: [consume: アイテムを消費して保存します。不足時は何も書きません]
#   処理: [1: 所持品を読み込み、減らした文書を読込時のdigestを条件に保存します]
#   引数: [
#     item_id: アイテムID（String）
#     amount: 減らす数（Variant）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func consume(item_id: String, amount: Variant = 1) -> Dictionary:
	var loaded := load_items()
	if not loaded["ok"]:
		return loaded
	return _commit(Contract.consume(loaded["document"], item_id, amount), loaded["digest"])


# {
#   責務: [save_document: 読込後に外部で変更されていない場合だけ、所持品文書を置き換えます]
#   処理: [
#     1: 文書を検証し、現在のファイルのdigestが一致することを確認します
#     2: 一時ファイルからの置換で保存します。失敗時は前のファイルが残ります
#   ]
#   引数: [
#     document: 保存する所持品文書（Dictionary）
#     expected_digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとpath、失敗時はokとerrorとmessage（Dictionary）]
# }
func save_document(document: Dictionary, expected_digest: String) -> Dictionary:
	var checked: Dictionary = Contract.validate(document)
	if not checked["ok"]:
		return checked
	var profile: Dictionary = store.resolve_profile(profile_name)
	if not profile["ok"]:
		return profile
	var current := _read_file(profile["path"])
	if not current["ok"]:
		return current
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "所持品が外部で変更されました。読み込み直してください。"}
	return Documents.write_atomic(profile["path"].path_join("items/items.json"), checked["document"])


# {
#   責務: [_commit: 増減の計画を保存し、呼出し側向けの結果にまとめます]
#   処理: [1: 計画が失敗ならそのまま返し、成功なら保存して新しい所持数を返します]
#   引数: [
#     planned: inventory_contractの結果（Dictionary）
#     digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとcountとitems、失敗時はokとerrorとmessage（Dictionary）]
# }
func _commit(planned: Dictionary, digest: String) -> Dictionary:
	if not planned["ok"]:
		return planned
	var written := save_document(planned["document"], digest)
	if not written["ok"]:
		return written
	return {"ok": true, "count": planned["count"], "items": planned["document"]["items"]}


# {
#   責務: [_read_file: items/items.jsonを読みます。リンクと欠落は理由を返します]
#   処理: [1: ファイルがリンクなら拒否し、欠落はmissing_itemsに置き換えて返します]
#   引数: [path: セーブフォルダのパス（String）]
#   戻り値: [result: 成功時はokとvalueとdigest、失敗時はokとerrorとmessage（Dictionary）]
# }
func _read_file(path: String) -> Dictionary:
	var folder := DirAccess.open(path.path_join("items"))
	if folder != null and folder.is_link("items.json"):
		return {"ok": false, "error": "linked_profile", "message": "リンクされた保存データは使用できません。"}
	var read := Documents.read_object(path.path_join("items/items.json"))
	if not read["ok"] and read["error"] == "not_found":
		return {"ok": false, "error": "missing_items", "message": "所持品ファイルがありません: items/items.json"}
	return read
