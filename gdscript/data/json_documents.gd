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
#   責務: [write_atomic: atomicを書き込む。Windowsの移動は宛先を先に消すため、移動の途中で失敗しても、前の内容か書いた内容のどちらかを必ず残します]
#   処理: [
#     1: 一時ファイルへ書き、書けたら宛先の有無と前の内容のバイト列を覚えてから、一時ファイルを宛先へ移します。前の内容を読めない時は、移さずに失敗にします
#     2: 移動に失敗し、宛先が元はあったのに今は無い時は、もう1回だけ移します
#     3: それも失敗し宛先が無いままの時は、restore_previous で前の内容を残します。残せたら保存前のセーブを保持したと返し、残せなければ書いた内容の一時ファイルを残して、次の読込で戻すと返します
#     4: その他の失敗は一時ファイルを消して、保存できなかったことを返します
#   ]
#   引数: [
#     path: パス（String）
#     value: 値（Dictionary）
#   ]
#   戻り値: [result: atomicを書き込むための結果（Dictionary）]
# }
static func write_atomic(path: String, value: Dictionary) -> Dictionary:
	var temporary := temporary_path(path)
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "write_failed", "message": "一時ファイルを作成できません: " + path}
	file.store_string(JSON.stringify(value, "  ") + "\n")
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		# 移動の前に宛先の有無と中身を覚えます。移動で宛先が消えると、移動の後では前の内容を取れないためです。
		var existed := FileAccess.file_exists(path)
		var previous := PackedByteArray()
		if existed:
			previous = FileAccess.get_file_as_bytes(path)
			# 前の内容を読めない時は戻す手段が無いため、置き換えずに失敗させます。
			error = FileAccess.get_open_error()
		if error == OK:
			error = DirAccess.rename_absolute(temporary, path)
			if error != OK and existed and not FileAccess.file_exists(path):
				# 宛先だけが消えた状態なので、もう1回だけ移します。
				error = DirAccess.rename_absolute(temporary, path)
				if error != OK and not FileAccess.file_exists(path):
					if restore_previous(path, previous, temporary):
						return {"ok": false, "error": "replace_failed", "message": "保存できません（前のセーブは保持）: " + path}
					# 前の内容を残せなかった時は、書いた内容の一時ファイルを消さずに残します。次の読込で戻すためです。
					return {"ok": false, "error": "replace_failed", "message": "保存を完了できませんでした。次に読み込む時に、書いた内容へ戻します: " + path}
	if error != OK:
		DirAccess.remove_absolute(temporary)  # Only this invocation's owned temporary file.
		return {"ok": false, "error": "replace_failed", "message": "保存できません（前のセーブは保持）: " + path}
	return {"ok": true, "path": path}


# {
#   責務: [restore_previous: 置き換えで本体が消えた時に、前の内容を同じフォルダの一時ファイルとして残します。新しい内容の一時ファイルは消すため、次の読込では前の内容に戻ります]
#   処理: [
#     1: 本体がある時は何もせず偽を返します
#     2: 前の内容を別の一時ファイルへ書き、閉じてから読み直して同じか確かめます。合わなければ書きかけを消して偽を返します
#     3: 新しい内容の一時ファイルを消します。消せずに残る時は偽を返し、前の内容の一時ファイルも残します
#     4: 前の内容の一時ファイルを本体へ移します。移せなくても、残るのは前の内容だけなので真を返します
#   ]
#   引数: [
#     path: 本体のパス（String）
#     previous: 前の内容のバイト列（PackedByteArray）
#     temporary: 新しい内容の一時ファイルのパス（String）
#   ]
#   戻り値: [result: 前の内容が残り、新しい内容が消えたか（bool）]
# }
static func restore_previous(path: String, previous: PackedByteArray, temporary: String) -> bool:
	# 本体がある時は戻す必要が無いため、どのファイルにも触れません。
	if FileAccess.file_exists(path):
		return false
	var kept := temporary_path(path)
	var file := FileAccess.open(kept, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(previous)
	file.flush()
	var error := file.get_error()
	file.close()
	# 閉じた後に読み直し、書いた内容が前の内容と同じか確かめます。合わない時は書きかけを消します。
	var readback := FileAccess.get_file_as_bytes(kept)
	if error != OK or FileAccess.get_open_error() != OK or readback != previous:
		DirAccess.remove_absolute(kept)
		return false
	# 新しい内容の一時ファイルを先に消します。消せずに残ると、更新時刻が同じ時は名前で選ばれ、新しい内容が戻るおそれがあるため偽を返します。
	if DirAccess.remove_absolute(temporary) != OK and FileAccess.file_exists(temporary):
		return false
	# 前の内容の一時ファイルを本体へ移します。移せなければ前の内容は一時ファイルのまま残り、次の読込で戻ります。
	DirAccess.rename_absolute(kept, path)
	return true


# {
#   責務: [temporary_path: 本体と同じフォルダに、本体名を含む一時ファイルのパスを作ります。名前は乱数で毎回変えます]
#   処理: [
#     1: 12バイトの乱数を16進数にして、「.本体名.乱数.tmp」の形の名前を作ります
#     2: 本体のフォルダへ結合して返します
#   ]
#   引数: [path: 本体のパス（String）]
#   戻り値: [result: 一時ファイルのパス（String）]
# }
static func temporary_path(path: String) -> String:
	var token := Crypto.new().generate_random_bytes(12).hex_encode()
	return path.get_base_dir().path_join("." + path.get_file() + "." + token + ".tmp")


# {
#   責務: [find_interrupted: 保存の途中で本体だけが消えた時に、書き終えた一時ファイルを探します。ファイルは動かしません]
#   処理: [
#     1: 本体のフォルダを隠しファイルを含めて開き、本体名の「.名前.」で始まり「.tmp」で終わる通常ファイルを集めます。リンクは除きます
#     2: 「.名前.」と「.tmp」を除いた残り（token）に「.」を含むものは、名前に「.」を含む別の本体（例: party.json.extra.json）の一時ファイルなので除きます。tokenは乱数の16進数で「.」を含みません
#     3: JSONの辞書として読めたものだけを候補にし、更新時刻が最も新しいものを選びます。同じ時刻は名前の大きい方を選び、結果を決まった順にします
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
		# 本体名に「.」が含まれると前方一致で別の本体の一時ファイルを拾うため、tokenに「.」があるものは飛ばします。
		if filename.trim_prefix(prefix).trim_suffix(".tmp").contains("."):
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
