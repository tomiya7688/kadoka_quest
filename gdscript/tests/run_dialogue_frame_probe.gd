# {
#   責務: [run_dialogue_frame_probe: 会話枠の文字送り・決定入力・Esc・閉じた時の無反応・配置を実Godotで検証します。]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const Style = preload("res://ui/pixel_theme.gd")
const LONG_TEXT := "ここはとても長い本文です。4行に収まらない文字を読み進めるための例文を、わざと続けて書いています。"
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体をSceneTreeの初期化後へ予約します。]
#   処理: [1: 検査本体を遅延実行します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 会話枠の4つの設計テストと配置を、実Godotの描画とフォーカスで検証します。]
#   処理: [
#     1: 決定キーで文字送りの途中の全文表示・非選択・選択肢の開きっぱなしを確かめます。
#     2: 全文後の先頭選択肢のフォーカスと、解放入力で選ばれないことを確かめます。
#     3: 名前なし・長い本文・選択肢4つの配置が画面内に収まることを確かめます。
#     4: 文字送り中のEsc・閉じている間の入力・ゲームパッドとクリックの決定を確かめます。
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	# 決定入力の割当は既存の起動時処理と同じく、ゲームパッドの決定を補ってから検査します。
	Style.ensure_gamepad_actions()
	root.size = Vector2i(960, 540)
	var surface := Control.new()
	root.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.theme = Style.create()
	var chrome = load("res://ui/field_chrome.gd").new()
	surface.add_child(chrome)
	await process_frame
	var picked: Array[int] = []
	chrome.choice_selected.connect(func(index: int): picked.append(index))
	await _check_typing_and_confirm(chrome, picked)
	await _check_post_reveal_and_dismiss(chrome)
	await _check_layout(chrome)
	await _check_escape_and_closed(chrome)
	await _check_pointer_and_pad(chrome)
	surface.queue_free()
	await process_frame
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_DIALOGUE_FRAME_RESULT=" + JSON.stringify(result))
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_typing_and_confirm: 文字送り中の決定キーが全文を出すだけで、会話を閉じず選択もしないことを確かめます。]
#   処理: [
#     1: 選択肢のある会話を開き、少しだけ文字送りを進めて、途中であることを確かめます。
#     2: 決定キーの押下で全文が出て、会話が開いたまま、選択が通知されないことを確かめます。
#     3: 押下の解放でも選択されず、先頭の選択肢へフォーカスが移ることを確かめます。
#   ]
#   引数: [
#     chrome: 検査するフィールドの表示部品
#     picked: 選択通知を受けた順番の一覧
#   ]
#   戻り値: [result: なし]
# }
func _check_typing_and_confirm(chrome: Control, picked: Array[int]) -> void:
	var frame = chrome.dialogue_frame
	var text := "どうする？"
	_show(chrome, "まる", text, ["はなす", "たたかう", "にげる"])
	await process_frame
	frame.advance_typing(0.1)
	_check(frame.is_typing() and chrome.dialogue_text.visible_characters < text.length(), "文字送りの途中は全文のうち一部だけ見える")
	_check(chrome.dialogue_text.text == text, "本文のラベルには最初から全文が入っている")
	_check(chrome.choices_open(), "文字送り中も選択肢がある会話は方向入力を止める")
	_push_key(KEY_ENTER, true)
	_check(root.is_input_handled(), "文字送り中のEnterは会話枠が処理する")
	_check(not frame.is_typing() and chrome.dialogue_text.visible_characters == -1, "Enterで全文が出る")
	_check(chrome.dialogue.visible and picked.is_empty(), "Enterの押下では会話を閉じず、選択もしない")
	_push_key(KEY_ENTER, false)
	await process_frame
	await process_frame
	_check(chrome.dialogue.visible and picked.is_empty(), "Enterの解放でも選択されない")
	_check(chrome.choices_open(), "全文の後も選択肢が開いている")
	_check(chrome.dialogue_choices.get_child(0).has_focus(), "全文の後は先頭の選択肢へフォーカスが移る")
	chrome.dialogue.hide()


