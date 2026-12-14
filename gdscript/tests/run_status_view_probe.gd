# {
#   責務: [run_status_view_probe: 所有一覧から開くステータス画面の表示項目・個体の切り替え・戻る操作を実Godotで検証します。]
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
#   責務: [_record: 所有一覧のsnapshotと同じ形の検査用個体レコードを作ります。]
#   処理: [1: 個体・種族・AI・再構築結果を指定の名前と再構築結果で組み立てます。]
#   引数: [
#     monster_name: 個体の表示名
#     progression: 能力値の再構築結果
#     equipment: 装備ID。装備なしはnull
#   ]
#   戻り値: [result: 個体レコード]
# }
func _record(monster_name: String, progression: Dictionary, equipment: Variant = null) -> Dictionary:
	# セーブのJSONから読んだ数値は小数型になるため、同じ型で検査します。
	return {
		"monster":
		{
			"name": monster_name,
			"species_id": "slime",
			"level": 42.0,
			"experience": 1234.0,
			"plus_choices": ["a", "b"],
			"equipment_id": equipment,
		},
		"species": {"display_name": "スライム"},
		"ai": {"profile": "careful", "tactic": "variety", "battles": 7.0},
		"progression": progression,
	}


# {
#   責務: [_stats: 指定のHPを持つ検査用の能力値を作ります。]
#   処理: [1: HP以外を固定した能力値を返します。]
#   引数: [hp: HPの値]
#   戻り値: [result: 能力値]
# }
func _stats(hp: int) -> Dictionary:
	return {"hp": hp, "mp": 12, "attack": 13, "defense": 14, "speed": 15, "magic": 16}


# {
#   責務: [_snapshot: 正常・補正失敗・基礎値失敗の3体を持つ所有一覧のsnapshotを作ります。]
#   処理: [1: 一覧の順番が分かる3体を登録します。]
#   引数: []
#   戻り値: [result: 所有一覧のsnapshot]
# }
func _snapshot() -> Dictionary:
	var normal := {
		"ok": true,
		"stats": _stats(10),
		"skill_ids": ["base_only"],
		"modifiers": {"ok": true, "stats": _stats(99), "skill_ids": ["bite", "guard"], "warnings": ["検査用の注意"]},
	}
	var modifier_failure := {
		"ok": true, "stats": _stats(11), "skill_ids": ["base_only"], "modifiers": {"ok": false, "message": "補正の定義が不正"}
	}
	return {
		"records":
		{
			"m1": _record("いちばん", normal, "iron_ring"),
			"m2": _record("にばん", modifier_failure),
			"m3": _record("さんばん", {"ok": false, "message": "種族の定義が不正"}),
		},
		"party": [],
		"warnings": [],
	}


