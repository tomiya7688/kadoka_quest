# {
#   責務: [run_field_object_probe: 置物の矩形と層、定義と絵の失敗、全マップの配置、歩行・敵・調べる結果が変わらないことを実Godotで確認し、結果を1行で出力します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#     checks: 確認した項目数（int）
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const FieldObject = preload("res://engine/field_object.gd")
const FieldEngine = preload("res://engine/field_engine.gd")
const ObjectRepository = preload("res://data/object_repository.gd")
const ContentRepository = preload("res://data/content_repository.gd")
const ContentImages = preload("res://ui/content_images.gd")
const FieldView = preload("res://ui/field_view.gd")
const CELL := 64
const VIEW := Vector2(960, 540)
const SOFT := [
	"flowers_white",
	"flowers_yellow",
	"grass_tuft",
	"lone_shoe",
	"broken_sign",
	"old_box",
	"lost_bag",
	"rope_coil",
	"rusty_kettle"
]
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
#   責務: [_run: 全ての検査を順に実行し、結果を出力して終了コードを決めます]
#   処理: [
#     1: 保存先が絶対パスでなければ、何も書かずに失敗で終えます
#     2: 矩形と層、定義、絵の失敗、全マップ、実画面の順に検査します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var save_root := OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT")
	if not save_root.is_absolute_path():
		failures.append("KADOKA_GDSCRIPT_SAVE_ROOT が絶対パスではありません: '%s'" % save_root)
		_finish()
		return
	var content := OS.get_environment("KADOKA_CONTENT_ROOT")
	_run_geometry()
	_run_definitions()
	_run_maps(content)
	_run_failures(OS.get_environment("KADOKA_BROKEN_ROOT"))
	await _run_screen()
	_finish()


