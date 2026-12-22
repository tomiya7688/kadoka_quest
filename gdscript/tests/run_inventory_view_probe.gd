# {
#   責務: [run_inventory_view_probe: 所持品画面の一覧・説明・並べ替え・まとめる操作を、専用の保存先で実Godotにより検証します]
#   フィールド: [failures: 失敗した期待動作の説明一覧（PackedStringArray）]
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
const InventoryView = preload("res://ui/inventory_view.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_set_items: 検査用に所持品を指定の内容へ置き換えます]
#   処理: [1: 現在のdigestを読み、指定の個数だけの文書を保存します]
#   引数: [
#     inventory: Inventory（RefCounted）
#     items: 道具IDごとの個数（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _set_items(inventory: RefCounted, items: Dictionary) -> void:
	var loaded: Dictionary = inventory.load_items()
	var written: Dictionary = inventory.save_document({"schema_version": 1, "items": items}, loaded["digest"])
	_check(written["ok"], "検査用の所持品を保存できる")


# {
#   責務: [_run: 表示・説明・並べ替え・まとめる成功・不足時の不変を確認します]
#   処理: [
#     1: 所持品画面を作り、道具と残数の表示と説明を確認します
#     2: まとめる成功で消費と入手を確認します
#     3: みかん不足とカゴなしで、まとめるが効かず所持品が変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var surface := Control.new()
	root.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inventory := Inventory.new(SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")), "default")
	var content_root := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var view := InventoryView.new()
	surface.add_child(view)
	view.configure(inventory, content_root)
	# 表示: 持っている道具と残数が出て、個数0の道具は出ない。
	_set_items(inventory, {"orange": 4, "kago": 1, "apple": 5, "pear": 0})
	view.refresh()
	await process_frame
	var rows: PackedStringArray = _rows(view)
	_check(rows.size() == 3, "個数1以上の3種類だけが並ぶ: %s" % [rows])
	_check("みかん  x4" in rows and "カゴ  x1" in rows and "りんご  x5" in rows, "名前と残数が出る: %s" % [rows])
	_check(not _joined(rows).contains("なし"), "個数0の道具は出ない")
	view.item_list.select(rows.find("カゴ  x1"))
	view._on_item_selected(rows.find("カゴ  x1"))
	_check(view.detail.text.contains("カゴ") and view.detail.text.contains("効果はありません"), "道具を選ぶと名前と説明が出る: " + view.detail.text)
	view.item_list.select(rows.find("りんご  x5"))
	view._on_item_selected(rows.find("りんご  x5"))
	_check(view.detail.text.contains("りんご") and view.detail.text.contains("20%"), "果物の説明に回復割合が出る: " + view.detail.text)
	# 並べ替え: 名前順と個数の多い順で並びが変わる。
	var name_order: PackedStringArray = _rows(view)
	view.toggle_sort()
	var saved_order: PackedStringArray = _rows(view)
	_check(
		saved_order[0] == "りんご  x5" and saved_order[1] == "みかん  x4" and name_order != saved_order,
		"個数順に切り替わる: %s / %s" % [name_order, saved_order]
	)
	view.toggle_sort()
	_check(_rows(view) == name_order, "名前順へ戻る")
	# まとめる成功: カゴ1・みかん3を消費し、まとめたみかん1を得る。
	_check(not view.bundle_button.disabled, "カゴとみかん4個ならまとめるを選べる")
	_check(view.bundle(), "まとめるが成功する")
	var after: Dictionary = inventory.load_items()["items"]
	_check(
		after.get("kago") == 0 and after.get("orange") == 1 and after.get("orange_bundle") == 1,
		"カゴ1・みかん3を消費しまとめたみかん1を得る: %s" % [after]
	)
	_check(after.get("apple") == 5, "他の道具は変わらない")
	_check(view.bundle_button.disabled, "まとめた後はカゴが無くなり選べない")
	# 不足: みかん2個、カゴなし、どちらも所持品は変わらない。
	for case: Dictionary in [{"kago": 1, "orange": 2}, {"orange": 5}, {"kago": 1}]:
		_set_items(inventory, case)
		view.refresh()
		var before: Dictionary = inventory.load_items()["items"].duplicate(true)
		_check(view.bundle_button.disabled, "条件が足りない時はまとめるが選べない: %s" % [case])
		_check(view.bundle_note.text.contains("まとめられません"), "理由が出る: " + view.bundle_note.text)
		_check(not view.bundle(), "足りない時のまとめるは効かない: %s" % [case])
		_check(inventory.load_items()["items"] == before, "所持品は変わらない: %s" % [case])
	# 所持金: 保存された所持金を見出しの下に表示します。所持金の無い古いセーブは0です。
	_check(view.gold_label.text == "所持金: 0ゴールド", "所持金の無いセーブは0と表示: " + view.gold_label.text)
	var stored: Dictionary = inventory.load_items()
	var saved: Dictionary = inventory.save_document({"schema_version": 1, "items": {"apple": 1}, "gold": 12}, stored["digest"])
	_check(saved["ok"], "所持金つきの所持品を保存できる")
	view.refresh()
	_check(view.gold_label.text == "所持金: 12ゴールド", "所持金を表示する: " + view.gold_label.text)
	# 読めない所持品: 一度正常に表示した後で壊したり消したりして refresh しても、所持金の表示は空文字になります。
	var items_path: String = OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default").path_join("items").path_join(
		"items.json"
	)
	_write_text(items_path, '{"schema_version": 1, "items": {"apple": 1}, "gold": 12}')
	view.refresh()
	_check(view.gold_label.text == "所持金: 12ゴールド", "正常な所持品では所持金を表示する: " + view.gold_label.text)
	_write_text(items_path, "{ broken")
	view.refresh()
	_check(view.gold_label.text == "", "壊れた所持品では所持金を空文字にする: " + view.gold_label.text)
	_write_text(items_path, '{"schema_version": 1, "items": {"apple": 1}, "gold": 3}')
	view.refresh()
	_check(view.gold_label.text == "所持金: 3ゴールド", "復旧すると再び表示する: " + view.gold_label.text)
	DirAccess.remove_absolute(items_path)
	view.refresh()
	_check(view.gold_label.text == "", "所持品が無い時は所持金を空文字にする: " + view.gold_label.text)
	# 後続の検査のため、空の正常な所持品に戻します。
	_write_text(items_path, '{"schema_version": 1, "items": {}}')
	# 空の所持品。
	_set_items(inventory, {})
	view.refresh()
	_check(view.item_list.item_count == 0 and view.detail.text.contains("持っていません"), "空の表示")
	print(
		(
			"KADOKA_INVENTORY_VIEW_RESULT="
			+ Marshalls.utf8_to_base64(JSON.stringify({"ok": failures.is_empty(), "failures": Array(failures)}))
		)
	)
	quit(0)


# {
#   責務: [_write_text: 検査用に所持品ファイルを直接書き換えます。壊れた内容や消えた状態を作るために使います]
#   処理: [1: 書込みで開いて文字列を書き、閉じます]
#   引数: [
#     path: 書き込むファイルのパス（String）
#     text: 書く内容（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# {
#   責務: [_rows: 一覧の行の文字を順に集めます]
#   処理: [1: 全行の文字を配列へ入れます]
#   引数: [view: 所持品画面（Control）]
#   戻り値: [result: 行の文字の一覧（PackedStringArray）]
# }
func _rows(view: Control) -> PackedStringArray:
	var rows: PackedStringArray = []
	for index in view.item_list.item_count:
		rows.append(view.item_list.get_item_text(index))
	return rows


# {
#   責務: [_joined: 文字の一覧を空白でつなぎます]
#   処理: [1: 空白区切りで連結します]
#   引数: [rows: 文字の一覧（PackedStringArray）]
#   戻り値: [result: 連結した文字列（String）]
# }
func _joined(rows: PackedStringArray) -> String:
	return " ".join(rows)


# {
#   責務: [_check: 条件が偽なら失敗一覧へ説明を追加します]
#   処理: [1: 偽の時だけ説明を追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
