# {
#   責務: [field_save_store: Named folders/state JSON. Never writes existing monsters, AI, items or presets.]
#   フィールド: [
#     root: 基準ディレクトリ（String）
#     _corrupt_pending: 破損と判定され、復旧が決まるまで保存を拒否するセーブ名と退避先（Dictionary）
#   ]
# }
extends RefCounted
## Named folders/state JSON. Never writes existing monsters, AI, items or presets.

const Documents = preload("res://data/json_documents.gd")
const Migration = preload("res://engine/save_migration.gd")
const DEFAULT_ROOT := "user://savedata"
# 世代の置き場所（プロファイル直下。セーブ一覧には出ない）と、保持する世代数です。
const BACKUP_DIR := "backups"
const MAX_GENERATIONS := 2
var root: String
# 読込で破損と判定したセーブ名ごとの退避先です。保留中の保存を拒否する判定に使います。
var _corrupt_pending: Dictionary = {}


# {
#   責務: [configured_root: タイトル画面とフィールド画面が共有する保存先を、環境変数KADOKA_GDSCRIPT_SAVE_ROOTまたは既定値から選びます]
#   処理: [1: 環境変数が空でなければその値を返し、空なら既定の保存先user://savedataを返します]
#   引数: []
#   戻り値: [result: 保存先のパス。user://形式または絶対パスです（String）]
# }
static func configured_root() -> String:
	# 二つの画面が別々の既定値を持つと、タイトルの一覧とフィールドの保存先がずれるため一か所で決めます。
	var configured := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	return DEFAULT_ROOT if configured.is_empty() else configured


# {
#   責務: [_init: フィールド・保存・保存先が利用する初期状態と依存を設定する]
#   処理: [1: フィールド・保存・保存先が利用する初期状態と依存を設定する]
#   引数: [save_root: 保存・基準ディレクトリ（String）]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(save_root: String) -> void:
	root = ProjectSettings.globalize_path(save_root).replace("\\", "/").simplify_path()


# {
#   責務: [validate_name: 名前を妥当性を検査する]
#   処理: [1: 名前を妥当性を検査する]
#   引数: [name: 名前（String）]
#   戻り値: [result: 名前を妥当性を検査するための結果（Dictionary）]
# }
static func validate_name(name: String) -> Dictionary:
	if name.is_empty() or name != name.strip_edges() or name in [".", ".."] or name.ends_with("."):
		return {"ok": false, "error": "invalid_name", "message": "セーブ名の空白・ドットを確認してください。"}
	for index in name.length():
		if name.unicode_at(index) < 32 or name[index] in '\\/:*?"<>|':
			return {"ok": false, "error": "invalid_name", "message": "セーブ名にパスや制御文字は使えません。"}
	var device := name.get_slice(".", 0).to_upper()
	if (
		device in ["CON", "PRN", "AUX", "NUL"]
		or (
			device
			in [
				"COM1",
				"COM2",
				"COM3",
				"COM4",
				"COM5",
				"COM6",
				"COM7",
				"COM8",
				"COM9",
				"LPT1",
				"LPT2",
				"LPT3",
				"LPT4",
				"LPT5",
				"LPT6",
				"LPT7",
				"LPT8",
				"LPT9",
			]
		)
	):
		return {"ok": false, "error": "invalid_name", "message": "Windowsの予約名は使えません。"}
	return {"ok": true, "name": name.left(40)}


