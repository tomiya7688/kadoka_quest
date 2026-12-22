# {
#   責務: [run_save_backup_probe: テストが渡す専用の保存先で、セーブ世代の保存・読込・復旧候補を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	# 要求ファイルは専用の保存先とセーブ名を指定するため、実際のセーブには触れません。
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var store := SaveStore.new(request["save_root"])
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match action["kind"]:
			"load":
				results.append(store.load_profile(request["name"]))
			"save":
				# 直前の読込のdigestを期待値に使えるよう、保存前に読み直します。
				var current := _state_digest(store, request["name"])
				results.append(store.save_profile(request["name"], action["value"], current, {}))
			"names":
				results.append(store.list_profiles())
			"restore":
				results.append(store.restore_profile(request["name"], action.get("expected", "")))
	print("KADOKA_SAVE_BACKUP_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_state_digest: 現在のstate.jsonのdigestを求めます。無ければ空文字です]
#   処理: [1: 名前を解決し、state.jsonの内容のsha256を返します]
#   引数: [
#     store: 保存先（RefCounted）
#     name: セーブ名（String）
#   ]
#   戻り値: [result: digest。state.jsonが無い時は空文字（String）]
# }
func _state_digest(store: RefCounted, name: String) -> String:
	var profile: Dictionary = store.resolve_profile(name)
	if not profile["ok"]:
		return ""
	var path: String = profile["path"].path_join("state.json")
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path).sha256_text()
