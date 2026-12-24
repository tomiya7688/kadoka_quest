# {
#   責務: [run_dialogue_field_input_probe: 実フィールド画面へ Viewport.push_input で決定キー・Esc・割当変更を送り、会話枠の文字送りと操作の受け渡しを確かめます]
#   フィールド: []
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const KeyBindings = preload("res://engine/key_bindings.gd")

# 検査の失敗を集める並びです。空なら合格です。
var failures: Array[String] = []
# 選択肢で選ばれた番号を、受け取った順に集めます。
var picked: Array[int] = []
var items_path := ""
var state_path := ""


# {
#   責務: [_initialize: 要求ファイルを読み、実フィールド画面で会話枠の入力検査を行い、結果を1行で出力して終了します]
#   処理: [
#     1: 画面を960x540で作り、フィールドを読み込みます
#     2: 検査を順に実行し、失敗の一覧をbase64のJSONで出力します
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
	scene.chrome.choice_selected.connect(func(index: int) -> void: picked.append(index))
	await _check_no_choices(scene)
	await _check_choices(scene)
	await _check_rebound_key(scene)
	await _check_escape(scene)
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_DIALOGUE_FIELD_INPUT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_no_choices: 選択肢の無い会話で、決定キーは文字送りの完了と次の会話に使われ、全文の後は矢印で移動と閉じるが起きることを確かめます]
#   処理: [
#     1: 幽霊の家で、まるの正面（左向き）に立たせ、Eで会話を開きます
#     2: 文字送り中のEnterは文を全部出すだけで、会話を進めず閉じないことを確かめます
#     3: 次のEnterで対話の処理が1回だけ走り、新しい会話が始まることを確かめます
#     4: 全文の後にEnterで完了し、右の矢印で主人公が動き、会話が閉じることを確かめます
#   ]
#   引数: [scene: 実フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _check_no_choices(scene) -> void:
	scene.open_map("ghost_home", {"x": 11, "y": 7, "direction": "left"})
	await process_frame
	var frame = scene.chrome.dialogue_frame
	var maru := _npc_index(scene, "maru_home")
	_check(maru >= 0, "まるがいる")
	var before := _deck_size(scene, maru)
	await _send(scene, KEY_E)
	_check(scene.chrome.dialogue.visible and frame.is_typing(), "Eで会話が始まり文字送り中になる")
	_check(_deck_size(scene, maru) == _expected_deck(scene, maru, before, 1), "Eで対話の処理が1回走る")
	_check(not scene.chrome.choices_open(), "選択肢の無い会話は操作中にならない")
	await _send(scene, KEY_ENTER)
	_check(not frame.is_typing(), "文字送り中のEnterで全文が出る")
	_check(scene.chrome.dialogue.visible, "全文を出したEnterで会話が閉じない")
	_check(_deck_size(scene, maru) == _expected_deck(scene, maru, before, 1), "全文を出したEnterでは対話の処理が走らない")
	_check(not scene.chrome.dismiss_button.has_focus(), "全文の後のEnterで「とじる」が押されない")
	await _send(scene, KEY_ENTER)
	_check(_deck_size(scene, maru) == _expected_deck(scene, maru, before, 2), "次のEnterで対話の処理がちょうど1回走る")
	_check(scene.chrome.dialogue.visible and frame.is_typing(), "次のEnterで新しい会話の文字送りが始まる")
	await _send(scene, KEY_ENTER)
	_check(not frame.is_typing() and scene.chrome.dialogue.visible, "2つ目の会話も全文を出せる")
	var x_before: int = scene.session.x
	await _hold(KEY_RIGHT)
	_check(scene.session.x == x_before + 1, "全文の後の右の矢印で主人公が1歩動く")
	_check(not scene.chrome.dialogue.visible, "移動すると会話が閉じる")