# {
#   責務: [resolve_profile: プロファイルを解決する]
#   処理: [1: プロファイルを解決する]
#   引数: [name: 名前（String）]
#   戻り値: [result: プロファイルを解決するための結果（Dictionary）]
# }
func resolve_profile(name: String) -> Dictionary:
	var result := validate_name(name)
	if not result["ok"]:
		return result
	if not root.is_absolute_path():
		return {"ok": false, "error": "invalid_root", "message": "保存先には絶対パスを指定してください。"}
	var path := root.path_join(result["name"])
	var directory := DirAccess.open(root)
	if directory != null and directory.is_link(result["name"]):
		return {"ok": false, "error": "linked_profile", "message": "リンクされたセーブフォルダは使用できません。"}
	var inside := DirAccess.open(path)
	if inside != null:
		for child in ["state.json", "items", "meta.json", "monsters", "parties", BACKUP_DIR]:
			if inside.is_link(child):
				return {"ok": false, "error": "linked_profile", "message": "リンクされた保存データは使用できません。"}
	var backups := DirAccess.open(path.path_join(BACKUP_DIR))
	if backups != null:
		for index in range(1, MAX_GENERATIONS + 1):
			if backups.is_link("state.%d.json" % index):
				return {"ok": false, "error": "linked_profile", "message": "リンクされたバックアップは使用できません。"}
	return {"ok": true, "path": path, "name": result["name"]}


# {
#   責務: [list_profiles: タイトル画面の「つづきから」で選べる、保存先直下の名前付きセーブを列挙します。読み書きはしません]
#   処理: [
#     1: 保存先がまだない場合は、セーブなしの成功として空の一覧を返します
#     2: 隠しフォルダを含む保存先直下のフォルダごとに、resolve_profileと同じ名前・リンク検査を行い、state.json・退避済みの破損ファイル・戻せる書き終えた一時ファイルのどれかがあるセーブを残します。ファイルは動かしません
#     3: 選べないフォルダの理由を警告へ残し、名前を大文字小文字を区別しない自然順で並べて返します
#   ]
#   引数: []
#   戻り値: [result: ok・セーブ名の一覧names・除外したフォルダの説明warnings、または保存先を開けない理由（Dictionary）]
# }
func list_profiles() -> Dictionary:
	# 初回起動では保存先フォルダがないため、失敗ではなく「セーブなし」として扱います。
	if not root.is_absolute_path():
		return {"ok": false, "error": "invalid_root", "message": "保存先には絶対パスを指定してください。"}
	if not DirAccess.dir_exists_absolute(root):
		return {"ok": true, "names": [], "warnings": []}
	var directory := DirAccess.open(root)
	if directory == null:
		return {"ok": false, "error": "read_failed", "message": "保存先を開けません: " + root}
	# validate_nameはドットで始まる名前を許すため、Linux/macOSで隠しフォルダになるセーブも一覧に含めます。
	directory.include_hidden = true
	var names: Array[String] = []
	var warnings: Array[String] = []
	# 読込時と同じ検査を通らないフォルダは、一覧へ出しても開けないため除外します。
	for folder in directory.get_directories():
		var profile := resolve_profile(folder)
		if not profile["ok"] or profile["name"] != folder:
			warnings.append("%s: %s" % [folder, profile.get("message", "セーブ名は40文字以内にしてください。")])
		elif (
			FileAccess.file_exists(profile["path"].path_join("state.json"))
			or not _find_quarantined_state(profile["path"]).is_empty()
			or not Documents.find_interrupted(profile["path"].path_join("state.json")).is_empty()
		):
			names.append(folder)
	names.sort_custom(func(left: String, right: String): return left.naturalnocasecmp_to(right) < 0)
	return {"ok": true, "names": names, "warnings": warnings}


