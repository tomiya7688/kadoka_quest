# {
#   責務: [monster_store: Read individual folders; publish only entirely new two-document folders.]
#   フィールド: [root: 基準ディレクトリ（String）]
# }
extends RefCounted
## Read individual folders; publish only entirely new two-document folders.

const Documents = preload("res://data/json_documents.gd")
const Contract = preload("res://engine/monster_record_contract.gd")
const EditContract = preload("res://engine/ai_edit_contract.gd")
var root: String


# {
#   責務: [_init: モンスター・保存先が利用する初期状態と依存を設定する]
#   処理: [1: モンスター・保存先が利用する初期状態と依存を設定する]
#   引数: [profile_path: プロファイル・パス（String）]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(profile_path: String) -> void:
	root = profile_path.path_join("monsters")


# {
#   責務: [scan_documents: 文書一覧を再走査する]
#   処理: [
#     1: 個体フォルダを順に確認し、不正なID・リンクは警告にします
#     2: 保存の途中でmonster.jsonだけが消えた個体は、書き終えた一時ファイルから戻します（本体がある時は書きません）
#     3: monster.jsonとai.jsonを読めた個体を一覧にします
#   ]
#   引数: []
#   戻り値: [result: 文書一覧を再走査するための結果（Dictionary）]
# }
func scan_documents() -> Dictionary:
	var entries: Array = []
	var warnings: Array = []
	if not DirAccess.dir_exists_absolute(root):
		if FileAccess.file_exists(root):
			return {"ok": false, "message": "monstersがフォルダではありません"}
		return {"ok": true, "entries": entries, "warnings": warnings}
	var directory := DirAccess.open(root)
	if directory == null:
		return {"ok": false, "message": "monstersを読込できません"}
	var folders := DirAccess.get_directories_at(root)
	folders.sort()
	for id in folders:
		if id.begins_with("."):
			continue  # Owned staging folders are not published individuals.
		if not Contract.safe_id(id) or directory.is_link(id):
			warnings.append(id + ": 不正なID/リンクのため読込しません")
			continue
		var folder := root.path_join(id)
		# 保存の途中で本体だけが消えた個体は、書き終えた一時ファイルから戻します（本体がある時は何もしません）。
		Documents.recover_interrupted(folder.path_join("monster.json"))
		var inside := DirAccess.open(folder)
		if inside == null or inside.is_link("monster.json") or inside.is_link("ai.json"):
			warnings.append(id + ": 個体フォルダを安全に読込できません")
			continue
		var monster := Documents.read_object(folder.path_join("monster.json"))
		var ai := Documents.read_object(folder.path_join("ai.json"))
		if not monster["ok"] or not ai["ok"]:
			warnings.append(id + ": monster.json/ai.jsonが欠損または不正です")
			continue
		entries.append({"folder_id": id, "monster": monster["value"], "ai": ai["value"]})
	return {"ok": true, "entries": entries, "warnings": warnings}


# {
#   責務: [read_monster: 既存の個体のmonster.jsonを、ダイジェストつきで読み取ります]
#   処理: [
#     1: 不正なID・リンクは拒否し、個体フォルダが無ければnot_foundを返します
#     2: 保存の途中で本体だけが消えていれば一時ファイルから戻し、読んだ内容の形式とIDを検査します
#   ]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 成功時はok・value・digest、失敗時はok・error・message（Dictionary）]
# }
func read_monster(id: String) -> Dictionary:
	if not Contract.safe_id(id):
		return {"ok": false, "error": "invalid_id", "message": "不正な個体IDです"}
	var folder := root.path_join(id)
	if not DirAccess.dir_exists_absolute(folder):
		return {"ok": false, "error": "not_found", "message": "個体がありません: " + id}
	var directory := DirAccess.open(root)
	var inside := DirAccess.open(folder)
	if directory == null or inside == null or directory.is_link(id) or inside.is_link("monster.json"):
		return {"ok": false, "error": "unsafe", "message": "個体フォルダを安全に読込できません: " + id}
	var path := folder.path_join("monster.json")
	Documents.recover_interrupted(path)
	var read := Documents.read_object(path)
	if not read["ok"]:
		return {"ok": false, "error": "read_failed", "message": "monster.jsonを読込できません: " + id}
	var valid := Contract.validate_record(read["value"], {}, id)
	if not valid["ok"]:
		return {"ok": false, "error": "invalid_record", "message": valid["message"]}
	return read


