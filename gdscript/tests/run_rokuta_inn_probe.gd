# {
#   責務: [run_rokuta_inn_probe: 環境変数で指定した地図の宿屋イベントを実Godotのフィールドで使い、味方のHP・MPが全快になって保存されることを確認します]
#   フィールド: [FIELD_SCENE: フィールド画面のシーンパス（String）]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"


# {
#   責務: [_initialize: 指定の地図を開き、宿屋イベントを処理して、前後の保存内容と表示文を結果として出力します]
#   処理: [
#     1: KADOKA_GDSCRIPT_SAVE_ROOT が空、または user:// で始まる時は、場面を作る前に失敗として終了します。
#     2: KADOKA_INN_MAP の地図を開き、失敗したら終了コード1で終了します。宿屋イベントを探します。
#     3: 宿屋イベントを処理し、表示文と保存内容を記録します。
#     4: 結果をbase64のJSONで出力し、終了コード0で終了します。
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	# 一般のプロフィール（user://）へ書き込まないよう、成果物内の保存先だけを許可します。
	if save_root.is_empty() or save_root.begins_with("user://"):
		push_error("宿屋の検査には KADOKA_GDSCRIPT_SAVE_ROOT に成果物内の保存先（user://以外）を指定してください。")
		quit(1)
		return
	var map_id := OS.get_environment("KADOKA_INN_MAP")
	var result := {"map_id": map_id}
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	if not field.open_map(map_id):
		push_error("地図を開けませんでした: " + map_id)
		quit(1)
		return
	var inn := {}
	for event: Dictionary in field.session.world.get("events", []):
		if event.get("type") == "inn":
			inn = event
	result["inn"] = inn
	result["saved_before"] = _saved_state(field)
	field._handle_event(inn)
	result["status_first"] = field.status.text
	result["saved_after"] = _saved_state(field)
	print("KADOKA_ROKUTA_INN_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0)


# {
#   責務: [_saved_state: ディスク上のセーブ（state.json）の内容を読み直して返します]
#   処理: [1: 保存済みの読込経路で現在のセーブを読み、値を返します]
#   引数: [field: 保存先を持つフィールド]
#   戻り値: [result: セーブ状態（Dictionary）。読めなければ空]
# }
func _saved_state(field: Control) -> Dictionary:
	var loaded: Dictionary = field.persistence.load_position()
	return loaded.get("value", {}) if loaded["ok"] else {}
