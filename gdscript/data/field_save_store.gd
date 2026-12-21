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
		for child in ["state.json", "items", "meta.json", "monsters", "parties"]:
			if inside.is_link(child):
				return {"ok": false, "error": "linked_profile", "message": "リンクされた保存データは使用できません。"}
	return {"ok": true, "path": path, "name": result["name"]}


# {
#   責務: [list_profiles: タイトル画面の「つづきから」で選べる、保存先直下の名前付きセーブを列挙します。読み書きはしません]
#   処理: [
#     1: 保存先がまだない場合は、セーブなしの成功として空の一覧を返します
#     2: 隠しフォルダを含む保存先直下のフォルダごとに、resolve_profileと同じ名前・リンク検査を行い、state.jsonがあるものだけを残します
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
		elif FileAccess.file_exists(profile["path"].path_join("state.json")):
			names.append(folder)
	names.sort_custom(func(left: String, right: String): return left.naturalnocasecmp_to(right) < 0)
	return {"ok": true, "names": names, "warnings": warnings}


# {
#   責務: [load_profile: プロファイルのstate.jsonを読み込み、壊れていれば本体を退避して直前の世代を候補として返します]
#   処理: [
#     1: 名前を解決し、state.jsonを読んで整合性を検証します
#     2: 読込成功なら、そのまま返します。本体が無い場合も壊れとは扱わず、そのまま返します
#     3: 読めない・検証に失敗した場合は、本体を.brokenへ退避してそのセーブを保留にし、最も新しい正常な世代を候補にして失敗を返します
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
	# 本体が無いだけなら新規セーブとして扱うため、壊れ扱いにしません。
	if not loaded["ok"] and loaded["error"] == "not_found":
		return loaded
	if loaded["ok"] and _is_valid_state(loaded["value"]):
		return loaded
	var recovered := _recover_from_generations(profile["path"], loaded)
	# 本体を退避した以上、復旧が決まるまで保存を拒否して本体の上書きを防ぎます。
	_corrupt_pending[profile["name"]] = recovered["broken_path"]
	return recovered


# {
#   責務: [_is_valid_state: 保存の版キーを持つ辞書かという最低限の整合性を判定します。未知のキーは破損にしません]
#   処理: [1: 値が辞書で、schema_versionキーを持つかだけを調べます]
#   引数: [value: 読み込んだstate（Variant）]
#   戻り値: [result: 最低限の整合性を満たすか（bool）]
# }
static func _is_valid_state(value: Variant) -> bool:
	return value is Dictionary and value.has("schema_version")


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
#   責務: [_rotate_generations: 保存前に現在の本体を世代として退避し、古い世代を削除します]
#   処理: [
#     1: 最も古い世代を削除し、残りを1つずつ古い側へ移します
#     2: 現在のstate.jsonを最新の世代へ複製します
#   ]
#   引数: [path: プロファイルのフォルダ（String）]
#   戻り値: [result: なし（void）。退避に失敗しても保存自体は止めません]
# }
func _rotate_generations(path: String) -> void:
	if DirAccess.make_dir_recursive_absolute(path.path_join(BACKUP_DIR)) != OK:
		return
	# 古い順に並べ替え、上限を超えた世代は削除します。
	for index in range(MAX_GENERATIONS, 1, -1):
		var older := _generation_path(path, index)
		if FileAccess.file_exists(older):
			DirAccess.remove_absolute(older)
		var newer := _generation_path(path, index - 1)
		if FileAccess.file_exists(newer):
			DirAccess.rename_absolute(newer, older)
	DirAccess.copy_absolute(path.path_join("state.json"), _generation_path(path, 1))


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
	var result := {
		"ok": false,
		"error": "corrupt",
		"message": "セーブが壊れています: " + str(loaded.get("error", "invalid_state")),
		"broken_path": broken_path,
	}
	for index in range(1, MAX_GENERATIONS + 1):
		var candidate := Documents.read_object(_generation_path(path, index))
		if candidate["ok"] and _is_valid_state(candidate["value"]):
			candidate["generation"] = index
			result["candidate"] = candidate
			break
	return result


# {
#   責務: [save_profile: プロファイルを保存する]
#   処理: [1: 破損で保留中のセーブは拒否し、期待digestを照合し、既存の正常な本体があれば世代として退避してから、新しい本体を書き込む]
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
	if _corrupt_pending.has(profile["name"]):
		return {"ok": false, "error": "corrupt_load_pending", "message": "セーブが壊れているため保存できません。復旧が決まるまで本体は上書きしません。"}
	var path: String = profile["path"]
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
	elif _is_valid_state(current["value"]):
		# 既存の正常な本体だけを世代として残します。
		_rotate_generations(path)
	return Documents.write_atomic(path.path_join("state.json"), value)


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
