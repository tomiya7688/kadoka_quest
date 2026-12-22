# {
#   責務: [json_documents: JSON object I/O. Replacement failure never deletes the previous destination.]
#   フィールド: []
# }
extends RefCounted
## JSON object I/O. Replacement failure never deletes the previous destination.


# {
#   責務: [read_object: objectを読み取る]
#   処理: [1: objectを読み取る]
#   引数: [path: パス（String）]
#   戻り値: [result: objectを読み取るための結果（Dictionary）]
# }
static func read_object(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "not_found", "message": "セーブがありません。"}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "read_failed", "message": "読込できません: " + path}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"ok": false, "error": "invalid_json", "message": "JSONが壊れています: " + path}
	return {"ok": true, "value": json.data, "digest": text.sha256_text()}


# {
#   責務: [write_atomic: atomicを書き込む。Windowsの移動は宛先を先に消すため、移動の途中で失敗しても書いた内容を一時ファイルに残して次の読込で戻せるようにします]
#   処理: [
#     1: 一時ファイルへ書き、書けたら宛先の有無を覚えてから一時ファイルを宛先へ移します
#     2: 移動に失敗し、宛先が元はあったのに今は無い時は、もう1回だけ移します。それも失敗なら一時ファイルを残し、保存を完了できなかったことを返します
#     3: その他の失敗は一時ファイルを消して、保存できなかったことを返します
#   ]
#   引数: [
#     path: パス（String）
#     value: 値（Dictionary）
#   ]
#   戻り値: [result: atomicを書き込むための結果（Dictionary）]
# }
static func write_atomic(path: String, value: Dictionary) -> Dictionary:
	var token := Crypto.new().generate_random_bytes(12).hex_encode()
	var temporary := path.get_base_dir().path_join("." + path.get_file() + "." + token + ".tmp")
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "write_failed", "message": "一時ファイルを作成できません: " + path}
	file.store_string(JSON.stringify(value, "  ") + "\n")
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		# 移動の前に宛先の有無を覚えます。移動で宛先が消えたかどうかは、移動の後では区別できないためです。
		var existed := FileAccess.file_exists(path)
		error = DirAccess.rename_absolute(temporary, path)
		if error != OK and existed and not FileAccess.file_exists(path):
			# 宛先だけが消えた状態なので、もう1回だけ移します。
			error = DirAccess.rename_absolute(temporary, path)
			if error != OK:
				# 一時ファイルは次の読込で戻せるように消しません。
				return {"ok": false, "error": "replace_failed", "message": "保存を完了できませんでした。次に読み込む時に、書いた内容へ戻します: " + path}
	if error != OK:
		DirAccess.remove_absolute(temporary)  # Only this invocation's owned temporary file.
		return {"ok": false, "error": "replace_failed", "message": "保存できません（前のセーブは保持）: " + path}
	return {"ok": true, "path": path}


# {
#   責務: [find_interrupted: 保存の途中で本体だけが消えた時に、書き終えた一時ファイルを探します。ファイルは動かしません]
#   処理: [
#     1: 本体のフォルダを隠しファイルを含めて開き、本体名の「.名前.」で始まり「.tmp」で終わる通常ファイルを集めます。リンクは除きます
#     2: JSONの辞書として読めたものだけを候補にし、更新時刻が最も新しいものを選びます。同じ時刻は名前の大きい方を選び、結果を決まった順にします
#   ]
#   引数: [path: 本体のパス（String）]
#   戻り値: [result: 戻せる一時ファイルのパス。無ければ空文字（String）]
# }
static func find_interrupted(path: String) -> String:
	var folder := path.get_base_dir()
	var prefix := "." + path.get_file() + "."
	var directory := DirAccess.open(folder)
	if directory == null:
		return ""
	directory.include_hidden = true
	var best := ""
	var best_time := -1
	for filename in directory.get_files():
		if not filename.begins_with(prefix) or not filename.ends_with(".tmp") or directory.is_link(filename):
			continue
		var candidate := folder.path_join(filename)
		if not read_object(candidate)["ok"]:
			continue
		var modified := FileAccess.get_modified_time(candidate)
		if modified > best_time or (modified == best_time and candidate > best):
			best = candidate
			best_time = modified
	return best


# {
#   責務: [recover_interrupted: 本体が無い時だけ、書き終えた一時ファイルを本体へ戻します。Windowsで置き換えの途中に止まった保存を、次の読込で完了させるためです]
#   処理: [
#     1: 本体があるか、リンクやフォルダがあれば何もせず偽を返します
#     2: find_interrupted で戻せる一時ファイルを探し、見つかれば本体の名前へ移します
#   ]
#   引数: [path: 本体のパス（String）]
#   戻り値: [result: 本体へ戻せたか（bool）。何もしなかった時と失敗した時は偽です]
# }
static func recover_interrupted(path: String) -> bool:
	var directory := DirAccess.open(path.get_base_dir())
	if directory == null:
		return false
	directory.include_hidden = true
	# 本体の名前にリンクやフォルダがある時は、壊れたリンク先を含めて触りません。
	if directory.is_link(path.get_file()) or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		return false
	var candidate := find_interrupted(path)
	if candidate.is_empty():
		return false
	return DirAccess.rename_absolute(candidate, path) == OK
