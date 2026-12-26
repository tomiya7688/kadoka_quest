# {
#   責務: [field_view: Draw a supplied snapshot. Does not move actors or invoke repository/services.]
#   フィールド: [
#     model: model（Dictionary）
#     images: 画像一覧（RefCounted）
#     object_world: object_items を作った時のマップ（Dictionary）
#     object_items: 今のマップの置物の配置（Array）
#   ]
# }
extends Control
## Draw a supplied snapshot. Does not move actors or invoke repository/services.

const FieldObject = preload("res://engine/field_object.gd")

const CELL := 64
const OBJECT_FRAME_COLOR := Color("#8a8a8a")
const MARKER_BIG_SIZE := 48
var model: Dictionary = {}
var images: RefCounted
var object_world: Dictionary = {}
var object_items: Array = []


# {
#   責務: [show_snapshot: フィールド・表示のshow・独立した状態の写しを求める]
#   処理: [1: フィールド・表示のshow・独立した状態の写しを求める]
#   引数: [
#     snapshot: 独立した状態の写し（Dictionary）
#     image_provider: 画像・provider（RefCounted）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func show_snapshot(snapshot: Dictionary, image_provider: RefCounted) -> void:
	model = snapshot
	images = image_provider
	queue_redraw()


# {
#   責務: [_draw: フィールド・表示を描画する]
#   処理: [1: フィールド・表示を描画する]
#   引数: []
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#000000"))
	if model.is_empty():
		return
	var world: Dictionary = model["map"]
	var player: Dictionary = model["player"]
	var columns := maxi(1, int(size.x / CELL))
	var rows := maxi(1, int(size.y / CELL))
	var camera := Vector2i(
		clampi(int(player["x"]) - (columns >> 1), 0, maxi(0, int(world["width"]) - columns)),
		clampi(int(player["y"]) - (rows >> 1), 0, maxi(0, int(world["height"]) - rows)),
	)
	for sy in mini(rows, int(world["height"])):
		for sx in mini(columns, int(world["width"])):
			var block_id: String = world["tiles"][sy + camera.y][sx + camera.x]
			_draw_tile(Rect2(sx * CELL, sy * CELL, CELL, CELL), model["blocks"].get(block_id, {}))
	# 置物の下の段は地形の上、目印より下に描きます。
	var objects := object_pieces(camera)
	_draw_objects(objects, "back")
	# 目印は地形の上、キャラクターの下に描きます。人物が目印の手前に出ます。
	for marker: Dictionary in model.get("markers", []):
		_draw_marker(marker, camera, false)
	for character: Dictionary in model["characters"]:
		_draw_character(character, camera)
	_draw_character(player, camera)
	# 置物の上の段は人物の手前、大きな目印の上の段より下に描きます。
	_draw_objects(objects, "front")
	# 48×48の大きな目印の上の2段は、人物と主人公の手前に出します。人が木の後ろで葉に隠れます。
	for marker: Dictionary in model.get("markers", []):
		_draw_marker(marker, camera, true)


# {
#   責務: [object_pieces: 今のマップの置物について、画面内の描画の一覧を作ります。見た目だけで、状態は変えません]
#   処理: [
#     1: objectsの無いマップは、空を返します
#     2: マップが替わった時だけ配置を作り直し、問題は1回だけ警告します
#     3: 定義や絵が使えない置物は、置物全体の灰色の枠を後ろの層に1つ出します
#     4: 使える置物は層ごとの矩形に、絵を付けます
#   ]
#   引数: [camera: カメラの左上のマス（Vector2i）]
#   戻り値: [result: layer・dest・src・textureを持つ描画の配列。textureがnullなら枠を描きます（Array）]
# }
func object_pieces(camera: Vector2i) -> Array:
	var result: Array = []
	var world: Dictionary = model.get("map", {})
	if not world.has("objects"):
		return result
	if not is_same(world, object_world):
		object_world = world
		# 定義は起動時に検査済みのものをモデルから受け取ります。無ければ全て枠になります。
		var placed: Dictionary = FieldObject.placements(world, model.get("object_definitions", {}))
		object_items = placed["items"]
		for message: String in placed["problems"]:
			images.warn_once(message)
	for item: Dictionary in object_items:
		var parts := FieldObject.pieces(item, camera, size, CELL)
		if parts.is_empty():
			continue
		var image: Variant = images.object_texture(item) if item["defined"] else null
		if image == null:
			result.append({"layer": "back", "dest": FieldObject.footprint(item, camera, CELL), "texture": null})
			continue
		for part: Dictionary in parts:
			part["texture"] = image
			result.append(part)
	return result


# {
#   責務: [_draw_objects: 置物の描画の一覧から、指定の層だけを描きます]
#   処理: [1: 絵があれば切り出して描き、無ければ灰色の枠を描きます]
#   引数: [
#     parts: object_pieces の戻り値（Array）
#     layer: 描く層。"back"か"front"（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _draw_objects(parts: Array, layer: String) -> void:
	for part: Dictionary in parts:
		if part["layer"] != layer:
			continue
		if part["texture"] == null:
			draw_rect(part["dest"].grow(-4), OBJECT_FRAME_COLOR, false, 4.0)
		else:
			draw_texture_rect_region(part["texture"], part["dest"], part["src"])