# {
#   責務: [_run: ステータス画面の単体検査と、探索画面のEsc・ゲームパッドBの経路検査を実行して結果を出力します。]
#   処理: [
#     1: 960×540の面へ所有一覧を置き、表示と操作を確認します
#     2: 探索画面へキー入力を送り、戻る経路を確認して結果を出力します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var surface := Control.new()
	root.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.theme = Style.create()
	await _check_roster_pages(surface)
	surface.queue_free()
	await process_frame
	await _check_field_cancel_routes()
	_check_count_text()
	print(
		"KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"ok": failures.is_empty(), "failures": failures}))
	)
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_roster_pages: 一覧と子ページの切り替え、表示項目、失敗表示、キー操作、画面内配置を確認します。]
#   処理: [
#     1: 3体の一覧から子ページを開き、項目と配置を確認します
#     2: 前後の切り替えと失敗表示を確認します
#     3: 閉じる操作、再表示、0体の場合を確認します
#   ]
#   引数: [surface: 検査用画面の親Control]
#   戻り値: [result: なし]
# }
func _check_roster_pages(surface: Control) -> void:
	var view = load("res://ui/roster_view.gd").new()
	surface.add_child(view)
	Style.place_modal(view)
	view.show_snapshot(_snapshot())
	await process_frame
	_check(not view.status_view.visible and view.scrolling.visible, "最初は一覧を表示")
	_check(not view.handle_key(KEY_LEFT) and not view.handle_key(KEY_RIGHT), "一覧では左右キーを処理しない")
	_check(not view.detail_button.disabled, "個体があればくわしく見るを押せる")
	var close_button: Control = view.edit_button.get_node(view.edit_button.focus_next)
	_check(close_button != view.detail_button and close_button.text == "探索へ戻る", "Tabは編成の次に戻るへ移る")
	_check(close_button.get_node(close_button.focus_next) == view.detail_button, "Tabは戻るの次にくわしく見るへ移る")
	_check(view.detail_button.get_node(view.detail_button.focus_next) == view.edit_button, "Tabはくわしく見るの次に編成へ戻る")
	view.detail_button.pressed.emit()
	await process_frame
	await process_frame
	var page = view.status_view
	_check(page.visible and not view.scrolling.visible and not view.heading.visible, "子ページを開くと一覧の部品を隠す")
	_check(not view.edit_button.is_visible_in_tree() and page.next_button.has_focus(), "一覧の操作を隠して子ページへフォーカス")
	_check(page.heading.text == "ステータス（1 / 3）", "順番の見出し")
	for expected in [
		"いちばん（スライム） Lv.42 / ＋2",
		"経験値: 1234\n",
		"能力値（＋/装備の補正後）: HP 99 / MP 12 / 攻 13 / 防 14 / 速 15 / 魔 16",
		"スキルID: bite, guard",
		"注意: 検査用の注意",
		"装備ID: iron_ring",
		"AI: careful・variety / 戦闘回数: 7回",
	]:
		_check(page.body.text.contains(expected), "正常な個体の項目: " + expected)
	_check(not page.body.text.contains("base_only") and not page.body.text.contains("HP 10 "), "補正前の値を混ぜない")
	for button: Button in [page.previous_button, page.next_button, page.back_button]:
		var rect := button.get_global_rect()
		_check(rect.size.y > 0 and rect.position.x >= 0 and rect.end.x <= 960 and rect.end.y <= 540, "ボタンが画面内: " + button.text)
	_check(not view.handle_key(KEY_TAB) and not view.handle_key(KEY_ENTER), "TabとEnterは操作部品へ渡す")
	for key in [KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME, KEY_END]:
		_check(view.handle_key(key), "子ページのスクロールキー: " + str(key))
	_check(view.handle_key(KEY_LEFT) and page.heading.text == "ステータス（3 / 3）", "先頭の左は末尾へ")
	_check(page.body.text.contains("能力値: 読込不可\n") and page.body.text.contains("装備ID: なし"), "基礎値の失敗と装備なし")
	_check(not page.body.text.contains("HP ") and not page.body.text.contains("種族の定義が不正"), "基礎値の失敗は読込不可だけ")
	_check(view.handle_key(KEY_RIGHT) and page.heading.text == "ステータス（1 / 3）", "末尾の右は先頭へ")
	page.next_button.pressed.emit()
	_check(page.heading.text == "ステータス（2 / 3）", "次の個体ボタン")
	_check(page.body.text.contains("能力値（＋/装備の補正後）: 読込不可: 補正の定義が不正"), "補正の失敗理由を表示")
	_check(page.body.text.contains("補正前の能力値: HP 11 / MP 12"), "補正前と明記して基礎値を表示")
	_check(page.body.text.contains("スキルID: 読込不可"), "補正失敗時は基礎のスキルで代用しない")
	page.previous_button.pressed.emit()
	_check(page.heading.text == "ステータス（1 / 3）", "前の個体ボタン")
	page.back_button.pressed.emit()
	await process_frame
	_check(not page.visible and view.scrolling.visible and view.detail_button.has_focus(), "一覧へ戻るでくわしく見るへ")
	view.open_detail()
	_check(view.close_detail() and not view.close_detail(), "閉じた時だけtrue")
	view.open_detail()
	view.show_snapshot(_snapshot())
	_check(not page.visible and view.scrolling.visible and view.heading.visible, "再表示は一覧から始める")
	view.show_snapshot({"records": {}, "party": [], "new_profile": true})
	_check(view.detail_button.disabled, "0体ではくわしく見るを押せない")
	view.open_detail()
	_check(not page.visible, "0体では子ページを開かない")
	view.queue_free()
	await process_frame