# {
#   責務: [_check_choices: 選択肢のある依頼で、文字送り中の決定キーは何も選ばず、次の決定キーで先頭の選択肢を1回だけ選ぶことを確かめます]
#   処理: [
#     1: りんごを3個持たせた状態で、グリーンウッドの依頼の正面（右向き）からEで依頼を開きます
#     2: 文字送り中のEnterは何も選ばないことを確かめます
#     3: 次のEnterで先頭の選択肢（渡す）が1回だけ選ばれることを確かめます
#   ]
#   引数: [scene: 実フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _check_choices(scene) -> void:
	var saves := SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT"))
	var fixture := Inventory.new(saves, "default")
	fixture.gain("apple", 1)
	scene.open_map("greenwood", {"x": 27, "y": 7, "direction": "right"})
	await process_frame
	picked.clear()
	await _send(scene, KEY_E)
	_check(scene.chrome.dialogue_frame.is_typing(), "依頼の会話が文字送り中になる")
	_check(scene.chrome.choices_open(), "選択肢のある文字送り中も選択肢の操作中になる")
	await _send(scene, KEY_ENTER)
	_check(picked.is_empty(), "文字送り中のEnterでは選択肢が選ばれない")
	_check(not scene.chrome.dialogue_frame.is_typing(), "文字送り中のEnterで全文が出る（選択肢あり）")
	await _send(scene, KEY_ENTER)
	_check(picked == [0], "次のEnterで先頭の選択肢が1回だけ選ばれる")


# {
#   責務: [_check_rebound_key: 決定キーを別のキーへ割り当て直した時、新しいキーで文字送りが終わり、元のキーでは終わらないことを確かめます]
#   処理: [
#     1: 決定キーを「G」へ割り当て直し、フィールドの割当へ同期します
#     2: 幽霊の家で、Gで会話を開き、Eでは文字送りが終わらないことを確かめます
#     3: Gで文字送りが終わることを確かめます
#   ]
#   引数: [scene: 実フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _check_rebound_key(scene) -> void:
	var keys: Dictionary = KeyBindings.defaults()
	keys["interact"] = OS.get_keycode_string(KEY_G)
	scene.settings_session.settings["keys"] = keys
	scene._sync_key_bindings()
	scene.open_map("ghost_home", {"x": 11, "y": 7, "direction": "left"})
	await process_frame
	await _send(scene, KEY_G)
	_check(scene.chrome.dialogue_frame.is_typing(), "割り当て直したキーで会話が始まる")
	await _send(scene, KEY_E)
	_check(scene.chrome.dialogue_frame.is_typing(), "元のEでは文字送りが終わらない")
	await _send(scene, KEY_G)
	_check(not scene.chrome.dialogue_frame.is_typing(), "割り当て直したキーで文字送りが終わる")


# {
#   責務: [_check_escape: 文字送り中のEscは会話を閉じるだけで、メニューを開かないことを確かめます]
#   処理: [
#     1: 決定キーを既定へ戻し、幽霊の家で会話を開きます
#     2: 文字送り中にEscを押し、会話が閉じてメニューが開かないことを確かめます
#   ]
#   引数: [scene: 実フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _check_escape(scene) -> void:
	scene.settings_session.settings["keys"] = KeyBindings.defaults()
	scene._sync_key_bindings()
	scene.open_map("ghost_home", {"x": 11, "y": 7, "direction": "left"})
	await process_frame
	await _send(scene, KEY_E)
	_check(scene.chrome.dialogue_frame.is_typing(), "Escの検査の前に文字送り中の会話を開く")
	await _send(scene, KEY_ESCAPE)
	_check(not scene.chrome.dialogue.visible, "文字送り中のEscで会話が閉じる")
	_check(not scene.chrome.menu.visible, "文字送り中のEscではメニューが開かない")


# {
#   責務: [_npc_index: 固定モブの識別名から、探索中の並びの番号を求めます]
#   処理: [
#     1: 固定モブの並びを順に調べ、識別名が一致する番号を返します
#     2: 無ければ-1を返します
#   ]
#   引数: [
#     scene: 実フィールド画面（Node）
#     npc_id: 固定モブの識別名（String）
#   ]
#   戻り値: [result: 並びの番号、無ければ-1（int）]
# }
func _npc_index(scene, npc_id: String) -> int:
	var npcs: Array = scene.session.fixed_mobs.npcs
	for index in npcs.size():
		if str(npcs[index].get("id", "")) == npc_id:
			return index
	return -1


