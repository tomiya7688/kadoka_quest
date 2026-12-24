# {
#   責務: [run_monster_book_probe: キャラクター図鑑の記録・保存・画面・メニュー・Escを、本物のFieldApplicationと一時セーブで確かめます]
#   フィールド: []
# }
extends SceneTree
## 図鑑の場面ごとの結果を、base64のJSONで1行出力します。セーブは専用の一時フォルダだけを使います。

const FIELD_SCENE := "res://scenes/field.tscn"
const SaveInspector = preload("res://application/save_inspector.gd")
const WildEncounter = preload("res://engine/wild_encounter.gd")
const RESULT_PREFIX := "KADOKA_MONSTER_BOOK_RESULT="
const BOOK_FILE := "monster_book.json"


# {
#   責務: [_initialize: 指定された場面を本物のフィールドで実行し、結果をbase64のJSONで出力します]
#   処理: [
#     1: 一時セーブを読み込んだフィールドを作ります
#     2: 場面ごとの操作（記録・保存・画面・Esc）を行い、結果を集めます
#     3: 結果を出力し、失敗が無ければ終了コード0で終えます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var scenario := _scenario()
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	var result := {"scenario": scenario}
	var ok := true
	match scenario:
		"flow":
			ok = await _flow(field, result)
		"reload":
			result["book"] = _book(field)
		"unsaved":
			ok = await _unsaved(field, result)
		"broken":
			ok = _broken(field, result)
		"quiet":
			ok = await _quiet(field, result)
		"save_only":
			ok = _save_only(field, result)
		"save_fail":
			ok = await _save_fail(field, result)
		"status":
			ok = _status(field, result)
		"newer":
			ok = await _newer(field, result)
		"unknown":
			ok = await _unknown(field, result)
		"ui":
			ok = _ui(field, result)
		"detail":
			ok = await _detail(field, result)
		"inspector":
			result["inspect"] = _inspect()
		_:
			ok = false
			result["error"] = "unknown_scenario"
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if ok else 1)


# {
#   責務: [_scenario: 実行する場面の名前を、引数の最後の値から取ります]
#   処理: [1: ユーザー引数の先頭を返します。無ければ空文字です]
#   引数: []
#   戻り値: [result: 場面の名前（String）]
# }
func _scenario() -> String:
	var arguments := OS.get_cmdline_user_args()
	return str(arguments[0]) if not arguments.is_empty() else ""


# {
#   責務: [_flow: 戦う・話しかける・保存する流れを本物のフィールドで行い、図鑑の段階と同じ項目数を確かめます]
#   処理: [
#     1: 出現地点のあるマップで野生と戦い、閉じてもう一度戦います
#     2: 固定キャラクターに話しかけ、実際のtalkの結果を会話の処理へ渡します
#     3: 保存を行い、各段階の図鑑と図鑑ファイルを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _flow(field: Control, result: Dictionary) -> bool:
	result["before"] = _book(field)
	field.open_map("fresh_forest")
	await process_frame
	result["battle_first"] = field.start_wild_battle(0.0, 0.0)
	field._close_battle_scene()
	result["battle_second"] = field.start_wild_battle(0.0, 0.0)
	field._close_battle_scene()
	result["after_battle"] = _book(field)
	result["file_after_battle"] = _file_text()
	field.open_map("ghost_home")
	await process_frame
	var npc := _npc(field, "kadoka")
	result["talked"] = not npc.is_empty()
	if not npc.is_empty():
		field._handle_interaction(field.session.fixed_mobs.talk(npc, "front"))
	result["after_talk"] = _book(field)
	result["file_after_talk"] = _file_text()
	result["saved"] = field.save_current_position()
	result["file_after_save"] = _file_text()
	return result["battle_first"] and result["battle_second"] and result["talked"] and result["saved"]


# {
#   責務: [_unsaved: 一度も保存していない冒険では、話しかけても図鑑ファイルが無く、最初の保存で書かれることを確かめます]
#   処理: [
#     1: 保存が無い状態で固定キャラクターに話しかけ、見た記録をメモリに持たせます
#     2: 話しかけた後に図鑑ファイルが無いことを記録します
#     3: 保存して、図鑑ファイルが書かれたかを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _unsaved(field: Control, result: Dictionary) -> bool:
	result["state_before"] = FileAccess.file_exists(_profile_path("state.json"))
	# 新しい冒険は味方がまだ無く戦えないため、保存なしで記録できる固定キャラクターへの会話で確かめます。
	field.open_map("ghost_home")
	await process_frame
	var npc := _npc(field, "kadoka")
	result["talked"] = not npc.is_empty()
	if not npc.is_empty():
		field._handle_interaction(field.session.fixed_mobs.talk(npc, "front"))
	result["file_before_save"] = FileAccess.file_exists(_profile_path(BOOK_FILE))
	result["saved"] = field.save_current_position()
	result["file_after_save"] = _file_text()
	result["book"] = _book(field)
	return result["talked"] and result["saved"]