# {
#   責務: [save_progress: 既存の個体のレベルと経験値だけを、monster.jsonへ原子的に書き込みます]
#   処理: [
#     1: 今の内容を読み直します。書く値と同じになっていれば、書かずに成功とします
#     2: 読んだ時のダイジェストと違えば、外部の変更として書きません
#     3: 他の項目を保持して整数をintへ戻し、levelとexperienceを置き換えて書きます。ai.jsonには触れません
#   ]
#   引数: [
#     id: 個体ID（String）
#     expected_digest: 書く値を計算した時に読んだダイジェスト（String）
#     level: 書いた後のレベル（int）
#     experience: 書いた後の経験値（int）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_progress(id: String, expected_digest: String, level: int, experience: int) -> Dictionary:
	var current := read_monster(id)
	if not current["ok"]:
		return current
	var value: Dictionary = current["value"]
	# 置き換えの中断から戻した場合など、すでに書けている値は書き直しません。
	var stored_level: Variant = value.get("level")
	var stored_experience: Variant = value.get("experience")
	if (stored_level is float and stored_level == level) and (stored_experience is float and stored_experience == experience):
		return {"ok": true}
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "個体が外部で変更されたため書き込みません"}
	var updated: Dictionary = _restore_integers(value)
	updated["level"] = level
	updated["experience"] = experience
	return Documents.write_atomic(root.path_join(id).path_join("monster.json"), updated)


# {
#   責務: [save_equipment: 既存の個体の装備IDだけを、monster.jsonへ原子的に書き込みます]
#   処理: [
#     1: 今の内容を読み直します。書く値と同じになっていれば、書かずに成功とします
#     2: 読んだ時のダイジェストと違えば、外部の変更として書きません
#     3: 他の項目を保持して整数をintへ戻し、equipment_idを置き換えて書きます。ai.jsonには触れません
#   ]
#   引数: [
#     id: 個体ID（String）
#     expected_digest: 書く値を決めた時に読んだダイジェスト（String）
#     equipment_id: 書いた後の装備ID。外す時はnull（Variant）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_equipment(id: String, expected_digest: String, equipment_id: Variant) -> Dictionary:
	var current := read_monster(id)
	if not current["ok"]:
		return current
	var value: Dictionary = current["value"]
	# 型の違う値の比較はエラーになるため、先に型を確かめます。
	var stored: Variant = value.get("equipment_id")
	if typeof(stored) == typeof(equipment_id) and stored == equipment_id:
		return {"ok": true}
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "個体が外部で変更されたため書き込みません"}
	var updated: Dictionary = _restore_integers(value)
	updated["equipment_id"] = equipment_id
	return Documents.write_atomic(root.path_join(id).path_join("monster.json"), updated)


# {
#   責務: [read_ai: 既存の個体のai.jsonを、ダイジェストつきで読み取ります]
#   処理: [
#     1: 不正なID・リンクは拒否し、個体フォルダが無ければnot_foundを返します
#     2: 読んだ内容がAIの文書として保存できる形かを検査します
#   ]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 成功時はok・value・digest、失敗時はok・error・message（Dictionary）]
# }
func read_ai(id: String) -> Dictionary:
	if not Contract.safe_id(id):
		return {"ok": false, "error": "invalid_id", "message": "不正な個体IDです"}
	var folder := root.path_join(id)
	if not DirAccess.dir_exists_absolute(folder):
		return {"ok": false, "error": "not_found", "message": "個体がありません: " + id}
	var directory := DirAccess.open(root)
	var inside := DirAccess.open(folder)
	if directory == null or inside == null or directory.is_link(id) or inside.is_link("ai.json"):
		return {"ok": false, "error": "unsafe", "message": "個体フォルダを安全に読込できません: " + id}
	var read := Documents.read_object(folder.path_join("ai.json"))
	if not read["ok"]:
		return {"ok": false, "error": "read_failed", "message": "ai.jsonを読込できません: " + id}
	var valid := Contract.validate_ai(read["value"])
	if not valid["ok"]:
		return {"ok": false, "error": "invalid_record", "message": valid["message"]}
	return read


# {
#   責務: [save_ai: 既存の個体のai.jsonを、原子的に書き込みます。monster.jsonには触れません]
#   処理: [
#     1: 今の内容を読み直し、書く値と同じ内容なら書かずに成功とします
#     2: 読んだ時のダイジェストと違えば、外部の変更として書きません
#     3: 整数をintへ戻した文書を、一時ファイルから置き換えて書きます
#   ]
#   引数: [
#     id: 個体ID（String）
#     expected_digest: 書く値を決めた時に読んだダイジェスト（String）
#     ai: 書いた後のAIの文書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_ai(id: String, expected_digest: String, ai: Dictionary) -> Dictionary:
	var valid := Contract.validate_ai(ai)
	if not valid["ok"]:
		return {"ok": false, "error": "invalid_record", "message": valid["message"]}
	var current := read_ai(id)
	if not current["ok"]:
		return current
	if EditContract.same_value(current["value"], ai):
		return {"ok": true}
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "個体のAIが外部で変更されたため書き込みません"}
	return Documents.write_atomic(root.path_join(id).path_join("ai.json"), _restore_integers(ai))