# {
#   責務: [load_profile: プロファイルのstate.jsonを読み込み、壊れていれば本体を退避して直前の世代を候補として返します]
#   処理: [
#     1: 名前を解決し、state.jsonを読んで整合性を検証します
#     2: 本体と退避ファイルの両方が無ければ、書き終えた一時ファイルを本体へ戻してから読み直します。一時ファイルがあるのに戻せなければrecovery_failedを返し、無ければ新規セーブとして扱います
#     3: 読めた値は、読込の入口で版を今の版まで変換した写しを返します（ファイルは書き換えません）。変換に失敗したら、退避せずそのエラーを返します
#     4: 読めない・検証に失敗した場合は、本体を.brokenへ退避してそのセーブを保留にし、最も新しい正常な世代を候補にして失敗を返します
#   ]
#   引数: [name: 名前（String）]
#   戻り値: [result: 成功時はok・value・digest。失敗時はok=false・error・messageと、壊れた時のbroken_pathおよび世代候補candidate（Dictionary）]
# }
func load_profile(name: String) -> Dictionary:
	var profile := resolve_profile(name)
	if not profile["ok"]:
		return profile
	var state_path: String = profile["path"].path_join("state.json")
	var loaded := Documents.read_object(state_path)
	# 本体が無い場合は退避ファイルを確認して新規セーブと破損セーブを区別します。
	if not loaded["ok"] and loaded["error"] == "not_found":
		var broken_path := _find_quarantined_state(profile["path"])
		if broken_path.is_empty():
			# 保存の途中で本体だけが消えた時は、書き終えた一時ファイルを戻して続きから読みます。
			if not Documents.recover_interrupted(state_path):
				var failure := _recovery_failure(state_path)
				return loaded if failure.is_empty() else failure
			loaded = Documents.read_object(state_path)
		else:
			# 過去の読込で退避した本体がある場合は、新規セーブとして扱いません。
			_corrupt_pending[profile["name"]] = broken_path
			return _recovery_result(profile["path"], "invalid_state", broken_path)
	if loaded["ok"] and _is_valid_state(loaded["value"]):
		# 版の変換は読込の入口だけで行います。失敗は壊れたセーブとして退避せず、そのまま返します。
		var migrated: Dictionary = Migration.migrate(loaded["value"])
		if not migrated["ok"]:
			return migrated
		loaded["value"] = migrated["value"]
		return loaded
	var recovered := _recover_from_generations(profile["path"], loaded)
	# 本体を退避した以上、復旧が決まるまで保存を拒否して本体の上書きを防ぎます。
	_corrupt_pending[profile["name"]] = recovered["broken_path"]
	return recovered


# {
#   責務: [_recovery_failure: 本体へ戻すべき一時ファイルが残っている状態を、セーブ未作成と区別する失敗にします]
#   処理: [1: 本体が無く、書き終えた一時ファイルがある時だけ失敗を返します。ファイルは変更しません]
#   引数: [state_path: 本体のパス（String）]
#   戻り値: [result: ok=false・error=recovery_failed・message。該当しなければ空（Dictionary）]
# }
static func _recovery_failure(state_path: String) -> Dictionary:
	if FileAccess.file_exists(state_path) or Documents.find_interrupted(state_path).is_empty():
		return {}
	return {
		"ok": false,
		"error": "recovery_failed",
		"message": "保存の途中で止まったセーブを元に戻せません。ほかのソフトがファイルを開いていないか確認してください。",
	}


# {
#   責務: [restore_profile: 破損と判定されたセーブを、利用者が確認した世代と同じ記録で本体へ書き戻して復旧します。世代・退避済みファイルは変更しません]
#   処理: [
#     1: load_profileで本体を検査し、本体が正常なら何も書かずに拒否します。破損以外の失敗はそのまま返します
#     2: 候補の世代が無い、または退避に失敗して本体が残っている場合は、上書きせずに理由を返します
#     3: 候補のdigestが確認時の値と違う（空文字を含む）場合は、別の記録を書き戻さないよう上書きせずに拒否します
#     4: 候補の値をatomicに本体へ書き、成功した時だけ保留を解いて、書き直した本体のdigestを返します
#   ]
#   引数: [
#     name: 復旧するセーブ名（String）
#     expected_digest: 利用者が確認画面で見た候補のdigest。空文字なら一致しません（String）
#   ]
#   戻り値: [result: 成功時はok・generation・digest。失敗時はok=false・error・message（Dictionary）]
# }
func restore_profile(name: String, expected_digest: String) -> Dictionary:
	var loaded := load_profile(name)
	if loaded["ok"]:
		return {"ok": false, "error": "not_corrupt", "message": "セーブは壊れていないため、復旧は不要です。"}
	if loaded["error"] != "corrupt":
		return loaded
	var profile := resolve_profile(name)
	if not profile["ok"]:
		return profile
	if not loaded.has("candidate"):
		return {"ok": false, "error": "no_generation", "message": "戻せる記録がありません。壊れたファイルは残してあります。"}
	var state_path: String = profile["path"].path_join("state.json")
	# 退避に失敗して本体が残っている時は、上書きすると壊れた本体を失うため書き戻しません。
	if str(loaded.get("broken_path", "")).is_empty() or FileAccess.file_exists(state_path):
		return {"ok": false, "error": "quarantine_failed", "message": "壊れたセーブを退避できなかったため、復旧しません。"}
	var candidate: Dictionary = loaded["candidate"]
	# 確認画面の後に世代が消えたり置き換わったりした時は、見ていない記録を書き戻さないよう止めます。
	if str(candidate.get("digest", "")) != expected_digest:
		return {"ok": false, "error": "candidate_changed", "message": "確認した記録が変わりました。もう一度選んでください。"}
	var written := Documents.write_atomic(state_path, candidate["value"])
	if not written["ok"]:
		return written
	_corrupt_pending.erase(profile["name"])
	# 書き戻した本体のdigestを返すため、世代の値ではなく書いたファイルを読み直します。
	var restored := Documents.read_object(state_path)
	return {"ok": true, "generation": candidate["generation"], "digest": restored.get("digest", "")}


