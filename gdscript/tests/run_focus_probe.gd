# {
#   責務: [run_focus_probe: 主要な選択部品が同じ黄色の輪郭規則を使い、キーボードとゲームパッドの移動操作が割り当て済みであることを実Godotで検証します。]
#   フィールド: [failures: 失敗した期待動作の説明一覧]
# }
extends SceneTree

const Style = preload("res://ui/pixel_theme.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します。]
#   処理: [1: 検査本体を遅延実行します。]
#   引数: []
#   戻り値: [result: なし]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: テーマのフォーカス規則と移動操作の割り当てを確かめ、結果を出力して終了します。]
#   処理: [
#     1: Button・LineEdit・ItemListのフォーカス輪郭が同じ色で、背景を塗らないことを確かめます
#     2: 選択移動の操作にキーボードとゲームパッドの入力が割り当てられていることを確かめます
#     3: ボタンへ移動したとき、フォーカスの縁が他の枠と区別できることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	# 起動時の入力割当を再現し、決定とキャンセルのゲームパッド入力が補われることを確認する。
	Style.ensure_gamepad_actions()
	var theme := Style.create()
	for type_name in ["Button", "LineEdit", "ItemList"]:
		var focus := theme.get_stylebox("focus", type_name) as StyleBoxFlat
		_check(focus != null, type_name + "にフォーカスの輪郭がある")
		if focus == null:
			continue
		_check(focus.border_color == Style.FOCUS, type_name + "のフォーカス色が共通の黄色")
		_check(not focus.draw_center, type_name + "のフォーカスが内容を隠さない")
		_check(focus.get_border_width(SIDE_LEFT) >= 2, type_name + "のフォーカス枠が2px以上")
	var selected := theme.get_stylebox("selected_focus", "ItemList") as StyleBoxFlat
	_check(selected != null and selected.border_color == Style.FOCUS, "一覧の選択中の行が黄色の枠")
	var normal := theme.get_stylebox("normal", "Button") as StyleBoxFlat
	_check(normal != null and normal.border_color != Style.FOCUS, "未選択のボタンは黄色以外の枠")
	# 規則1: 黄色はフォーカスと押下中だけに使い、ホバー中のボタンは白の幅3の枠と白文字にする。
	for state in ["hover", "hover_pressed"]:
		var hover := theme.get_stylebox(state, "Button") as StyleBoxFlat
		_check(hover != null and hover.border_color == Style.PAPER and hover.get_border_width(SIDE_LEFT) == 3, "Buttonの" + state + "は幅3の白い枠")
		_check(theme.get_color("font_" + state + "_color", "Button") == Style.PAPER, "Buttonの" + state + "の文字は白")
	var pressed := theme.get_stylebox("pressed", "Button") as StyleBoxFlat
	_check(pressed != null and pressed.border_color == Style.FOCUS, "Buttonの押下中は黄色の枠")
	_check(theme.get_color("font_pressed_color", "Button") == Style.FOCUS, "Buttonの押下中の文字は黄色")
	# 規則2: フォーカスの無い選択行は灰色の枠と白文字、フォーカスのある選択行は黄色の幅3の枠にする。
	var list_selected := theme.get_stylebox("selected", "ItemList") as StyleBoxFlat
	_check(list_selected != null and list_selected.border_color == Style.MUTED, "一覧のフォーカス無し選択行は灰色の枠")
	_check(theme.get_color("font_selected_color", "ItemList") == Style.PAPER, "一覧のフォーカス無し選択行の文字は白")
	_check(theme.get_color("font_hovered_selected_color", "ItemList") == Style.PAPER, "一覧のホバー中の選択行の文字は白")
	_check(selected != null and selected.get_border_width(SIDE_LEFT) == 3, "一覧のフォーカス選択行の枠は幅3")
	for name in ["cursor", "cursor_unfocused"]:
		_check(theme.get_stylebox(name, "ItemList") is StyleBoxEmpty, "一覧の" + name + "は空の表示")
	# ホバー中のフォーカス選択行も、フォーカス選択行と同じ黄色の幅3の枠を保つ。
	var hovered_focus := theme.get_stylebox("hovered_selected_focus", "ItemList") as StyleBoxFlat
	_check(hovered_focus != null and hovered_focus.border_color == Style.FOCUS and hovered_focus.get_border_width(SIDE_LEFT) == 3, "一覧のホバー中のフォーカス選択行は黄色の幅3の枠")
	var hovered_selected := theme.get_stylebox("hovered_selected", "ItemList") as StyleBoxFlat
	_check(hovered_selected != null and hovered_selected.border_color == Style.MUTED, "一覧のホバー中の非フォーカス選択行は灰色の枠")
	for name in ["hovered", "hovered_selected"]:
		if theme.has_stylebox(name, "ItemList"):
			var box: StyleBox = theme.get_stylebox(name, "ItemList")
			_check(not (box is StyleBoxFlat and (box as StyleBoxFlat).border_color == Style.FOCUS), "一覧のホバー表示（" + name + "）に黄色を使わない")
	_check(not theme.has_color("font_hovered_color", "ItemList") or theme.get_color("font_hovered_color", "ItemList") != Style.FOCUS, "一覧のホバー文字に黄色を使わない")
	for action in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept", "ui_cancel"]:
		var has_key := false
		var has_pad := false
		for event in InputMap.action_get_events(action):
			has_key = has_key or event is InputEventKey
			has_pad = has_pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		_check(has_key, action + "にキーボード入力がある")
		_check(has_pad, action + "にゲームパッド入力がある")
	# 補う入力が決定=下ボタン(A)、キャンセル=右ボタン(B)であることを個別に確かめる。
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var found := false
		for event in InputMap.action_get_events(pair[0]):
			found = found or (event is InputEventJoypadButton and event.button_index == pair[1])
		_check(found, pair[0] + "に既定のゲームパッドボタンがある")
	var surface := Control.new()
	surface.theme = theme
	root.add_child(surface)
	var first := Style.button("A")
	var second := Style.button("B")
	surface.add_child(first)
	surface.add_child(second)
	var controls: Array[Control] = [first, second]
	Style.cycle_focus(controls)
	await process_frame
	first.grab_focus()
	await process_frame
	_check(first.has_focus() and not second.has_focus(), "選択中は一つだけ")
	var down := InputEventAction.new()
	down.action = "ui_focus_next"
	down.pressed = true
	Input.parse_input_event(down)
	await process_frame
	await process_frame
	# 実行時のフォーカス位置で確認し、設定上のパスが正しいだけでは通さない（移動処理の回帰検査）。
	_check(second.has_focus() and not first.has_focus(), "ui_focus_nextで次の部品へ実際に移る")
	var up := InputEventAction.new()
	up.action = "ui_focus_next"
	up.pressed = true
	Input.parse_input_event(up)
	await process_frame
	await process_frame
	_check(first.has_focus() and not second.has_focus(), "最後の部品の次で先頭へ循環する")
	_check(first.focus_next == first.get_path_to(second) and second.focus_next == second.get_path_to(first), "フォーカス移動が部品内で循環")
	print("KADOKA_FOCUS_RESULT=" + JSON.stringify({"ok": failures.is_empty(), "failures": failures}))
	print(
		"KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": failures.is_empty(), "failures": failures}))
	)
	surface.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件が偽なら失敗一覧へ説明を追加します。]
#   処理: [1: 偽の時だけ説明を追加します。]
#   引数: [
#     condition: 期待する条件
#     message: 失敗時の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
