# {
#   責務: [field_object: マップの置物の配置の検査、並び順、描く矩形と層を求める純粋な計算です。ファイルもNodeも使いません]
#   フィールド: []
# }
# 設計書: docs/GDScript置物設計.md
extends RefCounted


# {
#   責務: [placements: マップのobjectsを検査し、描く順に並べた配置の一覧を作ります。歩行やイベントには使いません]
#   処理: [
#     1: objectsが無ければ空を返します。配列でなければ理由を残して空を返します
#     2: id・object_idが文字列で、x・yが整数値の配置だけを使い、それ以外は理由を残して飛ばします
#     3: 定義があればその大きさ、無ければ1×1にして defined を偽にし、理由を残します
#     4: y、x、書いた順に並べます
#   ]
#   引数: [
#     world: 読込済みのマップ定義（Dictionary）
#     definitions: 検査済みの置物の定義（Dictionary）
#   ]
#   戻り値: [result: items（配置の配列。id・object_id・x・y・width・height・image_path・defined・order）とproblems（PackedStringArray）を持つ辞書（Dictionary）]
# }
static func placements(world: Dictionary, definitions: Dictionary) -> Dictionary:
	var items: Array = []
	var problems := PackedStringArray()
	# objectsは任意の項目なので、無いマップは空として扱います。
	var listed: Variant = world.get("objects", [])
	if not listed is Array:
		problems.append("objects が配列ではありません: " + str(world.get("id", "")))
		return {"items": items, "problems": problems}
	# 1件の間違いで他の置物が消えないよう、使えない配置だけを飛ばします。
	for index in listed.size():
		var entry: Variant = listed[index]
		if (
			not entry is Dictionary
			or not entry.get("id") is String
			or not entry.get("object_id") is String
			or not _is_whole(entry.get("x"))
			or not _is_whole(entry.get("y"))
		):
			problems.append("置物の配置が不正です: %s の %d 件目" % [str(world.get("id", "")), index + 1])
			continue
		# 定義が無くても場所に気づけるよう、1×1の枠を出すための配置は残します。
		var object_id: String = entry["object_id"]
		var defined := definitions.has(object_id)
		var definition: Dictionary = definitions.get(object_id, {})
		if not defined:
			problems.append("置物の定義がありません: " + object_id)
		(
			items
			. append(
				{
					"id": entry["id"],
					"object_id": object_id,
					"x": int(entry["x"]),
					"y": int(entry["y"]),
					"width": int(definition.get("width", 1)),
					"height": int(definition.get("height", 1)),
					"image_path": str(definition.get("image_path", "")),
					"defined": defined,
					"order": index,
				}
			)
		)
	# 手前の置物が後から重なるように、足元の段の順へ並べます。
	items.sort_custom(_before)
	return {"items": items, "problems": problems}


# {
#   責務: [footprint: 置物全体の画面上の矩形を求めます。(x, y)は一番下の段の左端のマスです]
#   処理: [1: 左上のマスを（x, y-高さ+1）とし、カメラとの差をマスの大きさ倍にします]
#   引数: [
#     item: placements の配置（Dictionary）
#     camera: カメラの左上のマス（Vector2i）
#     cell: 1マスのドット数（int）
#   ]
#   戻り値: [result: 画面上の矩形（Rect2）]
# }
static func footprint(item: Dictionary, camera: Vector2i, cell: int) -> Rect2:
	var top := int(item["y"]) - int(item["height"]) + 1
	return Rect2(
		float((int(item["x"]) - camera.x) * cell),
		float((top - camera.y) * cell),
		float(int(item["width"]) * cell),
		float(int(item["height"]) * cell)
	)


# {
#   責務: [pieces: 置物の描く矩形と層を求めます。一番下の段は人物の後ろ、それより上の段は人物の手前です]
#   処理: [
#     1: 全体の矩形が画面と重ならなければ空を返します
#     2: 高さが2マス以上なら、上の段を前の層にします
#     3: 一番下の段を後ろの層にします
#   ]
#   引数: [
#     item: placements の配置（Dictionary）
#     camera: カメラの左上のマス（Vector2i）
#     view_size: 描画先の大きさ（Vector2）
#     cell: 1マスのドット数（int）
#   ]
#   戻り値: [result: 描画の一覧。各要素は layer（"back"か"front"）、src（絵の切り出し Rect2）、dest（描く矩形 Rect2）（Array）。画面外なら空]
# }
static func pieces(item: Dictionary, camera: Vector2i, view_size: Vector2, cell: int) -> Array:
	var result: Array = []
	var full := footprint(item, camera, cell)
	if not Rect2(Vector2.ZERO, view_size).intersects(full):
		return result
	# 人物が後ろを通ると隠れるように、一番下より上の段だけを手前の層へ分けます。
	var upper := full.size.y - cell
	if upper > 0.0:
		var upper_size := Vector2(full.size.x, upper)
		result.append({"layer": "front", "src": Rect2(Vector2.ZERO, upper_size), "dest": Rect2(full.position, upper_size)})
	var lower_size := Vector2(full.size.x, cell)
	var offset := Vector2(0, upper)
	result.append({"layer": "back", "src": Rect2(offset, lower_size), "dest": Rect2(full.position + offset, lower_size)})
	return result


# {
#   責務: [_before: 配置の描く順（y、x、書いた順）を比べます]
#   処理: [1: yが違えばy、次にx、最後に書いた順で比べます]
#   引数: [
#     first: 配置（Dictionary）
#     second: 配置（Dictionary）
#   ]
#   戻り値: [result: firstを先に描くならtrue（bool）]
# }
static func _before(first: Dictionary, second: Dictionary) -> bool:
	if first["y"] != second["y"]:
		return first["y"] < second["y"]
	if first["x"] != second["x"]:
		return first["x"] < second["x"]
	return first["order"] < second["order"]


# {
#   責務: [_is_whole: 値が小数部の無い数かを調べます]
#   処理: [1: 整数か、有限で小数部の無い小数であることを確認します]
#   引数: [value: 値（Variant）]
#   戻り値: [result: 整数値ならtrue（bool）]
# }
static func _is_whole(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and value == floorf(value)