# {
#   責務: [_check_field_cancel_routes: 探索画面でEscとゲームパッドBが子ページ、所有一覧の順に閉じることを確認します。]
#   処理: [
#     1: タイトル画面と同じゲームパッドの割り当てを行います
#     2: 探索画面で所有一覧と子ページを開きます
#     3: 取消入力を2回送り、1回ごとの表示状態を確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_field_cancel_routes() -> void:
	# 実際の起動と同じく、タイトル画面が行うゲームパッドの割り当てを先に行います。
	Style.ensure_gamepad_actions()
	var scene = load("res://scenes/field.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.keycode = KEY_ESCAPE
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_B
	for cancel: InputEvent in [escape, pad]:
		var label := "Esc" if cancel is InputEventKey else "ゲームパッドB"
		scene.open_owned_roster()
		scene.roster_view.show_snapshot(_snapshot())
		await process_frame
		scene.roster_view.open_detail()
		await _press(cancel)
		_check(scene.roster_view.visible and not scene.roster_view.status_view.visible, label + "で一覧へ戻る")
		_check(scene.roster_view.detail_button.has_focus(), label + "の後はくわしく見るへフォーカス")
		await _press(cancel)
		_check(not scene.roster_view.visible, label + "の2回目で所有一覧を閉じる")
	# 子ページ表示中のF6は、子ページだけでなく所有一覧ごと閉じます。
	var f6 := InputEventKey.new()
	f6.physical_keycode = KEY_F6
	f6.keycode = KEY_F6
	scene.open_owned_roster()
	scene.roster_view.show_snapshot(_snapshot())
	await process_frame
	scene.roster_view.open_detail()
	await _press(f6)
	_check(not scene.roster_view.visible, "子ページ表示中のF6で所有一覧を閉じる")
	scene.open_owned_roster()
	_check(scene.roster_view.visible and not scene.roster_view.status_view.visible, "所有一覧を開き直すと子ページは閉じている")
	# キーリピートのEscは押しっぱなしの再入力なので、子ページも一覧も閉じません。
	scene.roster_view.show_snapshot(_snapshot())
	scene.roster_view.open_detail()
	var repeat_escape := InputEventKey.new()
	repeat_escape.physical_keycode = KEY_ESCAPE
	repeat_escape.keycode = KEY_ESCAPE
	repeat_escape.pressed = true
	repeat_escape.echo = true
	Input.parse_input_event(repeat_escape)
	Input.flush_buffered_events()
	await process_frame
	_check(scene.roster_view.visible and scene.roster_view.status_view.visible, "echo付きEscでは子ページを閉じない")
	# 子ページ表示中のEでは編成画面を開きません。
	var e_key := InputEventKey.new()
	e_key.physical_keycode = KEY_E
	e_key.keycode = KEY_E
	await _press(e_key)
	_check(
		scene.roster_view.visible and scene.roster_view.status_view.visible and not scene.party_view.visible,
		"子ページ表示中のEでは編成画面を開かない"
	)
	scene.queue_free()
	await process_frame


# {
#   責務: [_check_count_text: 表示用の数値文字列化が範囲外の値を壊さず、整数の小数値だけを整数表記にすることを確認します。]
#   処理: [
#     1: 64bit整数の範囲外の値は、str()と同じ表記になることを確認します
#     2: 整数値の小数型は、小数点を付けない表記になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _check_count_text() -> void:
	const StatusView = preload("res://ui/status_view.gd")
	_check(StatusView._count_text(1e20) == str(1e20), "範囲外の小数は壊さず str() と同じ表記にする")
	_check(StatusView._count_text(3.0) == "3", "整数値の小数型は小数点なしで表記する")


# {
#   責務: [_press: 入力の押下と解放を実際の入力経路へ送ります。]
#   処理: [1: 押下と解放を順に送り、各回で1フレーム待ちます。]
#   引数: [event: キーまたはゲームパッドの入力]
#   戻り値: [result: なし]
# }
func _press(event: InputEvent) -> void:
	for pressed in [true, false]:
		event.pressed = pressed
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()
		await process_frame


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
