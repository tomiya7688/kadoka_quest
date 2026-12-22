# {
#   責務: [inventory_store: 所持品のitems.jsonとstate.jsonを、リンク検査・欠落判定・digest照合つきで読み書きします。中身の検証はしません]
#   フィールド: [
#     saves: セーブ保存先（RefCounted）
#   ]
# }
extends RefCounted
## 所持品ファイルの入出力を担当します。文書の検証はapplication/inventory.gdが行います。

const Documents = preload("res://data/json_documents.gd")
var saves: RefCounted


# {
#   責務: [_init: セーブ名を解決するための保存先を保持します]
#   処理: [1: 引数の保存先を保持します。ファイルは読みません]
#   引数: [save_store: field_save_store（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(save_store: RefCounted) -> void:
	saves = save_store


# {
#   責務: [resolve_profile: セーブ名をセーブフォルダの場所へ解決します。名前とリンクの検査はfield_save_storeに従います]
#   処理: [1: field_save_storeのresolve_profileへ委ね、その結果をそのまま返します]
#   引数: [name: セーブ名（String）]
#   戻り値: [result: 成功時はokとpathとname、失敗時はokとerrorとmessage（Dictionary）]
# }
func resolve_profile(name: String) -> Dictionary:
	return saves.resolve_profile(name)


# {
#   責務: [read_state: セーブフォルダのstate.jsonを読みます。形式の検証はしません]
#   処理: [1: state.jsonを読み、読み取った結果をそのまま返します]
#   引数: [profile_path: セーブフォルダのパス（String）]
#   戻り値: [result: 成功時はokとvalueとdigest、失敗時はokとerrorとmessage（Dictionary）]
# }
func read_state(profile_path: String) -> Dictionary:
	return Documents.read_object(profile_path.path_join("state.json"))


# {
#   責務: [read_items: items/items.jsonを読みます。リンクと欠落は理由を返し、ファイルは作成しません]
#   処理: [
#     1: items/items.jsonがリンクなら拒否します
#     2: 保存の途中で本体だけが消えた時は、書き終えた一時ファイルを戻します
#     3: items/items.jsonを読みます
#     4: ファイルがなければmissing_itemsで理由を返します
#   ]
#   引数: [profile_path: セーブフォルダのパス（String）]
#   戻り値: [result: 成功時はokとvalueとdigest、失敗時はokとerrorとmessage（Dictionary）]
# }
func read_items(profile_path: String) -> Dictionary:
	# リンク先を読んだり書いたりしないよう、読込の前にリンクかどうかを確認します。
	var folder := DirAccess.open(profile_path.path_join("items"))
	if folder != null and folder.is_link("items.json"):
		return {"ok": false, "error": "linked_profile", "message": "リンクされた保存データは使用できません。"}
	var items_path := profile_path.path_join("items/items.json")
	# 読む前に戻すことで、Windowsの置き換えの途中で止まった所持品も続きから読めるようにします。
	Documents.recover_interrupted(items_path)
	var read := Documents.read_object(items_path)
	# 欠落を初期値で補うと所持品が消えたように見えるため、独立した理由として返します。
	if not read["ok"] and read["error"] == "not_found":
		return {"ok": false, "error": "missing_items", "message": "所持品ファイルがありません: items/items.json"}
	return read


# {
#   責務: [replace_items: 読込時と同じdigestのときだけ、検証済みの所持品文書で置き換えます]
#   処理: [
#     1: 現在のitems/items.jsonを読み、読込時のdigestと一致するか確認します
#     2: 一致した場合だけ、一時ファイル経由で置き換えます。失敗時は前のファイルが残ります
#   ]
#   引数: [
#     profile_path: セーブフォルダのパス（String）
#     document: 検証済みの所持品文書（Dictionary）
#     expected_digest: 読込時のdigest（String）
#   ]
#   戻り値: [result: 成功時はokとpath、失敗時はokとerrorとmessage（Dictionary）]
# }
func replace_items(profile_path: String, document: Dictionary, expected_digest: String) -> Dictionary:
	var current := read_items(profile_path)
	if not current["ok"]:
		return current
	# 読込後に外部で変わっていたら、新しい内容を上書きしないよう止めます。
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "所持品が外部で変更されました。読み込み直してください。"}
	return Documents.write_atomic(profile_path.path_join("items/items.json"), document)