# {
#   責務: [_check_post_reveal_and_dismiss: 全文の後の決定キーは従来どおり操作へ届き、選択肢がない会話は閉じるボタンで閉じることを確かめます。]
#   処理: [
#     1: 選択肢のない会話で、文字送りの途中のSpaceが全文を出すだけであることを確かめます。
#     2: 全文の後のEnterの押下と解放で閉じるボタンが押され、会話が閉じることを確かめます。
#   ]
#   引数: [chrome: 検査するフィールドの表示部品]
#   戻り値: [result: なし]
# }
func _check_post_reveal_and_dismiss(chrome: Control) -> void:
	var frame = chrome.dialogue_frame
	_show(chrome, "", "風がふいている。")
	await process_frame
	frame.advance_typing(0.01)
	_push_key(KEY_SPACE, true)
	_check(root.is_input_handled() and not frame.is_typing(), "Spaceは文字送り中なら全文を出す")
	_push_key(KEY_SPACE, false)
	await process_frame
	await process_frame
	_check(chrome.dialogue.visible, "Spaceの解放では閉じない")
	_check(chrome.dismiss_button.visible and not chrome.dismiss_button.has_focus(), "選択肢がない会話は全文の後もフォーカスを動かさない")
	_push_key(KEY_ENTER, true)
	_push_key(KEY_ENTER, false)
	await process_frame
	_check(chrome.dialogue.visible, "全文の後のEnterは会話枠を閉じない（次の操作はフィールドが受ける）")


# {
#   責務: [_check_layout: 名前なし・長い本文・選択肢4つの配置が、960×540の画面と会話枠の中に収まることを確かめます。]
#   処理: [
#     1: 名前なしで長い本文を全文まで出し、札が隠れて本文がスクロールできることを確かめます。
#     2: 名前ありで選択肢を4つ出し、ボタンと札が会話枠の中・画面内にあり、本文と重ならないことを確かめます。
#   ]
#   引数: [chrome: 検査するフィールドの表示部品]
#   戻り値: [result: なし]
# }
func _check_layout(chrome: Control) -> void:
	var frame = chrome.dialogue_frame
	var screen := Rect2(Vector2.ZERO, Vector2(960, 540))
	_show(chrome, "", LONG_TEXT.repeat(8))
	await process_frame
	frame.reveal_all()
	await process_frame
	await process_frame
	_check(not chrome.dialogue_name.visible and not frame.name_tag.visible, "名前なしでは札を出さない")
	_check(frame.scroll.get_v_scroll_bar().max_value > frame.scroll.size.y, "全文の後は長い本文をスクロールできる")
	_check(screen.encloses(chrome.dialogue.get_global_rect()), "長い会話枠が画面内")
	chrome.dialogue.hide()
	_show(chrome, "まる", "どうする？", ["はなす", "たたかう", "にげる", "まもる"])
	await process_frame
	frame.reveal_all()
	await process_frame
	await process_frame
	var frame_rect: Rect2 = chrome.dialogue.get_global_rect()
	var body_rect: Rect2 = frame.body.get_global_rect()
	var panel_rect: Rect2 = frame.choice_panel.get_global_rect()
	_check(screen.encloses(frame_rect) and frame_rect.encloses(panel_rect), "選択肢の枠が会話枠と画面の中")
	_check(panel_rect.end.y <= body_rect.position.y, "選択肢の枠は本文の枠と重ならない")
	_check(frame.name_tag.get_global_rect().end.x <= body_rect.end.x and frame.name_tag.visible, "名前の札が本文の枠の左上にある")
	var inside := true
	for button: Control in chrome.dialogue_choices.get_children():
		inside = inside and screen.encloses(button.get_global_rect()) and panel_rect.encloses(button.get_global_rect())
	_check(inside and chrome.dialogue_choices.get_child_count() == 4, "選択肢4つがそれぞれ画面と枠の中に収まる")
	_check(not panel_rect.intersects(chrome.menu_button.get_global_rect()), "選択肢の枠がメニューのボタンと重ならない")
	chrome.dialogue.hide()


