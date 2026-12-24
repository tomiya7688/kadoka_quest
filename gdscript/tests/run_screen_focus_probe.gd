# {
#   責務: [run_screen_focus_probe: 各画面を開いた直後に操作部品の1つがフォーカスを持ち、フォーカスのある一覧では1項目が選ばれていることを実Godotで検証します。]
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
#   責務: [_run: 各画面の公開の表示関数を呼び、開いた直後のフォーカスを確かめて結果を出力します。]
#   処理: [
#     1: 同じ作業用の所有個体・パーティ・プリセットの検査データを用意します
#     2: 画面ごとに新しい試験用ツリーへ部品を置き、公開の表示関数を呼んでフォーカスを確かめます
#     3: 失敗一覧を2形式で出力して終了します
#   ]
#   引数: []
#   戻り値: [result: なし]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	Style.ensure_gamepad_actions()
	var records := {"member_1": _record("なかま1"), "member_2": _record("なかま2")}
	var party := [
		{"id": "member_1", "record": records["member_1"]},
		{"id": null, "record": null},
		{"id": null, "record": null},
		{"id": null, "record": null},
	]
	var roster_snapshot := {"records": records, "party": party, "new_profile": false, "warnings": []}
	var presets := {
		"ok": true,
		"entries": [{"name": "編成A", "filename": "a.json", "members": ["member_1", null, null, null]}],
		"warnings": [],
	}
	var battle_session := {
		"teams":
		{
			"enemies": [_member("e1", "スライム", 30), _member("e2", "ゴブリン", 20)],
			"allies": [_member("a1", "ゆうしゃ", 18), _member("a2", "まほう", 30)],
		},
	}
	var statuses := {"teams": {"allies": {}, "enemies": {}}}

	await _check_screen("タイトル（最初）", load("res://ui/title_view.gd").new(), func(view): view.open_page("home"))
	await _check_screen(
		"タイトル（セーブ選択）",
		load("res://ui/title_view.gd").new(),
		func(view):
			view.show_profiles(["冒険A", "冒険B"])
			view.open_page("profiles")
	)
	await _check_screen("タイトル（新規名前入力）", load("res://ui/title_view.gd").new(), func(view): view.open_page("new"))
	await _check_screen("フィールドのメニュー", load("res://ui/field_chrome.gd").new(), func(view): view.toggle_menu())
	await _check_screen(
		"会話の選択肢",
		load("res://ui/field_chrome.gd").new(),
		func(view):
			view.show_dialogue("まる", "どうする？", ["はなす", "たたかう", "にげる"])
			# 選択肢は文字送りの全文の後にフォーカスを受けるため、全文を出してから画面を確かめます。
			view.dialogue_frame.reveal_all()
	)
	await _check_screen(
		"戦闘コマンド",
		load("res://ui/battle_view.gd").new(),
		func(view): view.show_state(battle_session, statuses, ["こうげき", "ぼうぎょ", "どうぐ"], ["1"])
	)
	await _check_screen(
		"戦闘の結果", load("res://ui/battle_view.gd").new(), func(view): view.show_result(battle_session, statuses, ["1"])
	)
	await _check_screen("所有一覧", load("res://ui/roster_view.gd").new(), func(view): view.show_snapshot(roster_snapshot))
	await _check_list_focus_kept(roster_snapshot)
	await _check_screen(
		"ステータス",
		load("res://ui/roster_view.gd").new(),
		func(view):
			view.show_snapshot(roster_snapshot)
			view.open_detail(),
		func(view): return view.status_view
	)
	await _check_screen(
		"パーティ編成",
		load("res://ui/party_view.gd").new(),
		func(view): view.show_snapshot({"dirty": false, "party": party, "records": records, "warnings": []}, true)
	)
	await _check_screen("保存パーティ", load("res://ui/party_preset_view.gd").new(), func(view): view.show_catalog(presets, true))
	await _check_screen(
		"暗号入力",
		load("res://ui/password_view.gd").new(),
		func(view):
			view.configure_keys(load("res://engine/password_session.gd").KANA_KEYS)
			view.show_snapshot({"input_text": "", "message": "7文字を選んでください。"}, true)
	)
	var payload := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_SCREEN_FOCUS_RESULT=" + JSON.stringify(payload))
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(payload)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check_screen: 1画面を新しい試験用ツリーで開き、開いた直後のフォーカスが表示中の画面内の操作部品にあるかを確かめます。]
#   処理: [
#     1: 前画面のフォーカスを解放し、テーマ付きの親へ画面部品を追加します
#     2: 表示関数を呼び、2フレーム待ってフォーカス先を取得します
#     3: フォーカス先が画面内かつ表示中で、一覧なら項目があるとき1項目が選ばれていることを確かめます
#     4: 範囲の指定があれば、フォーカス先がその範囲の子孫であることを確かめます
#     5: 試験用ツリーを破棄して次の画面へ移ります
#   ]
#   引数: [
#     label: 失敗時に表示する画面名
#     view: 検査する画面部品
#     open: 画面部品を受け取り、開く公開の表示関数を呼ぶCallable
#     scope: 画面部品を受け取り、フォーカスが含まれるべき範囲のNodeを返すCallable（省略時は範囲を検査しない）
#   ]
#   戻り値: [result: なし]
# }
func _check_screen(label: String, view: Control, open: Callable, scope: Callable = Callable()) -> void:
	root.gui_release_focus()
	var surface := Control.new()
	surface.theme = Style.create()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(surface)
	surface.add_child(view)
	await process_frame
	open.call(view)
	await process_frame
	await process_frame
	var owner := root.gui_get_focus_owner()
	# 画面の外や前画面のフォーカスが残っていても通らないよう、画面部品の内側だけを正しい状態とします。
	# 非表示の部品へ残ったフォーカスは操作できないため、表示中であることも必須にします。
	var inside: bool = owner != null and (owner == view or view.is_ancestor_of(owner))
	_check(inside and owner.is_visible_in_tree(), label + "：開いた直後に表示中の画面内の操作部品がフォーカスを持つ")
	if scope.is_valid():
		var part: Node = scope.call(view)
		_check(owner != null and part != null and (owner == part or part.is_ancestor_of(owner)), label + "：フォーカスが対象の子ページ内にある")
	if inside and owner is ItemList and owner.item_count > 0:
		_check(owner.get_selected_items().size() == 1, label + "：フォーカスのある一覧で1項目が選ばれている")
	surface.queue_free()
	await process_frame