# {
#   責務: [_draw_tile: マスを描画する]
#   処理: [1: マスを描画する]
#   引数: [
#     rect: 表示矩形（Rect2）
#     block: ブロック（Dictionary）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _draw_tile(rect: Rect2, block: Dictionary) -> void:
	var appearance: Dictionary = block.get("appearance", {})
	var color := Color("#344052")
	if appearance.get("type") == "color":
		color = Color.from_string(str(appearance.get("value", "")), color)
	draw_rect(rect, color)
	var image: Variant = images.block_texture(block)
	if image != null:
		draw_texture_rect(image, rect, false)


# {
#   責務: [marker_pieces: 目印の絵を描く矩形と層を計算します。16×16は1マス、48×48は3×3マスで、下の段の中央がイベントのマスです]
#   処理: [
#     1: 48×48なら左上を（x-1, y-2）、16×16なら（x, y）として、絵全体の矩形を求めます
#     2: 絵全体の矩形が画面と重ならなければ、空の一覧を返します
#     3: 16×16は1つの描画（後ろの層）にします
#     4: 48×48は上の32行を前の層（3×2マス）、下の16行を後ろの層（3×1マス）に分けます
#   ]
#   引数: [
#     texture_size: 絵の大きさ（Vector2）
#     cell: イベントのマス（Vector2i）
#     camera: カメラの左上のマス（Vector2i）
#     view_size: 描画先の大きさ（Vector2）
#   ]
#   戻り値: [result: 描画の一覧。各要素は layer（"back"か"front"）、src（絵の切り出し Rect2）、dest（描く矩形 Rect2）（Array）。画面外なら空]
# }
static func marker_pieces(texture_size: Vector2, cell: Vector2i, camera: Vector2i, view_size: Vector2) -> Array:
	var pieces: Array = []
	var span := 1
	var origin := cell
	if int(texture_size.x) == MARKER_BIG_SIZE:
		span = 3
		origin = Vector2i(cell.x - 1, cell.y - 2)
	var full := Rect2(
		float((origin.x - camera.x) * CELL), float((origin.y - camera.y) * CELL), float(span * CELL), float(span * CELL)
	)
	if not Rect2(Vector2.ZERO, view_size).intersects(full):
		return pieces
	if span == 1:
		pieces.append({"layer": "back", "src": Rect2(Vector2.ZERO, texture_size), "dest": full})
		return pieces
	var upper := int(texture_size.y) * 2 / 3
	(
		pieces
		. append(
			{
				"layer": "front",
				"src": Rect2(0, 0, texture_size.x, upper),
				"dest": Rect2(full.position, Vector2(3 * CELL, 2 * CELL)),
			}
		)
	)
	(
		pieces
		. append(
			{
				"layer": "back",
				"src": Rect2(0, upper, texture_size.x, texture_size.y - upper),
				"dest": Rect2(full.position + Vector2(0, 2 * CELL), Vector2(3 * CELL, CELL)),
			}
		)
	)
	return pieces


# {
#   責務: [_draw_marker: 画面内にある目印の絵を描きます。層（後ろか前）が一致する部分だけを描きます]
#   処理: [
#     1: 絵がなければ何もしません
#     2: marker_pieces で描く矩形と層を求めます
#     3: 指定の層の部分を描きます。16×16は従来どおり draw_texture_rect で描きます
#   ]
#   引数: [
#     marker: 目印（x・y・texture を持つDictionary）
#     camera: カメラの左上のマス（Vector2i）
#     front: 前の層（人物の手前）を描くならtrue（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _draw_marker(marker: Dictionary, camera: Vector2i, front: bool) -> void:
	var texture: Variant = marker.get("texture")
	if texture == null:
		return
	var wanted := "front" if front else "back"
	var whole := Rect2(Vector2.ZERO, texture.get_size())
	for piece: Dictionary in marker_pieces(texture.get_size(), Vector2i(int(marker["x"]), int(marker["y"])), camera, size):
		if piece["layer"] != wanted:
			continue
		if piece["src"] == whole:
			draw_texture_rect(texture, piece["dest"], false)
		else:
			draw_texture_rect_region(texture, piece["dest"], piece["src"])


# {
#   責務: [_draw_character: キャラクターを描画する]
#   処理: [1: キャラクターを描画する]
#   引数: [
#     character: キャラクター（Dictionary）
#     camera: カメラ（Vector2i）
#   ]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _draw_character(character: Dictionary, camera: Vector2i) -> void:
	var cell := (
		Vector2(float(character.get("display_x", character["x"])), float(character.get("display_y", character["y"])))
		- Vector2(camera)
	)
	var rect := Rect2(cell.x * CELL, cell.y * CELL, CELL, CELL)
	if not Rect2(Vector2.ZERO, size).intersects(rect):
		return
	var image: Variant = images.character_texture(str(character["species_id"]), str(character.get("direction", "front")))
	if image == null:
		draw_rect(rect.grow(-12), Color("#f4eeee"))
		return
	var image_size: Vector2 = image.get_size()
	var fit := minf(CELL / image_size.x, CELL / image_size.y)
	var target_size := image_size * fit
	draw_texture_rect(image, Rect2(rect.position + (rect.size - target_size) / 2, target_size), false)