# {
#   責務: [_deck_size: 固定モブの会話の残りの札の数を返します]
#   処理: [1: 会話の状態の残り札の数を返します]
#   引数: [
#     scene: 実フィールド画面（Node）
#     index: 並びの番号（int）
#   ]
#   戻り値: [result: 残りの札の数（int）]
# }
func _deck_size(scene, index: int) -> int:
	return scene.session.fixed_mobs.dialogue_states[index]["remaining"].size()


# {
#   責務: [_expected_deck: 残り札がpops回引かれた後の札の数を、札の補充の規則どおりに求めます]
#   処理: [
#     1: 札が0枚なら全札の数へ補充してから、1枚引くことをpops回繰り返します
#     2: 残った札の数を返します
#   ]
#   引数: [
#     scene: 実フィールド画面（Node）
#     index: 並びの番号（int）
#     size: 引く前の残り札の数（int）
#     pops: 引いた回数（int）
#   ]
#   戻り値: [result: 引いた後の残り札の数（int）]
# }
func _expected_deck(scene, index: int, size: int, pops: int) -> int:
	var cards: int = scene.session.fixed_mobs.dialogue_states[index]["cards"].size()
	for _i in pops:
		if size == 0:
			size = cards
		size -= 1
	return size


# {
#   責務: [_send: 1つのキーを押して離し、押した後の処理が終わるまで待ちます。文字送りは時間で進めず、全文を出す操作は入力で行わせます]
#   処理: [
#     1: 押下をビューポートへ送り、会話が開いた時は文字送りの自動の進行を止めます。その後1フレーム待ちます
#     2: 離しを送り、同じく文字送りを止めてから、保留中の処理（遅延したフォーカス）が終わるまで2フレーム待ちます
#   ]
#   引数: [
#     scene: 実フィールド画面（Node）
#     code: キーの物理コード（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _send(scene, code: int) -> void:
	scene.get_viewport().push_input(_key(code, true))
	_stop_auto_typing(scene)
	await process_frame
	scene.get_viewport().push_input(_key(code, false))
	_stop_auto_typing(scene)
	await process_frame
	await process_frame


# {
#   責務: [_stop_auto_typing: 会話枠が文字送り中なら、描画の経過時間による文字送りの自動の進行を止めます。全文を出すのは入力の処理なので、止めても実際のキー操作は変わりません]
#   処理: [
#     1: 会話枠が文字送り中か調べます
#     2: 文字送り中なら、会話枠の_processを止めます。遅い描画でも、待ちのフレームで文字送りが終わらないようにするためです
#   ]
#   引数: [scene: 実フィールド画面（Node）]
#   戻り値: [result: なし（void）]
# }
func _stop_auto_typing(scene) -> void:
	var frame = scene.chrome.dialogue_frame
	if frame.is_typing():
		frame.set_process(false)


# {
#   責務: [_hold: 矢印キーを押し続けて移動を起こします（移動は入力の押下状態を見るため、Inputへ送ります）]
#   処理: [
#     1: 押下をInputへ送り、数フレーム待ちます
#     2: 離しを送り、1フレーム待ちます
#   ]
#   引数: [code: キーの物理コード（int）]
#   戻り値: [result: なし（void）]
# }
func _hold(code: int) -> void:
	Input.parse_input_event(_key(code, true))
	for _i in 4:
		await process_frame
	Input.parse_input_event(_key(code, false))
	await process_frame


# {
#   責務: [_key: 物理コードとキーコードを同じにした入力イベントを作ります]
#   処理: [1: キーの押下・離しを表すInputEventKeyを作って返します]
#   引数: [
#     code: キーの物理コード（int）
#     pressed: 押下なら真（bool）
#   ]
#   戻り値: [result: 入力イベント（InputEventKey）]
# }
func _key(code: int, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


# {
#   責務: [_check: 条件が偽なら失敗の一覧へ説明を足します]
#   処理: [1: 条件が偽なら説明を失敗の一覧へ追加します]
#   引数: [
#     condition: 検査する条件（bool）
#     description: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
		printerr("KADOKA_CHECK_FAIL: " + description)
