# {
#   責務: [run_event_request_field_probe: 実際のフィールド画面にキー入力を送り、実データの頼みごとを「足りない→やめる→渡す→2回目」の順に確かめ、各場面の状態を1行で出力します]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")

# 操作の結果を集める並びです。キーごとに画面の状態を記録し、テスト側で照合します。
var snapshots: Array = []
var items_path := ""
var state_path := ""


# {
#   責務: [_initialize: 要求ファイルを読み、実フィールド画面で頼みごとの一連のキー操作を実行して結果を出力します]
#   処理: [
#     1: 画面を960x540で作り、greenwoodのりんごの頼みごとの正面に立たせます
#     2: 所持品の増減は、保存された所持品への通常の入手・消費で行い、キーはInputへ送ります
#     3: 各場面の状態を記録し、最後にbase64のJSONで出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	items_path = request["items_path"]
	state_path = request["state_path"]
	root.size = Vector2i(960, 540)
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	scene.open_map("greenwood", {"x": 27, "y": 7, "direction": "right"})
	await process_frame
	var saves := SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT"))
	var fixture := Inventory.new(saves, "default")
	# 1. りんごが2個しかない時は、文と道具の数だけを出し、選択肢は出しません。
	await _press(KEY_E)
	_record("short", scene)
	await _press(KEY_ESCAPE)
	# 2. りんごを3個にして話しかけると、「渡す」と「やめる」が出ます。
	fixture.gain("apple", 1)
	await _press(KEY_E)
	await _finish_text(scene)
	_record("enough", scene)
	# 3. 選択肢の表示中は、移動・保存・読込・台帳が動きません。
	await _hold(KEY_LEFT)
	await _press(KEY_F5)
	await _press(KEY_F9)
	await _press(KEY_F6)
	_record("blocked_while_choices", scene)
	# 3b. Escは選択肢を閉じ、待っている頼みごとを消します。何も書きません。
	await _press(KEY_ESCAPE)
	_record("esc_closed", scene)
	await _press(KEY_E)
	# 4. 「やめる」は、何も書かずに会話を閉じます。
	await _finish_text(scene)
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	_record("decline", scene)
	# 4b. 別の住民との会話で choice_selected(0) が届いても、待っている頼みごとが無いので何も実行しません。
	scene.chrome.show_dialogue("住民", "こんにちは")
	await process_frame
	scene.chrome.choice_selected.emit(0)
	await process_frame
	_record("stray_other_dialogue", scene)
	await _press(KEY_ESCAPE)
	# 5. 選択肢の表示中に所持品が減っていたら、「渡す」は何も書かず理由を出します。
	await _press(KEY_E)
	fixture.consume("apple", 1)
	await _finish_text(scene)
	_record("reopened_before_shrink", scene)
	await _press(KEY_ENTER)
	_record("shrunk_refused", scene)
	await _press(KEY_ESCAPE)
	# 6. 取り戻して「渡す」を選ぶと、りんごを3個減らし、カゴを1つ、お金を20増やします。
	fixture.gain("apple", 1)
	await _press(KEY_E)
	await _finish_text(scene)
	await _press(KEY_ENTER)
	_record("delivered", scene)
	# 7. 渡した後の話しかけは、お礼の文だけを出し、何も書きません。
	await _press(KEY_ESCAPE)
	await _press(KEY_E)
	_record("claimed_again", scene)
	await _press(KEY_ESCAPE)
	# 8. 会話を閉じた後は移動できることを、操作が本当に届くことの対照として確かめます。
	await _hold(KEY_LEFT)
	_record("moved_after_close", scene)
	# 対照: 会話が閉じた後のF5は保存するため、選択肢の中で止めたF5の結果と区別できます。
	await _press(KEY_F5)
	_record("saved_after_close", scene)
	print("KADOKA_EVENT_REQUEST_FIELD_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(snapshots)))
	quit(0)


# {
#   責務: [_finish_text: 会話の文字送りを全文まで進め、選択肢が操作できる状態にします]
#   処理: [
#     1: 会話枠に全文を出させます
#     2: フォーカスの移動を1フレーム待ちます
#   ]
#   引数: [scene: フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _finish_text(scene) -> void:
	scene.chrome.dialogue_frame.reveal_all()
	await process_frame


# {
#   責務: [_press: 1つのキーを押して離し、フィールド画面に処理させます]
#   処理: [1: 押下を送って1フレーム待ち、解放を送って1フレーム待ちます]
#   引数: [
#     code: 物理キーのコード（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(code: int) -> void:
	Input.parse_input_event(_key(code, true))
	await process_frame
	Input.parse_input_event(_key(code, false))
	# 押下の後の処理（会話の閉じる・遅らせた表示）が終わるまで待ちます。
	for _i in 3:
		await process_frame


# {
#   責務: [_hold: 1つのキーを数フレーム押し続け、方向キーの移動が起きるかを確かめます]
#   処理: [1: 押下を送り、数フレーム待ってから解放を送ります]
#   引数: [
#     code: 物理キーのコード（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _hold(code: int) -> void:
	Input.parse_input_event(_key(code, true))
	for _i in 4:
		await process_frame
	Input.parse_input_event(_key(code, false))
	await process_frame


# {
#   責務: [_key: 物理キーのイベントを作ります]
#   処理: [1: 物理キーと押下の状態を入れたキーイベントを返します]
#   引数: [
#     code: 物理キーのコード（int）
#     pressed: 押下ならtrue（bool）
#   ]
#   戻り値: [result: キーイベント（InputEventKey）]
# }
func _key(code: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


# {
#   責務: [_record: 今の画面の状態を、テストが照合する値として記録します]
#   処理: [
#     1: 文・会話・選択肢・待ちの頼みごと・メニューの有効状態を集めます
#     2: 選択肢と会話の枠が960x540に収まるかを、枠の位置から求めます
#     3: 所持品とセーブ状態の文字列を読み、探索位置を加えて記録します
#   ]
#   引数: [
#     label: 場面の名前（String）
#     scene: フィールド画面（Node）
#   ]
#   戻り値: [result: なし（void）]
# }
func _record(label: String, scene) -> void:
	var screen := Rect2(Vector2.ZERO, Vector2(960, 540))
	var dialogue_rect: Rect2 = scene.chrome.dialogue.get_global_rect()
	var labels: Array = []
	var inside := true
	for button: Control in scene.chrome.dialogue_choices.get_children():
		labels.append(button.text)
		var rect := button.get_global_rect()
		inside = inside and screen.encloses(rect) and dialogue_rect.encloses(rect)
	(
		snapshots
		. append(
			{
				"label": label,
				"status": scene.status.text,
				"dialogue_visible": scene.chrome.dialogue.visible,
				"dialogue_text": scene.chrome.dialogue_text.text,
				"choices": labels,
				"choices_open": scene.chrome.choices_open(),
				"buttons_inside_screen": inside,
				"dialogue_inside_screen": screen.encloses(dialogue_rect),
				"menu_disabled": scene.chrome.menu_button.disabled,
				"pending": not scene.pending_request.is_empty(),
				"items": FileAccess.get_file_as_string(items_path),
				"state": FileAccess.get_file_as_string(state_path),
				"x": scene.session.x,
				"y": scene.session.y,
				"roster_visible": scene.roster_view.visible,
				"focus": _focus_name(scene),
			}
		)
	)


# {
#   責務: [_focus_name: 今キーボードの焦点がある会話の選択肢の文字を返します。診断のための記録です]
#   処理: [1: 焦点の持ち主が会話の選択肢なら、その文字を返し、それ以外は空文字を返します]
#   引数: [
#     scene: フィールド画面（Node）
#   ]
#   戻り値: [result: 焦点のある選択肢の文字（String）。無ければ空文字]
# }
func _focus_name(scene) -> String:
	var owner: Control = scene.get_viewport().gui_get_focus_owner()
	return owner.text if owner is Button else ""