# {
#   責務: [_check_escape_and_closed: 文字送り中のEscを会話枠が横取りせず、閉じた会話は入力を一切受けないことを確かめます。]
#   処理: [
#     1: 文字送りの途中でEscを送り、会話枠が処理せず、文字送りも続くことを確かめます。
#     2: 会話を閉じてからEnterを送り、会話枠が処理せず何も変わらないことを確かめます。
#   ]
#   引数: [chrome: 検査するフィールドの表示部品]
#   戻り値: [result: なし]
# }
func _check_escape_and_closed(chrome: Control) -> void:
	var frame = chrome.dialogue_frame
	_show(chrome, "まる", "また会ったね。")
	await process_frame
	frame.advance_typing(0.01)
	_push_key(KEY_ESCAPE, true)
	_check(not root.is_input_handled() and frame.is_typing(), "文字送り中のEscは会話枠が処理しない（閉じるのは親）")
	_push_key(KEY_ESCAPE, false)
	chrome.close_dialogue()
	_check(not frame.is_typing() and not chrome.dialogue.visible, "閉じると文字送りも止まる")
	_push_key(KEY_ENTER, true)
	_check(not root.is_input_handled(), "閉じている間の決定キーは会話枠が受け取らない")
	_push_key(KEY_ENTER, false)


# {
#   責務: [_check_pointer_and_pad: ゲームパッドの決定とクリックの全文表示を確かめ、枠の外のクリックは受け取らないことを確かめます。]
#   処理: [
#     1: ゲームパッドの決定ボタンで文字送りの全文を出すことを確かめます。
#     2: 本文の枠の外のクリックは会話枠が受け取らず、本文の枠の中のクリックで全文を出すことを確かめます。
#   ]
#   引数: [chrome: 検査するフィールドの表示部品]
#   戻り値: [result: なし]
# }
func _check_pointer_and_pad(chrome: Control) -> void:
	var frame = chrome.dialogue_frame
	_show(chrome, "まる", "はなしてみよう。")
	await process_frame
	frame.advance_typing(0.01)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	root.push_input(pad)
	_check(root.is_input_handled() and not frame.is_typing(), "ゲームパッドの決定で全文を出す")
	_show(chrome, "まる", "もういちど。")
	await process_frame
	frame.advance_typing(0.01)
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.pressed = true
	outside.position = Vector2(480, 40)
	outside.global_position = outside.position
	root.push_input(outside)
	# 背面の全画面Controlは通常どおりクリックを消費するため、ここでは文字送りが止まらないことだけを見ます。
	_check(frame.is_typing(), "枠の外のクリックでは文字送りを止めない（全文にしない）")
	var inside := InputEventMouseButton.new()
	inside.button_index = MOUSE_BUTTON_LEFT
	inside.pressed = true
	inside.position = frame.body.get_global_rect().get_center()
	inside.global_position = inside.position
	root.push_input(inside)
	_check(root.is_input_handled() and not frame.is_typing(), "本文の枠のクリックで全文を出す")
	chrome.dialogue.hide()


# {
#   責務: [_push_key: キーの押下または解放を、ビューポートの入力として送ります。]
#   処理: [1: 物理キーと論理キーを同じ値にした入力を作って送ります。]
#   引数: [
#     keycode: 送るキー
#     pressed: 押下ならtrue、解放ならfalse
#   ]
#   戻り値: [result: なし]
# }
func _push_key(keycode: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	root.push_input(event)


# {
#   責務: [_show: 会話枠を開き、実時間の文字送りを止めて、検査が文字送りを明示的に進められるようにします。]
#   処理: [
#     1: 会話枠へ話者・本文・選択肢を渡します。
#     2: 描画の実時間で文字送りが進まないよう、処理の対象から外します。
#   ]
#   引数: [
#     chrome: 検査するフィールドの表示部品
#     speaker: 話者名
#     text: 本文の全文
#     choices: 選択肢の文字列の並び
#   ]
#   戻り値: [result: なし]
# }
func _show(chrome: Control, speaker: String, text: String, choices: Array = []) -> void:
	chrome.show_dialogue(speaker, text, choices)
	chrome.dialogue_frame.set_process(false)


# {
#   責務: [_check: 失敗した期待動作だけを検査結果へ記録します。]
#   処理: [1: 偽の条件に対応する説明を失敗一覧へ追加します。]
#   引数: [
#     condition: 期待動作が成立したか
#     description: 成立すべき操作と表示の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
