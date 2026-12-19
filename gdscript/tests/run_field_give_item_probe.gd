# {
#   責務: [run_field_give_item_probe: 実際のフィールド画面の_handle_eventを通して、一度きりのgive_itemの入手と表示を検証します]
#   フィールド: []
# }
extends SceneTree


# {
#   責務: [_initialize: 要求ファイルの操作を順に実行し、各操作後の表示文を一行で出力します]
#   処理: [
#     1: field.tscnを作成し、保存先は環境変数のセーブを使います
#     2: openでマップを開き、interactでマップ上のイベントを、raw_eventで指定した辞書をそのまま_handle_eventへ渡します
#     3: clear_map_idは現在のマップ定義からidを消し、idが取れない場合を再現します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	root.size = Vector2i(960, 540)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	scene.set_process(false)
	await process_frame
	var results: Array = []
	for action: Dictionary in request["actions"]:
		match action["kind"]:
			"open":
				scene.open_map(action["map_id"], action.get("entry", {}))
			"interact":
				# マップ定義にある実イベントを、探索セッションが返す形のまま渡します。
				for event: Dictionary in scene.session.world.get("events", []):
					if event.get("id") == action["event_id"]:
						scene._handle_event(event.duplicate(true))
			"raw_event":
				scene._handle_event(action["event"])
			"clear_map_id":
				scene.session.world.erase("id")
		results.append(scene.status.text)
	print("KADOKA_FIELD_GIVE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(results)))
	quit(0)
