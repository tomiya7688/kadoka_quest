# {
#   責務: [run_rename_probe: テストが渡す専用の保存先で、個体の名前の表示と保存を実Godotで順に実行します]
#   フィールド: []
# }
extends SceneTree

const Repository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Persistence = preload("res://application/field_persistence.gd")
const NameEdit = preload("res://application/name_edit.gd")
const RenameView = preload("res://ui/rename_view.gd")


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
	var service := NameEdit.new(persistence)
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match str(action["kind"]):
			"options":
				results.append(service.options(str(action["id"])))
			"rename":
				results.append(service.rename(str(action["id"]), str(action.get("digest", "")), str(action["text"])))
			"monster":
				results.append(persistence.read_monster(str(action["id"])))
			"view":
				results.append(await _view(service, action))
			_:
				results.append({"ok": false, "message": "unknown_action"})
	print("KADOKA_RENAME_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)


# {
#   責務: [_view: 名前変更の画面を実際に組み、入力欄へ文字を入れて決定した時に渡される名前を返します]
#   処理: [
#     1: 個体の名前の読取結果を作り、画面を組み立てて、今の名前を入れます
#     2: 入力欄へ指定の文字を挿入し、決定ボタンを押して、通知された名前を集めます
#     3: 入力欄の最終的な文字と、通知された名前の並びを返します
#   ]
#   引数: [
#     service: 名前変更の窓口（RefCounted）
#     action: 個体IDと入力する文字列を持つ要求（Dictionary）
#   ]
#   戻り値: [result: 入力欄の文字と通知された名前の並び（Dictionary）]
# }
func _view(service: RefCounted, action: Dictionary) -> Dictionary:
	var options: Dictionary = service.options(str(action["id"]))
	if not options["ok"]:
		return options
	var view: VBoxContainer = RenameView.new()
	root.add_child(view)
	# 入口の時点では組み立てが済んでいないため、1フレーム待ってから入力欄を使います。
	await process_frame
	var chosen: Array = []
	view.chosen.connect(func(_monster_id: String, name: String, _digest: String): chosen.append(name))
	view.show_options(options)
	# 画面の選択（全体を選んでから入力）に代えて、空にした入力欄へ貼付けと同じ挿入をします。
	view.input.clear()
	view.input.insert_text_at_caret(str(action["text"]))
	var typed: String = view.input.text
	view.decide_button.pressed.emit()
	view.queue_free()
	return {"ok": true, "input": typed, "chosen": chosen}
