# {
#   責務: [monster_book_store: プロファイルの monster_book.json を読み書きします。読むだけでファイルは変えず、壊れたJSONは書く時に退避し、新しい版は読まず書きません。中身の意味づけはengine/monster_book.gdが行います]
#   フィールド: [
#     FILE_NAME: 図鑑ファイルの名前（String）
#     saves: セーブ保存先（RefCounted）
#   ]
# }
# 設計書: docs/GDScriptキャラクター図鑑設計.md
extends RefCounted
## 図鑑ファイルの入出力。セーブ本体・state.jsonとは別のファイルです。

const Documents = preload("res://data/json_documents.gd")
const MonsterBook = preload("res://engine/monster_book.gd")
const FILE_NAME := "monster_book.json"
const MAX_BROKEN_FILES := 100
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
#   責務: [resolve_profile: セーブ名からプロファイルのフォルダを求めます。名前とリンクの検査はfield_save_storeに従います]
#   処理: [1: field_save_storeのresolve_profileへ委ね、その結果をそのまま返します]
#   引数: [name: セーブ名（String）]
#   戻り値: [result: 成功時はokとpath、失敗時はokとerrorとmessage（Dictionary）]
# }
func resolve_profile(name: String) -> Dictionary:
	return saves.resolve_profile(name)


# {
#   責務: [read: 図鑑ファイルを読みます。読むだけで、フォルダの中のファイルは変えません]
#   処理: [
#     1: 図鑑ファイルがリンクなら拒否します
#     2: 本体が無く書き終えの一時ファイルがあれば、移動せずにそれを読みます
#     3: 無ければ空の図鑑を返します
#     4: 壊れたJSONは空の図鑑として返し、broken（真）を付けます。退避は次に書く時に行います
#     5: 読めない・新しい版の時は、失敗を返して書かせません
#   ]
#   引数: [profile_path: プロファイルのフォルダのパス（String）]
#   戻り値: [result: okとstate、壊れていた時はbroken（bool）、失敗時はerrorとmessage（Dictionary）]
# }
func read(profile_path: String) -> Dictionary:
	var folder := DirAccess.open(profile_path)
	if folder != null and folder.is_link(FILE_NAME):
		return {"ok": false, "error": "linked_file", "message": "リンクされた図鑑は使用できません。"}
	var path := profile_path.path_join(FILE_NAME)
	if not FileAccess.file_exists(path):
		path = Documents.find_interrupted(path)
		if path.is_empty():
			return {"ok": true, "state": MonsterBook.empty_state(), "found": false}
	var loaded := Documents.read_object(path)
	if not loaded["ok"]:
		if loaded["error"] != "invalid_json":
			return {"ok": false, "error": loaded["error"], "message": "図鑑を読めません: " + str(loaded["message"])}
		return {"ok": true, "state": MonsterBook.empty_state(), "found": false, "broken": true}
	var normalized := MonsterBook.normalize(loaded["value"])
	if not normalized["ok"]:
		return normalized
	return {"ok": true, "state": normalized["state"], "found": true}


# {
#   責務: [write: 図鑑の状態を一時ファイル経由で置き換えます。書く前に、壊れた図鑑を退避します。失敗時は前の図鑑が残ります]
#   処理: [
#     1: 図鑑ファイルがリンクなら拒否します
#     2: 書き終えの一時ファイルがあれば本体へ戻します
#     3: 本体が壊れたJSONなら退避し、読めない・新しい版なら書かずに失敗を返します
#     4: Documents.write_atomic で保存します
#   ]
#   引数: [
#     profile_path: プロファイルのフォルダのパス（String）
#     state: 保存する図鑑の状態（Dictionary）
#   ]
#   戻り値: [result: 成功時はok、退避した時はbroken_path、失敗時はerrorとmessage（Dictionary）]
# }
func write(profile_path: String, state: Dictionary) -> Dictionary:
	var folder := DirAccess.open(profile_path)
	if folder != null and folder.is_link(FILE_NAME):
		return {"ok": false, "error": "linked_file", "message": "リンクされた図鑑は使用できません。"}
	var path := profile_path.path_join(FILE_NAME)
	Documents.recover_interrupted(path)
	var broken := ""
	if FileAccess.file_exists(path):
		var existing := Documents.read_object(path)
		if not existing["ok"]:
			if existing["error"] != "invalid_json":
				return {"ok": false, "error": existing["error"], "message": "図鑑を書き換えられません: " + str(existing["message"])}
			broken = _move_broken(path)
			if broken.is_empty():
				return {"ok": false, "error": "broken_move_failed", "message": "壊れた図鑑を退避できないため、書き換えを止めます。"}
		elif not MonsterBook.normalize(existing["value"])["ok"]:
			return {"ok": false, "error": "newer_version", "message": "新しい版の図鑑は書き換えません。"}
	var result := Documents.write_atomic(path, state)
	var response := {"ok": result["ok"], "error": result.get("error", ""), "message": result.get("message", "")}
	if not broken.is_empty():
		response["broken_path"] = broken
	return response


# {
#   責務: [_move_broken: 壊れた図鑑を退避先へ移し、退避先のパスを返します。既存の退避は消しません]
#   処理: [
#     1: monster_book.json.broken から始め、あれば番号を付けた名前を順に試します
#     2: 空いた名前へ移し、成功したらそのパスを返します
#   ]
#   引数: [path: 図鑑ファイルのパス（String）]
#   戻り値: [result: 退避先のパス。失敗時は空文字（String）]
# }
func _move_broken(path: String) -> String:
	for index in range(MAX_BROKEN_FILES):
		var candidate := path + ".broken" if index == 0 else "%s.broken.%d" % [path, index]
		if FileAccess.file_exists(candidate) or DirAccess.dir_exists_absolute(candidate):
			continue
		if DirAccess.rename_absolute(path, candidate) == OK:
			return candidate
		return ""
	return ""