# {
#   責務: [_finish: 検査結果を1行のbase64 JSONで出力し、失敗があれば終了コード1で終了します]
#   処理: [1: 失敗の有無と検査数をまとめて出力して終了します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _finish() -> void:
	var result := {"ok": failures.is_empty(), "failures": Array(failures), "checks": checks}
	print("KADOKA_FIELD_OBJECT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件を1件検査し、偽なら失敗の説明を残します]
#   処理: [1: 検査数を増やし、条件が偽なら説明を追加します]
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
#   責務: [_item: 検査用の配置を作ります]
#   処理: [1: 指定の位置と大きさの配置を返します]
#   引数: [
#     x: 左端のマス（int）
#     y: 一番下の段のマス（int）
#     width: 幅（int）
#     height: 高さ（int）
#   ]
#   戻り値: [result: 配置（Dictionary）]
# }
func _item(x: int, y: int, width: int, height: int) -> Dictionary:
	return {"x": x, "y": y, "width": width, "height": height}


# {
#   責務: [_run_geometry: 1×1・1×2・3×3の矩形と層、画面の端での切れ方、並び順、不正な配置を確認します]
#   処理: [1: pieces と placements の結果を期待値と比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_geometry() -> void:
	var one := FieldObject.pieces(_item(2, 3, 1, 1), Vector2i.ZERO, VIEW, CELL)
	_check(one.size() == 1 and one[0]["layer"] == "back", "1×1は後ろの層だけ")
	_check(one[0]["dest"] == Rect2(128, 192, 64, 64), "1×1の矩形")
	var two := FieldObject.pieces(_item(2, 3, 1, 2), Vector2i.ZERO, VIEW, CELL)
	_check(two.size() == 2 and two[0]["layer"] == "front" and two[1]["layer"] == "back", "1×2は上が前、下が後ろ")
	_check(two[0]["dest"] == Rect2(128, 128, 64, 64) and two[0]["src"] == Rect2(0, 0, 64, 64), "1×2の上の段")
	_check(two[1]["dest"] == Rect2(128, 192, 64, 64) and two[1]["src"] == Rect2(0, 64, 64, 64), "1×2の下の段")
	var three := FieldObject.pieces(_item(5, 6, 3, 3), Vector2i(1, 2), VIEW, CELL)
	_check(three[0]["dest"] == Rect2(256, 128, 192, 128) and three[0]["src"] == Rect2(0, 0, 192, 128), "3×3の上の2段は前")
	_check(three[1]["dest"] == Rect2(256, 256, 192, 64) and three[1]["src"] == Rect2(0, 128, 192, 64), "3×3の下の段は後ろ")
	_check(FieldObject.pieces(_item(40, 3, 1, 1), Vector2i.ZERO, VIEW, CELL).is_empty(), "画面の右の外は描かない")
	_check(FieldObject.pieces(_item(0, 3, 3, 3), Vector2i(3, 0), VIEW, CELL).is_empty(), "画面の左の外は描かない")
	_check(FieldObject.pieces(_item(0, 3, 3, 3), Vector2i(2, 0), VIEW, CELL).size() == 2, "左端で1列だけ見える置物は描く")
	_check(FieldObject.pieces(_item(14, 3, 3, 3), Vector2i.ZERO, VIEW, CELL).size() == 2, "右端で切れる置物は描く")
	_check(FieldObject.pieces(_item(2, 9, 1, 2), Vector2i.ZERO, VIEW, CELL).size() == 2, "下にはみ出しても上の段が見えれば描く")
	var definitions := {"box": {"width": 1, "height": 1, "image_path": "a.png"}}
	var placed := (
		FieldObject
		. placements(
			{
				"id": "m",
				"objects":
				[
					{"id": "d", "object_id": "box", "x": 5, "y": 2},
					{"id": "c", "object_id": "box", "x": 1, "y": 2},
					{"id": "b", "object_id": "box", "x": 9, "y": 1},
					{"id": "e", "object_id": "box", "x": 1, "y": 2},
					{"id": "f", "object_id": "none", "x": 0.0, "y": 9.0},
					{"id": "bad", "object_id": "box", "x": 1.5, "y": 2},
					"text",
				],
			},
			definitions
		)
	)
	var order: Array = placed["items"].map(func(item: Dictionary) -> String: return item["id"])
	_check(order == ["b", "c", "e", "d", "f"], "y、x、書いた順に並ぶ: " + str(order))
	_check(placed["problems"].size() == 3, "不正な配置2件と未定義1件の理由が残る")
	_check(not placed["items"][4]["defined"] and placed["items"][4]["width"] == 1, "定義の無い置物は1×1の未定義")
	_check(FieldObject.placements({"objects": 3}, definitions)["items"].is_empty(), "objectsが配列でなくても止まらない")
	_check(FieldObject.placements({}, definitions)["items"].is_empty(), "objectsが無ければ空")


# {
#   責務: [_run_definitions: 定義の文書の間違いを、その1件だけ捨てて続けることを確認します]
#   処理: [1: 正しい定義と間違った定義を build に渡します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_definitions() -> void:
	var good := {"name": "a", "width": 1, "height": 8, "image_path": "appearance/a.png"}
	var bad := {
		"zero": {"name": "a", "width": 0, "height": 1, "image_path": "a.png"},
		"nine": {"name": "a", "width": 1, "height": 9, "image_path": "a.png"},
		"half": {"name": "a", "width": 1.5, "height": 1, "image_path": "a.png"},
		"parent": {"name": "a", "width": 1, "height": 1, "image_path": "appearance/../a.png"},
		"backslash": {"name": "a", "width": 1, "height": 1, "image_path": "..\\a.png"},
		"absolute": {"name": "a", "width": 1, "height": 1, "image_path": "C:/a.png"},
		"root": {"name": "a", "width": 1, "height": 1, "image_path": "/a.png"},
		"noname": {"width": 1, "height": 1, "image_path": "a.png"},
		"text": "x",
	}
	var objects := bad.duplicate()
	objects["good"] = good
	var built := ObjectRepository.build({"schema_version": 1, "objects": objects})
	_check(built["definitions"].keys() == ["good"], "正しい定義だけが残る: " + str(built["definitions"].keys()))
	_check(built["errors"].size() == bad.size(), "間違いごとに理由が残る")
	for document: Variant in [null, [], {"schema_version": 2, "objects": {}}, {"schema_version": 1, "objects": []}]:
		var broken := ObjectRepository.build(document)
		_check(broken["definitions"].is_empty() and broken["errors"].size() == 1, "壊れた文書は空と理由")


# {
#   責務: [_run_maps: 全マップの置物の定義・絵・はみ出し・固い物の置き場所と、歩行・敵・調べる結果が変わらないことを確認します]
#   処理: [
#     1: objectsの無い全マップは、定義を渡しても描く一覧が空であることを確認します
#     2: 置物があるマップは、配置の問題が無く、全マスがマップ内でイベントと重ならないことを確認します。ただし marker が none のイベント（目印を消して調べ物にしたもの）は例外で、落とし物6種（lone_shoe など）の置物と同じマスに置けるため、この重なり検査から除きます。
#     3: 花と草以外は、一番下の段が歩けないマスであることを確認します
#     4: 置物を消したマップと、全マス・全方向の歩行結果、敵の可否、調べるイベントが同じことを確認します
#   ]
#   引数: [content: コンテンツの基準ディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _run_maps(content: String) -> void:
	var repository := ContentRepository.new(content)
	var blocks: Dictionary = repository.load_blocks()
	var images := ContentImages.new(content)
	var definitions := ObjectRepository.new(content).load_definitions()
	var view := FieldView.new()
	view.size = VIEW
	view.images = images
	var total := 0
	var folders := DirAccess.get_directories_at(content.path_join("data/maps"))
	for map_id: String in folders:
		var world: Dictionary = repository.load_map(map_id)
		_check(not world.is_empty(), map_id + " を読める")
		if not world.has("objects"):
			view.model = {"map": world, "object_definitions": definitions}
			_check(view.object_pieces(Vector2i.ZERO).is_empty(), map_id + " は置物を描かない")
			continue
		var placed := FieldObject.placements(world, definitions)
		_check(placed["problems"].is_empty(), map_id + " の配置に問題が無い: " + str(placed["problems"]))
		var events := {}
		for event: Dictionary in world["events"]:
			# 目印を消したイベント（marker が none）だけは、置物と同じマスに置けます。それ以外のイベントとは重ねられません。
			if str(event.get("marker", "")) != "none":
				events[Vector2i(int(event["x"]), int(event["y"]))] = true
		var rules := FieldEngine.new(world, blocks)
		var bare := world.duplicate(true)
		bare.erase("objects")
		var plain := FieldEngine.new(bare, blocks)
		for item: Dictionary in placed["items"]:
			total += 1
			# 地形を変えずに置くため、小屋の下の段は今の岩壁の上にある必要があります。
			if item["object_id"] == "work_shed":
				for cx in range(item["x"], item["x"] + item["width"]):
					_check(world["tiles"][item["y"]][cx] == "wall", "小屋の下の段は岩壁: %d,%d" % [cx, item["y"]])
			var label: String = map_id + "/" + str(item["id"])
			_check(images.object_texture(item) != null, label + " の絵の大きさが定義と合う")
			var top: int = item["y"] - item["height"] + 1
			_check(
				(
					item["x"] >= 0
					and top >= 0
					and item["x"] + item["width"] <= int(world["width"])
					and item["y"] < int(world["height"])
				),
				label + " がマップからはみ出さない"
			)
			for cx in range(item["x"], item["x"] + item["width"]):
				for cy in range(top, item["y"] + 1):
					_check(not events.has(Vector2i(cx, cy)), label + " はイベントに重ならない")
				if not item["object_id"] in SOFT:
					_check(not rules.tile_allows(cx, item["y"], "player_walkable"), label + " の下の段は歩けないマス")
		var same := true
		for y in int(world["height"]):
			for x in int(world["width"]):
				for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
					var with_objects := rules.resolve_player_move(x, y, step.x, step.y, "front", [], [])
					var without := plain.resolve_player_move(x, y, step.x, step.y, "front", [], [])
					same = same and str(with_objects) == str(without)
				for rule: String in ["player_walkable", "enemy_spawnable", "enemy_walkable"]:
					same = same and rules.tile_allows(x, y, rule) == plain.tile_allows(x, y, rule)
				same = same and str(rules.nearby_event(x, y)) == str(plain.nearby_event(x, y))
				same = same and str(rules.step_transition_at(x, y)) == str(plain.step_transition_at(x, y))
		_check(same, map_id + " は置物の有無で歩行・敵・調べる結果が変わらない")
		_check(str(world.get("spawns")) == str(bare.get("spawns")), map_id + " の敵の表は同じ")
	_check(total >= 40, "置物を置いたマップがある: %d" % total)
	_check(images.warned.is_empty(), "正しい内容では警告が無い: " + str(images.warned.keys()))
	view.free()


# {
#   責務: [_run_failures: 定義が無い・絵が無い・大きさが違う置物は枠になり、警告は1回だけで、他は描けることを確認します]
#   処理: [1: 壊れたコンテンツを読み、object_pieces を2回呼んで結果と警告の数を確かめます]
#   引数: [broken: 呼出元が用意した壊れたコンテンツの基準ディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _run_failures(broken: String) -> void:
	var images := ContentImages.new(broken)
	var view := FieldView.new()
	view.size = VIEW
	view.images = images
	var objects: Array = []
	for name: String in ["good", "missing", "wrong_size", "undefined", "undefined"]:
		objects.append({"id": name, "object_id": name, "x": objects.size(), "y": 2})
	var definitions := ObjectRepository.new(broken).load_definitions()
	view.model = {"map": {"id": "broken", "objects": objects}, "object_definitions": definitions}
	var first := view.object_pieces(Vector2i.ZERO)
	var frames := first.filter(func(part: Dictionary) -> bool: return part["texture"] == null)
	_check(first.size() == 5 and frames.size() == 4, "使えない置物4件だけが枠になる: %d/%d" % [frames.size(), first.size()])
	var count := images.warned.size()
	view.object_pieces(Vector2i.ZERO)
	_check(count == 3 and images.warned.size() == count, "理由は1回ずつ: " + str(images.warned.keys()))
	var missing := ObjectRepository.new(broken.path_join("nothing"))
	_check(missing.load_definitions().is_empty() and missing.errors.size() == 1, "定義の文書が無ければ空と理由")
	view.model = {"map": {"id": "no_definitions", "objects": objects}}
	_check(view.object_pieces(Vector2i.ZERO).size() == 5, "モデルに定義が無くても枠で描く")
	view.free()


# {
#   責務: [_run_screen: 実際のフィールド画面で、置物がマップと一緒に画面へ渡り、移動先で入れ替わることを確認します]
#   処理: [1: 果樹園、丘、置物の無いマップを順に開き、画面の描画の一覧を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_screen() -> void:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.view.size = VIEW
	for map_id: String in ["komorebi_orchard", "kazami_hill"]:
		_check(field.open_map(map_id), map_id + " を開ける")
		await process_frame
		var camera := Vector2i(8, 2) if map_id == "komorebi_orchard" else Vector2i(9, 4)
		var parts: Array = field.view.object_pieces(camera)
		_check(not parts.is_empty(), map_id + " の画面に置物がある")
		_check(parts.all(func(part: Dictionary) -> bool: return part["texture"] != null), map_id + " の置物は全て絵で描く")
	field.open_map("greenwood")
	await process_frame
	_check(field.view.object_pieces(Vector2i.ZERO).is_empty(), "置物の無いマップへ移ると消える")
	field.queue_free()
