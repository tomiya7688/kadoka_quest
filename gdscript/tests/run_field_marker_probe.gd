# {
#   責務: [run_field_marker_probe: 目印の決め方、絵のデータの検査、既存マップの全イベント、実Godotの画面での宝箱の取得済み表示を確認し、結果を1行で出力します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#     checks: 確認した項目数（int）
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const FieldMarker = preload("res://engine/field_marker.gd")
const MarkerRepository = preload("res://data/marker_repository.gd")
const ContentRepository = preload("res://data/content_repository.gd")
const SaveStore = preload("res://data/field_save_store.gd")
const Inventory = preload("res://application/inventory.gd")
var failures: PackedStringArray = []
var checks := 0


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 決め方、絵のデータ、既存マップ、実画面の順に検査し、結果を出力して終了コードを決めます]
#   処理: [
#     1: 最初に、保存先（KADOKA_GDSCRIPT_SAVE_ROOT）が絶対パスか確かめ、違えば何も書かずに失敗で終えます
#     2: 決め方と絵のデータを、ファイルを読まずに検査します
#     3: 実際のマップ全部のイベントに目印が1つずつ決まり、unknownにならないことを確認します
#     4: 実画面で宝箱を調べ、取得済みの絵に変わることと、マップを移すと入れ替わることを確認します
#     5: 結果を1行のbase64 JSONで出力し、失敗があれば終了コード1で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	# 保存先が空や相対パスだと、どこへ書くか分からないため、何も書かずに終えます。
	if not save_root.is_absolute_path():
		failures.append("KADOKA_GDSCRIPT_SAVE_ROOT が絶対パスではありません: '%s'" % save_root)
		_finish()
		return
	var content := _content_root()
	var textures: Dictionary = MarkerRepository.new(content).load_textures()
	_run_decision()
	_run_marker_data(content, textures)
	_run_existing_maps(content, textures)
	await _run_screen()
	_finish()


