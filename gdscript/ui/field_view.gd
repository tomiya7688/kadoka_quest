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
const MARKER_BIG_SIZE := 48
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
		_draw_marker(marker, camera, false)
	for character: Dictionary in model["characters"]:
		_draw_character(character, camera)
	_draw_character(player, camera)
	# 48×48の大きな目印の上の2段は、人物と主人公の手前に出します。人が木の後ろで葉に隠れます。
	for marker: Dictionary in model.get("markers", []):
		_draw_marker(marker, camera, true)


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
