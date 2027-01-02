# {
#   責務: [run_preset_update_probe: テストが渡す専用の保存先で、編成プリセットの一覧と上書き保存を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const Repository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Persistence = preload("res://application/field_persistence.gd")
const Presets = preload("res://application/party_presets.gd")
const Editor = preload("res://application/party_editor.gd")
const Store = preload("res://data/party_preset_store.gd")


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、結果を一行で出力します]
#   処理: [1: 要求を読み、操作ごとの結果を集めてbase64のJSONで出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）。要求が読めない時は非ゼロで終了します]
# }
func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(2)
		return
	var request: Variant = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	if not request is Dictionary:
		quit(2)
		return
	# 要求ファイルは専用の保存先とセーブ名を指定するため、実際のセーブには触れません。
	var repository = Repository.new(str(request["content_root"]))
	var persistence = Persistence.new(
		repository, SaveStore.new(str(request["save_root"])), repository.load_blocks(), str(request["name"])
	)
	var presets := Presets.new(persistence)
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match str(action["kind"]):
			"catalog":
				results.append(presets.read_catalog())
			"load":
				var editor = Editor.new(persistence)
				results.append(presets.load_draft(str(action["filename"]), editor))
			"update":
				results.append(presets.update_existing(str(action["filename"]), action["members"]))
			"save":
				results.append(presets.save_new(str(action["name"]), action["members"]))
			"document":
				results.append(_document(presets, str(action["filename"])))
			_:
				results.append({"ok": false, "message": "unknown_action"})
	print("KADOKA_PRESET_UPDATE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_document: 指定のプリセットを、一覧と同じ入口（中断の復旧を含む）で読み、内容を返します]
#   処理: [
#     1: 保存先の場所を求め、取れなければその理由を返します
#     2: 保存先のread_documentで、中断した書込みを戻してから文書を読みます
#   ]
#   引数: [
#     presets: 編成プリセットの窓口（RefCounted）
#     filename: 読むプリセットのファイル名（String）
#   ]
#   戻り値: [result: 読んだ文書の結果（Dictionary）]
# }
func _document(presets: RefCounted, filename: String) -> Dictionary:
	var profile: Dictionary = presets._profile()
	if not profile["ok"]:
		return profile
	return Store.new(profile["path"]).read_document(filename)