# {
#   責務: [save_name: 既存の個体の名前だけを、monster.jsonへ原子的に書き込みます]
#   処理: [
#     1: 今の内容を読み直し、書く名前と同じなら書かずに成功とします
#     2: 読んだ時のダイジェストと違えば、外部の変更として書きません
#     3: 他の項目を保持して整数をintへ戻し、nameだけを置き換えて書きます。ai.jsonには触れません
#   ]
#   引数: [
#     id: 個体ID（String）
#     expected_digest: 書く名前を決めた時に読んだダイジェスト（String）
#     name: 書いた後の名前で、空でないことを確かめたもの（String）
#   ]
#   戻り値: [result: 成功時はok、失敗時はok・error・message（Dictionary）]
# }
func save_name(id: String, expected_digest: String, name: String) -> Dictionary:
	if name.is_empty():
		return {"ok": false, "error": "invalid_name", "message": "名前を入力してください。"}
	var current := read_monster(id)
	if not current["ok"]:
		return current
	var value: Dictionary = current["value"]
	if value.get("name") == name:
		return {"ok": true}
	if current["digest"] != expected_digest:
		return {"ok": false, "error": "changed", "message": "個体が外部で変更されたため書き込みません"}
	var updated: Dictionary = _restore_integers(value)
	updated["name"] = name
	return Documents.write_atomic(root.path_join(id).path_join("monster.json"), updated)


# {
#   責務: [_restore_integers: JSONの読込でfloatになった整数を、書き戻す前にintへ戻します]
#   処理: [1: 辞書と配列をたどり、小数部が無く正確に表せる範囲のfloatをintにした複製を返します]
#   引数: [value: 読み込んだJSONの値（Variant）]
#   戻り値: [result: 整数をintにした値（Variant）]
# }
static func _restore_integers(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) <= 9007199254740991.0:
		return int(value)
	if value is Dictionary:
		var dictionary: Dictionary = {}
		for key: Variant in value:
			dictionary[key] = _restore_integers(value[key])
		return dictionary
	if value is Array:
		return value.map(_restore_integers)
	return value


# {
#   責務: [create_new: newを作成する]
#   処理: [1: newを作成する]
#   引数: [record: 個体レコード（Dictionary）]
#   戻り値: [result: newを作成するための結果（Dictionary）]
# }
func create_new(record: Dictionary) -> Dictionary:
	var id: String = record["monster"]["id"]
	if not Contract.safe_id(id):
		return {"ok": false, "message": "不正な個体IDです"}
	var destination := root.path_join(id)
	if DirAccess.dir_exists_absolute(destination) or FileAccess.file_exists(destination):
		return {"ok": false, "message": "既存個体は上書きしません: " + id}
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		return {"ok": false, "message": "個体保存先を作成できません"}
	var temporary := root.path_join(".pending_" + Crypto.new().generate_random_bytes(12).hex_encode())
	if DirAccess.make_dir_absolute(temporary) != OK:
		return {"ok": false, "message": "個体の一時フォルダを作成できません"}
	for document in ["monster", "ai"]:
		var result := Documents.write_atomic(temporary.path_join(document + ".json"), record[document])
		if not result["ok"]:
			_discard_staging(temporary)
			return result
	if (
		DirAccess.dir_exists_absolute(destination)
		or FileAccess.file_exists(destination)
		or DirAccess.rename_absolute(temporary, destination) != OK
	):
		_discard_staging(temporary)
		return {"ok": false, "message": "個体を公開できません（既存個体は保持）: " + id}
	return {"ok": true, "id": id}


# {
#   責務: [_discard_staging: モンスター・保存先のdiscard・stagingを求める]
#   処理: [1: モンスター・保存先のdiscard・stagingを求める]
#   引数: [path: パス（String）]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
static func _discard_staging(path: String) -> void:
	# Only the two files in this invocation's newly created staging folder, never recursive.
	for filename in ["monster.json", "ai.json"]:
		if FileAccess.file_exists(path.path_join(filename)):
			DirAccess.remove_absolute(path.path_join(filename))
	DirAccess.remove_absolute(path)