# {
#   責務: [_is_valid_state: 保存の版キー、または旧形式の地図IDとプレイヤー辞書を持つstateを判定します。未知キーは許容します]
#   処理: [1: 値が辞書で、schema_versionまたは旧形式のmap_idとplayer辞書を持つか調べます]
#   引数: [value: 読み込んだstate（Variant）]
#   戻り値: [result: 最低限の整合性を満たすか（bool）]
# }
static func _is_valid_state(value: Variant) -> bool:
	return value is Dictionary and (value.has("schema_version") or (value.has("map_id") and value.get("player") is Dictionary))


# {
#   責務: [_find_quarantined_state: 退避済みの破損state.jsonをプロファイル内から探します]
#   処理: [1: プロファイル内の退避名に一致するファイルを探し、見つかったパスを返します]
#   引数: [path: プロファイルのフォルダ（String）]
#   戻り値: [result: 退避ファイルの絶対パス。存在しなければ空文字（String）]
# }
static func _find_quarantined_state(path: String) -> String:
	var directory := DirAccess.open(path)
	if directory == null:
		return ""
	for filename in directory.get_files():
		if filename.begins_with("state.json.") and filename.ends_with(".broken"):
			return path.path_join(filename)
	return ""


# {
#   責務: [_generation_path: 世代ファイルのパスを求めます]
#   処理: [1: プロファイル直下のbackupsフォルダ内の、世代番号つきファイル名を返します]
#   引数: [
#     path: プロファイルのフォルダ（String）
#     index: 世代番号。1が最新（int）
#   ]
#   戻り値: [result: 世代ファイルのパス（String）]
# }
static func _generation_path(path: String, index: int) -> String:
	return path.path_join(BACKUP_DIR).path_join("state.%d.json" % index)


# {
#   責務: [_rotate_generations: 本体の保存成功後に退避済みの直前状態を最新世代へ移します]
#   処理: [
#     1: 最も古い世代を削除し、残りを1つずつ古い側へ移します
#     2: 保存前に複製したstate.jsonを最新の世代へ移します
#   ]
#   引数: [
#     path: プロファイルのフォルダ（String）
#     staged: 保存前の複製ファイル（String）
#   ]
#   戻り値: [result: 世代の更新に成功したか（bool）。更新失敗時は退避済みファイルを残します]
# }
func _rotate_generations(path: String, staged: String) -> bool:
	# 古い順に並べ替え、上限を超えた世代は削除します。
	for index in range(MAX_GENERATIONS, 1, -1):
		var older := _generation_path(path, index)
		var newer := _generation_path(path, index - 1)
		if FileAccess.file_exists(newer) and DirAccess.rename_absolute(newer, older) != OK:
			return false
	return DirAccess.rename_absolute(staged, _generation_path(path, 1)) == OK