# {
#   責務: [_check_list_focus_kept: 所有一覧を表示した直後に一覧内の別の表示中ボタンへフォーカスを移しても、遅延の編成ボタン移動で奪われないことを確かめます。]
#   処理: [
#     1: 試験用ツリーに所有一覧を置き、表示関数を呼びます
#     2: 遅延処理が走る前に一覧内の詳細ボタンへフォーカスを移します
#     3: 2フレーム待ち、詳細ボタンがフォーカスを保っていることを確かめます
#     4: 試験用ツリーを破棄します
#   ]
#   引数: [roster_snapshot: 所有一覧へ渡す表示用の状態（Dictionary）]
#   戻り値: [result: なし]
# }
func _check_list_focus_kept(roster_snapshot: Dictionary) -> void:
	root.gui_release_focus()
	var surface := Control.new()
	surface.theme = Style.create()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(surface)
	var view: Control = load("res://ui/roster_view.gd").new()
	surface.add_child(view)
	await process_frame
	view.show_snapshot(roster_snapshot)
	view.detail_button.grab_focus()
	await process_frame
	await process_frame
	var owner := root.gui_get_focus_owner()
	_check(owner == view.detail_button, "所有一覧：表示直後に一覧内の別ボタンへ移したあと、そのボタンがフォーカスを保つ")
	surface.queue_free()
	await process_frame


# {
#   責務: [_record: 検査用の所有個体レコードを作ります。]
#   処理: [1: 名前だけを変えた固定の個体レコードを返します。]
#   引数: [monster_name: 個体の名前]
#   戻り値: [result: 個体レコード（Dictionary）]
# }
func _record(monster_name: String) -> Dictionary:
	return {
		"monster":
		{
			"name": monster_name,
			"species_id": "slime",
			"level": 5.0,
			"experience": 10.0,
			"plus_choices": [],
			"equipment_id": null
		},
		"species": {"display_name": "スライム"},
		"ai": {"profile": "normal", "tactic": "balanced", "battles": 0.0},
		"progression": {},
	}


# {
#   責務: [_member: 戦闘画面へ渡す検査用の個体snapshotを作ります。]
#   処理: [1: 指定の名前とHPを持つ生存中の個体を返します。]
#   引数: [
#     id: 個体ID
#     member_name: 表示名
#     hp: 現在HP
#   ]
#   戻り値: [result: 個体snapshot（Dictionary）]
# }
func _member(id: String, member_name: String, hp: int) -> Dictionary:
	return {
		"identity": {"id": id, "species_id": "x", "name": member_name},
		"stats": {"hp": 30, "mp": 10},
		"hp": hp,
		"mp": 5,
		"fled": false,
		"alive": hp > 0,
	}


# {
#   責務: [_check: 失敗した期待動作だけを検査結果へ記録します。]
#   処理: [1: 偽の条件に対応する説明を失敗一覧へ追加します。]
#   引数: [
#     condition: 期待する状態が成立したか
#     description: 成立すべき操作と表示の説明
#   ]
#   戻り値: [result: なし]
# }
func _check(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