# {
#   責務: [_broken: 壊れたJSONの図鑑を退避して、空から始めて画面が開くことを確かめます]
#   処理: [
#     1: 画面を開き、退避の有無と図鑑の中身を記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _broken(field: Control, result: Dictionary) -> bool:
	field.open_monster_book()
	result["visible"] = field.monster_book_view.visible
	result["book"] = _book(field)
	# 開いただけでは、壊れたファイルを動かさず、そのまま残すことを確かめます。
	result["broken_before_save"] = FileAccess.file_exists(_profile_path(BOOK_FILE + ".broken"))
	result["book_file_before_save"] = _file_text()
	field.monster_book_view.hide()
	result["saved"] = field.save_current_position()
	result["broken_exists"] = FileAccess.file_exists(_profile_path(BOOK_FILE + ".broken"))
	result["book_file_after"] = _file_text()
	return result["visible"] and result["saved"] and result["broken_exists"]


# {
#   責務: [_quiet: 仲間の一覧・図鑑を開いて閉じ、話しかけても、プロファイルの中のファイルが一つも変わらないことを確かめます]
#   処理: [
#     1: 保存の前のプロファイルの全ファイルを、バイト列で記録します
#     2: 仲間の一覧を開いて閉じ、図鑑を開いて閉じ、固定キャラクターに話しかけます
#     3: 同じ全ファイルを記録し直し、前と同じかを結果へ入れます
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: 操作の全てが通ったかどうか（bool）]
# }
func _quiet(field: Control, result: Dictionary) -> bool:
	result["files_before"] = _snapshot()
	field.open_owned_roster()
	field.roster_view.hide()
	field.open_monster_book()
	field.monster_book_view.hide()
	await process_frame
	field.open_map("ghost_home")
	await process_frame
	var npc := _npc(field, "kadoka")
	result["talked"] = not npc.is_empty()
	if not npc.is_empty():
		field._handle_interaction(field.session.fixed_mobs.talk(npc, "front"))
	result["files_after"] = _snapshot()
	return result["talked"]


# {
#   責務: [_save_only: 仲間がいるだけの冒険を、戦いも会話もせずに保存します。その結果、図鑑ファイルが増えないことを確かめます]
#   処理: [
#     1: 保存の前に図鑑ファイルの有無を記録します
#     2: 保存し、保存の後に図鑑ファイルの有無を記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: 保存できたかどうか（bool）]
# }
func _save_only(field: Control, result: Dictionary) -> bool:
	result["file_before"] = FileAccess.file_exists(_profile_path(BOOK_FILE))
	result["saved"] = field.save_current_position()
	result["file_after"] = FileAccess.file_exists(_profile_path(BOOK_FILE))
	return result["saved"]


# {
#   責務: [_save_fail: 図鑑ファイルの場所をふさいで保存を一度失敗させ、次の保存が成功すると失敗の知らせが消えることを確かめます]
#   処理: [
#     1: 図鑑ファイルの場所にフォルダを作り、固定キャラクターに話して未保存の記録を作ります
#     2: 保存すると、冒険の位置は保存されますが図鑑は書けず、失敗の知らせが出ることを記録します
#     3: フォルダを消して保存し直し、知らせが消えたことを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: 必要な手順が全て通ったかどうか（bool）]
# }
func _save_fail(field: Control, result: Dictionary) -> bool:
	var blocker := _profile_path(BOOK_FILE)
	DirAccess.make_dir_absolute(blocker)
	field.open_map("ghost_home")
	await process_frame
	var npc := _npc(field, "kadoka")
	if not npc.is_empty():
		field._handle_interaction(field.session.fixed_mobs.talk(npc, "front"))
	result["saved_while_blocked"] = field.save_current_position()
	result["notice_failed"] = _book(field)["notice"]
	DirAccess.remove_absolute(blocker)
	result["saved_after_unblock"] = field.save_current_position()
	result["notice_after"] = _book(field)["notice"]
	result["book_written"] = FileAccess.file_exists(_profile_path(BOOK_FILE))
	return result["saved_while_blocked"] and result["saved_after_unblock"] and result["book_written"]


# {
#   責務: [_status: 図鑑を開き、ゴーストとスライムの説明欄の本文を結果へ入れます。状態異常の耐性が出るかを見るためです]
#   処理: [
#     1: 図鑑を開き、ゴーストとスライムの行を選んで、説明欄の本文を記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: 図鑑を開けたかどうか（bool）]
# }
func _status(field: Control, result: Dictionary) -> bool:
	field.open_monster_book()
	var view = field.monster_book_view
	result["ghost_body"] = _body_of(view, "ghost")
	result["slime_body"] = _body_of(view, "slime")
	return field.monster_book_view.visible


