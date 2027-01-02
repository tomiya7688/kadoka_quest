# {
#   責務: [run_ai_edit_probe: テストが渡す専用の保存先で、個体のAIの表示・行動指針の切り替え・初期化を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const Repository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Persistence = preload("res://application/field_persistence.gd")
const AiEdit = preload("res://application/ai_edit.gd")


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
	# 探索と同じブロック定義を渡し、位置の検査が本番と同じ条件になるようにします。
	var persistence = Persistence.new(
		repository, SaveStore.new(str(request["save_root"])), repository.load_blocks(), str(request["name"])
	)
	var service := AiEdit.new(persistence)
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match str(action["kind"]):
			"options":
				results.append(service.options(str(action["id"])))
			"cycle":
				results.append(service.cycle_tactic(str(action["id"]), str(action.get("digest", ""))))
			"reset":
				results.append(service.reset_ai(str(action["id"]), str(action.get("digest", ""))))
			"ai":
				results.append(persistence.read_monster_ai(str(action["id"])))
			"cycle_chain":
				# 続けて切り替える時は、直前の結果のダイジェストを次の操作へ渡します。
				var chain: Array = []
				var first: Dictionary = service.options(str(action["id"]))
				chain.append(first)
				var digest := str(first.get("digest", ""))
				for _step in range(int(action.get("count", 1))):
					var step: Dictionary = service.cycle_tactic(str(action["id"]), digest)
					chain.append(step)
					digest = str(step.get("digest", ""))
				results.append(chain)
			_:
				results.append({"ok": false, "message": "unknown_action"})
	print("KADOKA_AI_EDIT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