# {
#   責務: [_finish: 検査結果を1行のbase64 JSONで出力し、失敗があれば終了コード1で終了します]
#   処理: [1: 失敗の有無と検査数をまとめて出力し、失敗があれば終了コード1で終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _finish() -> void:
	var result := {"ok": failures.is_empty(), "failures": Array(failures), "checks": checks}
	print("KADOKA_FIELD_MARKER_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件を1件検査し、偽なら失敗の説明を残します]
#   処理: [1: 検査数を増やし、条件が偽なら説明を失敗一覧へ追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     label: 期待動作の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)


# {
#   責務: [_content_root: 検査に使うコンテンツのルートを返します]
#   処理: [1: KADOKA_CONTENT_ROOTがあればそれを、無ければgdscriptの親フォルダを返します]
#   引数: []
#   戻り値: [result: コンテンツのルート（String）]
# }
func _content_root() -> String:
	var configured := OS.get_environment("KADOKA_CONTENT_ROOT")
	if not configured.is_empty():
		return configured
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()


# {
#   責務: [_names: 検査に使う絵の名前の集合を作ります]
#   処理: [1: 設計書の絵の名前を、値がtrueの辞書にします]
#   引数: []
#   戻り値: [result: 絵の名前をキーに持つ辞書（Dictionary）]
# }
func _names() -> Dictionary:
	var names := {}
	for name: String in [
		"sign",
		"note",
		"chest",
		"chest_used",
		"tree",
		"tree_used",
		"person",
		"inn",
		"shop",
		"church",
		"exit_up",
		"exit_down",
		"exit_left",
		"exit_right",
		"rock",
		"spring",
		"ledger",
		"unknown",
	]:
		names[name] = true
	return names


# {
#   責務: [_world: 5×5の検査用マップを作ります]
#   処理: [1: idと寸法を決め、指定のイベントを並べたマップ定義を返します]
#   引数: [events: イベントの配列（Array）]
#   戻り値: [result: 検査用のマップ定義（Dictionary）]
# }
func _world(events: Array) -> Dictionary:
	return {"id": "m", "width": 5, "height": 5, "events": events}


# {
#   責務: [_one: 1つのイベントの目印を求めます]
#   処理: [
#     1: イベントを1件だけ持つマップを作り、目印を決めます
#     2: 目印が無ければ空文字、あれば絵の名前を返します
#   ]
#   引数: [
#     event: イベント（Dictionary）
#     names: 使える絵の名前の辞書（Dictionary）
#     claimed: 取得済み記録の辞書（Dictionary）
#   ]
#   戻り値: [result: 絵の名前、目印なしなら空文字（String）]
# }
func _one(event: Dictionary, names: Variant = null, claimed: Dictionary = {}) -> String:
	var use_names: Dictionary = _names() if names == null else names
	var found: Array = FieldMarker.markers(_world([event]), use_names, claimed)
	if found.is_empty():
		return ""
	return str(found[0]["sprite"])


# {
#   責務: [_event: 指定の位置と種類のイベントを作ります]
#   処理: [1: id・位置・種類を持つ辞書を返します]
#   引数: [
#     x: x座標（int）
#     y: y座標（int）
#     type: 種類（String）
#   ]
#   戻り値: [result: イベント（Dictionary）]
# }
func _event(x: int, y: int, type: String) -> Dictionary:
	return {"id": "e%d_%d" % [x, y], "x": x, "y": y, "type": type}


# {
#   責務: [_run_decision: 目印の決め方を、種類・marker指定・取得済み・四辺と角の矢印・壊れたイベントについて確認します]
#   処理: [
#     1: 種類ごとの目印を確認します
#     2: markerの指定（none、名前あり、名前なし）を確認します
#     3: 取得済みの表示（then.onceの有無、記録の有無、取得済みの絵の有無）を確認します
#     4: 出口の矢印を四辺と角で確認します
#     5: 壊れたイベントや壊れたマップで例外が出ず、目印が出ないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_decision() -> void:
	_check(_one(_event(1, 1, "message")) == "sign", "messageは看板")
	_check(_one(_event(1, 1, "inn")) == "inn", "innは同じ名前の絵")
	_check(_one(_event(1, 1, "shop")) == "shop", "shopは同じ名前の絵")
	_check(_one(_event(1, 1, "church")) == "church", "churchは同じ名前の絵")
	_check(_one(_event(1, 1, "password_spring")) == "spring", "password_springは泉")
	_check(_one(_event(1, 1, "open_manager")) == "ledger", "open_managerは台帳")
	_check(_one(_event(1, 1, "wild_contact")) == "unknown", "知らない種類はunknown")
	_check(_one(_event(1, 1, "")) == "unknown", "種類が空でもunknown")

	# 出口の矢印: 端なら向き、端でなければexit_up、角は左右を優先。
	_check(_one(_event(0, 2, "transition")) == "exit_left", "左の端はexit_left")
	_check(_one(_event(4, 2, "transition")) == "exit_right", "右の端はexit_right")
	_check(_one(_event(2, 0, "transition")) == "exit_up", "上の端はexit_up")
	_check(_one(_event(2, 4, "transition")) == "exit_down", "下の端はexit_down")
	_check(_one(_event(2, 2, "transition")) == "exit_up", "端でなければexit_up")
	_check(_one(_event(0, 0, "transition")) == "exit_left", "左上の角は左を優先")
	_check(_one(_event(4, 0, "transition")) == "exit_right", "右上の角は右を優先")
	_check(_one(_event(0, 4, "transition")) == "exit_left", "左下の角は左を優先")
	_check(_one(_event(4, 4, "transition")) == "exit_right", "右下の角は右を優先")

	# marker指定: none、名前あり、名前なし（種類から決めた絵に戻る）。
	var chest_marked := _event(1, 1, "message")
	chest_marked["marker"] = "chest"
	_check(_one(chest_marked) == "chest", "markerの名前の絵を使う")
	var none_marked := _event(1, 1, "inn")
	none_marked["marker"] = "none"
	_check(_one(none_marked) == "", "markerのnoneは目印を出さない")
	var unknown_name := _event(1, 1, "message")
	unknown_name["marker"] = "zzz"
	_check(_one(unknown_name) == "sign", "知らないmarkerは種類から決めた絵へ戻る")
	var missing_sprite := _event(1, 1, "message")
	missing_sprite["marker"] = "chest"
	_check(_one(missing_sprite, {"sign": true}) == "sign", "絵が無いmarkerは種類から決めた絵へ戻る")

	# 取得済み: then.onceのイベントで記録があり、取得済みの絵がある時だけ空の絵にする。
	var once := _event(1, 1, "message")
	once["id"] = "ev"
	once["marker"] = "chest"
	once["then"] = {"type": "give_item", "item_id": "orange", "once": true}
	_check(_one(once, _names(), {"m/ev": true}) == "chest_used", "取得済みならchest_used")
	_check(_one(once, _names(), {}) == "chest", "未取得ならchest")
	_check(_one(once, _names(), {"other/ev": true}) == "chest", "別マップの記録では取得済みにならない")
	var no_used := {"sign": true, "chest": true}
	_check(_one(once, no_used, {"m/ev": true}) == "chest", "取得済みの絵が無ければ元の絵")
	var repeatable := once.duplicate(true)
	repeatable["then"]["once"] = false
	_check(_one(repeatable, _names(), {"m/ev": true}) == "chest", "onceでないイベントは取得済みにしない")
	var no_then := _event(1, 1, "message")
	no_then["id"] = "ev"
	no_then["marker"] = "chest"
	_check(_one(no_then, _names(), {"m/ev": true}) == "chest", "thenが無いイベントは取得済みにしない")
	# 単独のgive_item: 自身のonceで取得済みを決める（取得前はchest、取得後はchest_used）。
	var lone := {"id": "lone", "x": 1, "y": 1, "type": "give_item", "marker": "chest", "item_id": "orange", "once": true}
	_check(_one(lone, _names(), {}) == "chest", "単独give_itemの取得前はchest")
	_check(_one(lone, _names(), {"m/lone": true}) == "chest_used", "単独give_itemの取得後はchest_used")
	var lone_repeatable := lone.duplicate(true)
	lone_repeatable.erase("once")
	_check(_one(lone_repeatable, _names(), {"m/lone": true}) == "chest", "単独give_itemでonceが無ければ変わらない")
	# thenのtypeがgive_itemでない時は、入手の定義と見ないので変わらない。
	var other_then := _event(1, 1, "message")
	other_then["id"] = "ev"
	other_then["marker"] = "chest"
	other_then["then"] = {"type": "message", "once": true}
	_check(_one(other_then, _names(), {"m/ev": true}) == "chest", "thenのtypeがgive_itemでなければ変わらない")

	# 壊れたデータ: 例外にせず、目印は出さない（壊れたイベントだけ飛ばす）。
	_check(FieldMarker.markers({}, _names(), {}).is_empty(), "マップが空なら目印は無い")
	_check(FieldMarker.markers(_world([]), {}, {}).is_empty(), "絵が無ければ目印は無い")
	_check(FieldMarker.markers({"id": "m", "events": "bad"}, _names(), {}).is_empty(), "eventsが配列でなければ無い")
	var broken: Array = [
		"not a dictionary",
		{"id": "b", "x": "1", "y": 1, "type": "message"},
		{"id": "b", "x": 1, "type": "message"},
		{"id": "b", "x": 1.5, "y": null, "type": "message"},
	]
	_check(FieldMarker.markers(_world(broken), _names(), {}).is_empty(), "壊れたイベントは飛ばす")
	var mixed: Array = ["bad", _event(2, 2, "message")]
	_check(FieldMarker.markers(_world(mixed), _names(), {}).size() == 1, "壊れたイベントの他は描く")


# {
#   責務: [_run_marker_data: 絵のデータの読込と検査を確認します。壊れたデータは空として扱い、例外にしません]
#   処理: [
#     1: 実際のdata/markers/markers.jsonから、設計の名前がすべて16×16の画像として読めることを確認します（枚数は固定しません）
#     2: 壊れた文書の例（型違い、行数・列数の違い、paletteに無い文字、色の書式）を渡し、空になることを確認します
#     3: 無いファイル・壊れたJSONを読んでも空になることを確認します
#   ]
#   引数: [
#     content: コンテンツのルート（String）
#     textures: 実際の絵の辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _run_marker_data(content: String, textures: Dictionary) -> void:
	# 設計の名前がすべて読めることを確認します。枚数は固定しません。
	for name: String in [
		"sign",
		"note",
		"chest",
		"chest_used",
		"tree",
		"tree_used",
		"person",
		"inn",
		"shop",
		"church",
		"exit_up",
		"exit_down",
		"exit_left",
		"exit_right",
		"rock",
		"spring",
		"ledger",
		"terminal",
		"unknown",
	]:
		var texture: Variant = textures.get(name)
		_check(texture is ImageTexture and texture.get_width() == 16 and texture.get_height() == 16, "16×16の画像: " + name)

	var good := _document({"a": _sprite("k")})
	_check(MarkerRepository.build(good).has("a"), "正しい文書は読める")
	_check(MarkerRepository.build([]).is_empty(), "オブジェクトでなければ空")
	var version := good.duplicate(true)
	version["schema_version"] = 2
	_check(MarkerRepository.build(version).is_empty(), "schema_versionが違えば空")
	var color := good.duplicate(true)
	color["palette"]["k"] = "red"
	_check(MarkerRepository.build(color).is_empty(), "paletteの色が#rrggbbでなければ空")
	var short_row := good.duplicate(true)
	short_row["sprites"]["a"][0] = "kkkk"
	_check(MarkerRepository.build(short_row).is_empty(), "行の長さが16でなければ空")
	var few_rows := good.duplicate(true)
	few_rows["sprites"]["a"].pop_back()
	_check(MarkerRepository.build(few_rows).is_empty(), "行数が16でなければ空")
	var unknown_char := _document({"a": _sprite("z")})
	_check(MarkerRepository.build(unknown_char).is_empty(), "paletteに無い文字があれば空")
	var not_array := good.duplicate(true)
	not_array["sprites"]["a"] = "kkkk"
	_check(MarkerRepository.build(not_array).is_empty(), "絵が配列でなければ空")
	var not_string := good.duplicate(true)
	not_string["sprites"]["a"][3] = 5
	_check(MarkerRepository.build(not_string).is_empty(), "行が文字列でなければ空")

	_check(MarkerRepository.new(content.path_join("no-such-content")).load_textures().is_empty(), "無いファイルは空")
	var broken_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("broken_markers")
	var folder_error := DirAccess.make_dir_recursive_absolute(broken_root.path_join("data/markers"))
	_check(folder_error == OK, "壊れた絵の確認用フォルダを作れる: %d" % folder_error)
	var broken_file := FileAccess.open(broken_root.path_join("data/markers/markers.json"), FileAccess.WRITE)
	_check(broken_file != null, "壊れた絵の確認用ファイルを開ける")
	if broken_file != null:
		broken_file.store_string("{")
		broken_file.close()
	# 同じインスタンスで失敗の後に読込先を直して成功すると、理由が空へ戻ることを確認します。
	var repository := MarkerRepository.new(broken_root)
	_check(repository.load_textures().is_empty() and repository.last_error != "", "壊れたJSONは空で理由を残す")
	repository.root = content
	_check(not repository.load_textures().is_empty(), "同じインスタンスで直した読込先から読める")
	_check(repository.last_error == "", "成功した読込の後は理由が空になる: " + repository.last_error)
	# 1.5のような小数の座標は飛ばし、1.0のような小数部の無い数は整数として扱います。
	var fractional_x := _event(1, 1, "message")
	fractional_x["x"] = 1.5
	_check(_one(fractional_x) == "", "x が1.5なら目印を出さない")
	var fractional_y := _event(1, 1, "message")
	fractional_y["y"] = 2.5
	_check(_one(fractional_y) == "", "y が2.5なら目印を出さない")
	var whole_float := _event(1, 1, "message")
	whole_float["x"] = 1.0
	whole_float["y"] = 1.0
	_check(_one(whole_float) == "sign", "x・yが1.0なら整数として目印を出す")


# {
#   責務: [_document: 検査用の絵の文書を作ります]
#   処理: [1: schema_version・palette（kは黒）・絵の辞書を組み立てます]
#   引数: [sprites: 絵の辞書（Dictionary）]
#   戻り値: [result: 絵の文書（Dictionary）]
# }
func _document(sprites: Dictionary) -> Dictionary:
	return {"schema_version": 1, "palette": {"k": "#000000"}, "sprites": sprites}


# {
#   責務: [_sprite: 1文字を16行×16列で埋めた絵を作ります]
#   処理: [1: 指定の1文字を16行並べて返します]
#   引数: [ch: 埋める1文字（String）]
#   戻り値: [result: 16行の文字列の配列（Array）]
# }
func _sprite(ch: String) -> Array:
	var rows: Array = []
	for row in 16:
		rows.append(ch.repeat(16))
	return rows


# {
#   責務: [_run_existing_maps: 実際の全マップで、全イベントに目印が1つずつ決まり、unknownが出ないことを確認します]
#   処理: [
#     1: data/maps の各フォルダのマップを読みます
#     2: 各マップの目印の数がイベントの数と同じで、unknownが無いことを確認します
#   ]
#   引数: [
#     content: コンテンツのルート（String）
#     textures: 実際の絵の辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _run_existing_maps(content: String, textures: Dictionary) -> void:
	var repository := ContentRepository.new(content)
	var ids := DirAccess.get_directories_at(content.path_join("data/maps"))
	_check(ids.size() >= 6, "マップが6つ以上ある")
	for id: String in ids:
		var world: Dictionary = repository.load_map(id)
		_check(not world.is_empty(), "マップを読める: " + id)
		var markers: Array = FieldMarker.markers(world, textures, {})
		_check(markers.size() == world["events"].size(), "全イベントに目印: " + id)
		for marker: Dictionary in markers:
			_check(marker["sprite"] != "unknown", "unknownにならない: %s %s" % [id, marker])


# {
#   責務: [_run_screen: 実画面で宝箱を調べ、取得済みの絵へ変わること、マップを移すと入れ替わることを確認します]
#   処理: [
#     1: 所持品を空にし、グリーンウッドの宝箱の前（20,7）から上を向いて開きます
#     2: 目印が宝箱の絵で、画面へ渡す目印も同じであることを確認します
#     3: 調べるキー（E）で宝箱を調べ、みかんが入り、目印が空の絵になることを確認します
#     4: 別のマップへ移すと目印が入れ替わり、戻ると取得済みの絵のままであることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_screen() -> void:
	_write_items({"schema_version": 1, "items": {}, "gold": 0})
	for old: Node in root.get_children():
		old.queue_free()
	await process_frame
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.open_map("greenwood", {"x": 20, "y": 7, "direction": "back"})
	await process_frame
	_check(_sprite_at(field.field_markers, 20, 6) == "chest", "宝箱の目印は取得前の絵")
	_check(_sprite_at(field.view.model["markers"], 20, 6) == "chest", "画面へ渡す目印も取得前の絵")
	await _tap(KEY_E)
	var diagnosis := (
		" 状態: %s 位置: %d,%d 向き: %s" % [field.status.text, field.session.x, field.session.y, field.session.direction]
	)
	_check(_inventory().load_items()["items"].get("orange", 0) == 1, "宝箱を調べるとみかんが入る:" + diagnosis)
	_check(_sprite_at(field.field_markers, 20, 6) == "chest_used", "取得後は保持している目印が空の絵になる")
	_check(_sprite_at(field.view.model["markers"], 20, 6) == "chest_used", "取得後は画面へ渡す目印も空の絵になる")
	field.open_map("fresh_forest")
	await process_frame
	_check(_sprite_at(field.field_markers, 20, 26) == "note", "別のマップへ移すと目印が入れ替わる")
	_check(_sprite_at(field.field_markers, 20, 6) == "", "別のマップでは宝箱の目印が消える")
	field.open_map("greenwood", {"x": 20, "y": 7, "direction": "back"})
	await process_frame
	_check(_sprite_at(field.field_markers, 20, 6) == "chest_used", "戻ると取得済みの絵のまま")


# {
#   責務: [_sprite_at: 目印の配列から指定の位置の絵の名前を返します]
#   処理: [1: 位置が一致する最初の目印の絵の名前を返し、無ければ空文字を返します]
#   引数: [
#     markers: 目印の配列（Array）
#     x: x座標（int）
#     y: y座標（int）
#   ]
#   戻り値: [result: 絵の名前、無ければ空文字（String）]
# }
func _sprite_at(markers: Array, x: int, y: int) -> String:
	for marker: Dictionary in markers:
		if int(marker["x"]) == x and int(marker["y"]) == y:
			return str(marker["sprite"])
	return ""


# {
#   責務: [_write_items: 検査用に所持品ファイルを指定の内容で書きます]
#   処理: [
#     1: 所持品ファイルのフォルダを作ります。失敗したら検査の失敗として残します
#     2: 所持品ファイルを開き、JSONとして書きます。開けなければ検査の失敗として残します
#   ]
#   引数: [document: 書く所持品文書（Dictionary）]
#   戻り値: [result: 書けたらtrue（bool）]
# }
func _write_items(document: Dictionary) -> bool:
	var folder_error := DirAccess.make_dir_recursive_absolute(_items_path().get_base_dir())
	if folder_error != OK:
		_check(false, "所持品のフォルダを作れる: %d" % folder_error)
		return false
	var file := FileAccess.open(_items_path(), FileAccess.WRITE)
	if file == null:
		_check(false, "所持品ファイルを開ける")
		return false
	file.store_string(JSON.stringify(document))
	file.close()
	return true


# {
#   責務: [_items_path: 検査用の所持品ファイルの場所を返します]
#   処理: [1: 専用の保存先のdefaultフォルダの下のitems/items.jsonを返します]
#   引数: []
#   戻り値: [result: 所持品ファイルのパス（String）]
# }
func _items_path() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default/items/items.json")


# {
#   責務: [_inventory: 検査用の専用保存先に対する所持品を返します]
#   処理: [1: 専用の保存先からInventoryを作ります]
#   引数: []
#   戻り値: [result: 所持品（RefCounted）]
# }
func _inventory() -> RefCounted:
	return Inventory.new(SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")), "default")


# {
#   責務: [_tap: 1つのキーを押して離し、入力を処理させます]
#   処理: [1: 押下と解放の入力イベントを順に画面へ渡し、各フレームを進めます]
#   引数: [keycode: キー（Key）]
#   戻り値: [result: なし（void）]
# }
func _tap(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		root.push_input(event)
		await process_frame