# {
#   責務: [_body_of: 一覧の中の指定の種族を選び、説明欄の本文を返します。一覧に無ければ空文字です]
#   処理: [
#     1: 一覧の項目から種族IDが一致するものを探します
#     2: 見つかれば、その行を表示して説明欄の本文を返します
#   ]
#   引数: [
#     view: 図鑑の画面（Control）
#     species_id: 種族ID（String）
#   ]
#   戻り値: [result: 説明欄の本文（String）]
# }
func _body_of(view: Control, species_id: String) -> String:
	for position in range(view._rows.size()):
		if str(view._rows[position].get("id", "")) == species_id:
			view._show_row(position)
			return view.body.text
	return ""


# {
#   責務: [_snapshot: プロファイルのフォルダにある全ファイルの中身を、16進の文字列で集めます]
#   処理: [
#     1: フォルダのファイル名を取り、中身のバイト列を16進に直して辞書へ入れます
#   ]
#   引数: []
#   戻り値: [result: ファイル名から中身の16進文字列への辞書（Dictionary）]
# }
func _snapshot() -> Dictionary:
	var files := {}
	var folder := _profile_path("")
	for file_name in DirAccess.get_files_at(folder):
		files[file_name] = FileAccess.get_file_as_bytes(folder.path_join(file_name)).hex_encode()
	return files


# {
#   責務: [_newer: 今より新しい版の図鑑を読まず、書きもしないことを確かめます]
#   処理: [
#     1: 画面を開いて理由を記録します
#     2: 戦って保存し、図鑑ファイルのバイト列が変わらないことを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _newer(field: Control, result: Dictionary) -> bool:
	field.open_monster_book()
	result["visible"] = field.monster_book_view.visible
	result["book"] = _book(field)
	field.open_map("fresh_forest")
	await process_frame
	result["battled"] = field.start_wild_battle(0.0, 0.0)
	field._close_battle_scene()
	result["saved"] = field.save_current_position()
	result["file_after_save"] = _file_text()
	return result["visible"] and result["battled"] and result["saved"]


# {
#   責務: [_unknown: 知らない種族IDを画面に出さず、ファイルには残すこと、真偽値でない値を偽として読むことを確かめます]
#   処理: [
#     1: 画面の一覧を記録します。知らない種族が無いことを確かめるための材料です
#     2: 別の種族と戦って保存し、知らない種族が図鑑ファイルに残ることを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _unknown(field: Control, result: Dictionary) -> bool:
	result["book"] = _book(field)
	field.open_map("fresh_forest")
	await process_frame
	# 出現表の重みが変わっても、戦った種族をそのまま記録するため、同じ抽選関数で実際の種族を求めます。
	result["battled"] = field.start_wild_battle(0.9, 0.0)
	result["battled_species"] = WildEncounter.pick(field.session.world.get("spawns", []), 0.9)["spawn"]["species_id"]
	field._close_battle_scene()
	result["saved"] = field.save_current_position()
	result["file_after_save"] = _file_text()
	return result["battled"] and result["saved"]


# {
#   責務: [_ui: メニューの「図鑑」から開き、F5が効かず、Escで閉じることを確かめます]
#   処理: [
#     1: メニューの項目名の順番を記録します
#     2: 「図鑑」のボタンを押して開き、メニューと探索の操作が止まっていることを記録します
#     3: F5と移動を押し、図鑑ファイルと保存結果が変わらないことを記録します
#     4: Escで閉じ、メニューの操作が戻ることを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果を入れる辞書（Dictionary）
#   ]
#   戻り値: [result: 成功ならtrue（bool）]
# }
func _ui(field: Control, result: Dictionary) -> bool:
	var labels: Array = []
	var index := -1
	for button: Button in field.chrome.menu_actions:
		labels.append(button.text)
		if button.text == "図鑑":
			index = labels.size() - 1
	result["labels"] = labels
	field.chrome.toggle_menu()
	field.chrome.menu_actions[index].pressed.emit()
	result["opened"] = field.monster_book_view.visible
	result["menu_visible"] = field.chrome.menu.visible
	result["menu_button_disabled"] = field.chrome.menu_button.disabled
	# 保存は成功すると状態欄の文字が変わるため、変わらないことで保存が止まったと判定します。
	var status_before: String = field.status.text
	var state_before := _file_text("state.json")
	field._unhandled_key_input(_key(KEY_F5))
	field._input(_key(KEY_F5))
	result["save_key_blocked_while_open"] = field.status.text == status_before and state_before == _file_text("state.json")
	field._input(_key(KEY_ESCAPE))
	result["closed_by_escape"] = not field.monster_book_view.visible
	result["menu_button_disabled_after"] = field.chrome.menu_button.disabled
	return result["opened"] and result["closed_by_escape"] and labels.size() == 7 and index >= 0