# {
#   責務: [_recover_from_generations: 壊れた本体を.brokenへ退避し、最も新しい正常な世代を候補として返します]
#   処理: [
#     1: 本体を削除せず、未使用の.broken名へ移します
#     2: 新しい世代から順に読み、検証に通った最初のものを候補にします
#     3: 候補が無ければ候補なしの失敗を返します
#   ]
#   引数: [
#     path: プロファイルのフォルダ（String）
#     loaded: 本体の読込結果（Dictionary）
#   ]
#   戻り値: [result: ok=false・error=corrupt・message・broken_path、候補があればcandidate（Dictionary）]
# }
func _recover_from_generations(path: String, loaded: Dictionary) -> Dictionary:
	var state_path := path.path_join("state.json")
	# 既存の.brokenを上書きしないよう、空いている番号の名前を選びます。
	var broken_path := state_path + ".broken"
	var counter := 1
	while FileAccess.file_exists(broken_path):
		counter += 1
		broken_path = "%s.%d.broken" % [state_path, counter]
	if DirAccess.rename_absolute(state_path, broken_path) != OK:
		broken_path = ""
	return _recovery_result(path, str(loaded.get("error", "invalid_state")), broken_path)


# {
#   責務: [_recovery_result: 破損の理由と最も新しい正常なバックアップ候補を返します]
#   処理: [1: 世代を新しい順に調べ、正常で今の版へ移行できる最初の候補を破損結果へ追加します]
#   引数: [
#     path: プロファイルのフォルダ（String）
#     reason: 破損理由（String）
#     broken_path: 退避先（String）
#   ]
#   戻り値: [result: 破損結果と利用可能な復旧候補（Dictionary）]
# }
func _recovery_result(path: String, reason: String, broken_path: String) -> Dictionary:
	var result := {
		"ok": false,
		"error": "corrupt",
		"message": "セーブが壊れています: " + reason,
		"broken_path": broken_path,
	}
	for index in range(1, MAX_GENERATIONS + 1):
		var candidate := Documents.read_object(_generation_path(path, index))
		# 移行できない世代（新しい版や壊れた版）は、復旧で書き戻しても読めないため候補にせず、次の世代を調べます。
		# 候補の値は元の版のまま残します。書き戻した後の読込で移行されるためです。
		if candidate["ok"] and _is_valid_state(candidate["value"]) and Migration.migrate(candidate["value"])["ok"]:
			candidate["generation"] = index
			# 世代ファイルは保存時に直前の本体をコピーして作るため、更新時刻は中身を保存した時刻ではなく、次の保存で置き換わった時刻です。
			# 中身はその時刻より前に保存されたものなので、確認画面にはこの時刻を「より前に保存した記録」として出します。
			candidate["replaced_at"] = FileAccess.get_modified_time(_generation_path(path, index))
			result["candidate"] = candidate
			break
	return result


