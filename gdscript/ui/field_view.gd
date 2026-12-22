# {
#   責務: [field_view: Draw a supplied snapshot. Does not move actors or invoke repository/services.]
#   フィールド: [
#     model: model（Dictionary）
#     images: 画像一覧（RefCounted）
#   ]
# }
extends Control
## Draw a supplied snapshot. Does not move actors or invoke repository/services.

const CELL := 64
var model: Dictionary = {}
var images: RefCounted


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
	# 目印は地形の上、キャラクターの下に描きます。人物が目印の手前に出ます。
	for marker: Dictionary in model.get("markers", []):
		_draw_marker(marker, camera)
	for character: Dictionary in model["characters"]:
		_draw_character(character, camera)
	_draw_character(player, camera)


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
#   責務: [_draw_marker: 画面内にある目印の絵を1マスに描きます。画面の外の目印は描きません]
#   処理: [
#     1: 目印の位置をカメラ基準のマス位置へ変換し、画面と重ならなければ何もしません
#     2: 画像を1マス（CELL）の矩形へ描きます。画像の拡大は表示の最近傍フィルタに任せます
#   ]
#   引数: [
#     marker: 目印（x・y・sprite・textureを持つDictionary）
#     camera: カメラの左上のマス（Vector2i）
#   ]
#   戻り値: [result: なし（void）]
# }
func _draw_marker(marker: Dictionary, camera: Vector2i) -> void:
	var rect := Rect2(float((int(marker["x"]) - camera.x) * CELL), float((int(marker["y"]) - camera.y) * CELL), CELL, CELL)
	if not Rect2(Vector2.ZERO, size).intersects(rect):
		return
	var texture: Variant = marker.get("texture")
	if texture == null:
		return
	draw_texture_rect(texture, rect, false)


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