# {
#   責務: [_detail: 図鑑でメタルスライムの説明欄の高さを測り、長い本文をPageDownで動かせるかを確かめます]
#   処理: [
#     1: 図鑑を開き、メタルスライムを選んで、本文の高さと説明欄の高さを記録します
#     2: 一覧にフォーカスを移し、本文を長くしてからPageDownを送り、説明欄の位置を記録します
#     3: 別の種族を選び直し、説明欄の位置が先頭へ戻ることを記録します
#   ]
#   引数: [
#     field: 本物のフィールド（Control）
#     result: 結果の辞書（Dictionary）
#   ]
#   戻り値: [result: 必要な場面をすべて確かめられたかどうか（bool）]
# }
func _detail(field: Control, result: Dictionary) -> bool:
	field.open_monster_book()
	var view = field.monster_book_view
	var index := -1
	for position in range(view._rows.size()):
		if str(view._rows[position].get("id", "")) == "metal_slime":
			index = position
	if index < 0:
		return false
	view._show_row(index)
	await process_frame
	await process_frame
	result["body"] = view.body.text
	result["portrait_shown"] = view.portrait.texture != null
	result["body_height"] = view.body.get_combined_minimum_size().y
	result["scroll_height"] = view.scroll.size.y
	# 長い本文を作り、一覧にフォーカスを移してPageDownを送ります。
	var long_text := ""
	for line in range(40):
		long_text += "長い説明の行です。\n"
	view._rows[index]["detail"]["description"] = long_text
	view._show_row(index)
	view.list.grab_focus()
	await process_frame
	await process_frame
	result["scroll_before_page_down"] = view.scroll.scroll_vertical
	view._input(_key(KEY_PAGEDOWN))
	await process_frame
	result["scroll_after_page_down"] = view.scroll.scroll_vertical
	# 別の種族を選び直すと、説明欄は先頭へ戻ります。
	view._show_row(0)
	await process_frame
	result["scroll_after_reselect"] = view.scroll.scroll_vertical
	return true


# {
#   責務: [_inspect: 図鑑のあるプロファイルを保存データの検査へ通し、結果を返します]
#   処理: [1: 保存先とデータの場所を渡して検査し、結果の辞書を返します]
#   引数: []
#   戻り値: [result: 検査結果の辞書（Dictionary）]
# }
func _inspect() -> Dictionary:
	var inspector = SaveInspector.new(
		OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT"), OS.get_environment("KADOKA_CONTENT_ROOT")
	)
	return inspector.inspect("default")


# {
#   責務: [_book: 図鑑の一覧を、画面に出すのと同じ項目で作ります]
#   処理: [
#     1: 記録の表示用の一覧を作り、見つけた数・全体の数・理由と項目を返します
#   ]
#   引数: [field: 本物のフィールド（Control）]
#   戻り値: [result: 図鑑の一覧（Dictionary）]
# }
func _book(field: Control) -> Dictionary:
	return field.monster_book_session.view_data()


# {
#   責務: [_npc: 指定の種族の固定キャラクターを、表示中のキャラクターから探します]
#   処理: [1: 表示中のキャラクターの種族IDが一致する最初のものを返します]
#   引数: [
#     field: 本物のフィールド（Control）
#     species_id: 種族ID（String）
#   ]
#   戻り値: [result: 見つかった固定キャラクター（Dictionary）。無ければ空]
# }
func _npc(field: Control, species_id: String) -> Dictionary:
	for mob: Dictionary in field.session.visible_characters:
		if str(mob.get("species_id", "")) == species_id:
			return mob
	return {}


# {
#   責務: [_key: 押された状態のキーボード入力を作ります]
#   処理: [1: 指定の物理キーで押下のInputEventKeyを作って返します]
#   引数: [keycode: 物理キー（int）]
#   戻り値: [result: 押下のキー入力（InputEventKey）]
# }
func _key(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = true
	return event


# {
#   責務: [_profile_path: 一時セーブの既定プロファイルの中のファイルのパスを返します]
#   処理: [1: 保存先の環境変数と既定の名前を結合します]
#   引数: [file_name: ファイル名（String）]
#   戻り値: [result: パス（String）]
# }
func _profile_path(file_name: String) -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default").path_join(file_name)


# {
#   責務: [_file_text: 既定プロファイルのファイルの中身を文字列で返します。無ければ空文字です]
#   処理: [1: ファイルが無い時は空文字、あれば内容を返します]
#   引数: [file_name: プロファイル内のファイル名（String）]
#   戻り値: [result: 中身（String）]
# }
func _file_text(file_name: String = BOOK_FILE) -> String:
	var path := _profile_path(file_name)
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)