# {
#   責務: [save_profile: プロファイルを保存する]
#   処理: [
#     1: 破損で保留中のセーブは拒否します。途中で止まったセーブを戻せなければ何も書かずにrecovery_failedを返し、次に期待digestを照合します
#     2: 今より新しい版や変換できない本体は、書く前に理由付きで拒否します
#     3: 既存の正常な本体を退避用ファイルへ複製し、新しい本体の書込成功後だけ世代を更新します
#   ]
#   引数: [
#     name: 名前（String）
#     value: 値（Dictionary）
#     expected_digest: expected・digest（String）
#     inventory: inventory（Dictionary）
#   ]
#   戻り値: [result: プロファイルを保存するための結果（Dictionary）]
# }
func save_profile(name: String, value: Dictionary, expected_digest: String, inventory: Dictionary) -> Dictionary:
	var profile := resolve_profile(name)
	if not profile["ok"]:
		return profile
	# 破損を退避したセーブは、復旧が決まるまで本体を書き換えません。
	if (
		_corrupt_pending.has(profile["name"])
		or (
			not FileAccess.file_exists(profile["path"].path_join("state.json"))
			and not _find_quarantined_state(profile["path"]).is_empty()
		)
	):
		return {"ok": false, "error": "corrupt_load_pending", "message": "セーブが壊れているため保存できません。復旧が決まるまで本体は上書きしません。"}
	var path: String = profile["path"]
	# 本体を読む前に、保存の途中で消えた本体を書き終えた一時ファイルから戻します。退避済みのセーブは戻さず、保留の判定に任せます。
	if _find_quarantined_state(path).is_empty():
		var state_path := path.path_join("state.json")
		if not Documents.recover_interrupted(state_path):
			var failure := _recovery_failure(state_path)
			if not failure.is_empty():
				return failure
	var current := Documents.read_object(path.path_join("state.json"))
	if not current["ok"] and current["error"] != "not_found":
		return current
	var digest: String = current.get("digest", "")
	if digest != expected_digest:
		return {"ok": false, "error": "changed", "message": "セーブが外部で変更されました。読み込み直してください。"}
	if not current["ok"]:
		var prepared := _prepare_profile(path, profile["name"], inventory)
		if not prepared["ok"]:
			return prepared
	var staged := ""
	if current["ok"]:
		if not _is_valid_state(current["value"]):
			return {"ok": false, "error": "corrupt", "message": "セーブが壊れています。"}
		# 今より新しい版や変換できない本体は、書くと内容を失うため、書き込みの前に理由付きで拒否します。
		var readable: Dictionary = Migration.migrate(current["value"])
		if not readable["ok"]:
			return readable
		if current["value"] != value:
			# 本体の置換が失敗しても、既存世代を変更しないよう専用ファイルへ複製します。
			var backup_dir := path.path_join(BACKUP_DIR)
			if DirAccess.make_dir_recursive_absolute(backup_dir) != OK:
				return {"ok": false, "error": "backup_failed", "message": "バックアップフォルダを作れません。"}
			staged = backup_dir.path_join(".state." + Crypto.new().generate_random_bytes(12).hex_encode() + ".tmp")
			if DirAccess.copy_absolute(path.path_join("state.json"), staged) != OK:
				return {"ok": false, "error": "backup_failed", "message": "現在のセーブを退避できません。"}
	var written := Documents.write_atomic(path.path_join("state.json"), value)
	if not staged.is_empty():
		if written["ok"]:
			if not _rotate_generations(path, staged):
				written["backup_warning"] = "世代の更新に失敗しました。直前の本体は退避ファイルに保持しました。"
		elif FileAccess.file_exists(path.path_join("state.json")):
			# 本体が残っている時だけ退避を消します。本体が無い時は、退避が戻し元として役立つ場合があるため残します。
			DirAccess.remove_absolute(staged)
	return written


# {
#   責務: [_prepare_profile: プロファイルを準備する]
#   処理: [1: プロファイルを準備する]
#   引数: [
#     path: パス（String）
#     name: 名前（String）
#     inventory: inventory（Dictionary）
#   ]
#   戻り値: [result: プロファイルを準備するための結果（Dictionary）]
# }
func _prepare_profile(path: String, name: String, inventory: Dictionary) -> Dictionary:
	for folder in ["", "monsters", "items", "parties"]:
		var error := DirAccess.make_dir_recursive_absolute(path.path_join(folder))
		if error != OK:
			return {"ok": false, "error": "mkdir_failed", "message": "保存フォルダを作成できません: " + path}
	var initial := {
		"items/items.json": {"schema_version": 1, "items": inventory},
		"meta.json": {"schema_version": 1, "name": name, "created_at": Time.get_datetime_string_from_system()},
	}
	for relative: String in initial:
		if not FileAccess.file_exists(path.path_join(relative)):
			var result := Documents.write_atomic(path.path_join(relative), initial[relative])
			if not result["ok"]:
				return result
	return {"ok": true}
