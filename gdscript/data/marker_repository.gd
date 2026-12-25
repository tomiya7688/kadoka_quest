# {
#   責務: [marker_repository: data/markers/markers.json を読み、16×16か48×48の絵を検査して名前付きの画像にします。読めない・不正なら空を返し、例外にしません]
#   フィールド: [
#     root: data/を含むプロジェクトの基準ディレクトリ（String）
#     last_error: 直近の失敗理由。成功時は空（String）
#   ]
# }
# 設計書: docs/GDScript地図の目印設計.md
extends RefCounted

const JsonDocuments = preload("res://data/json_documents.gd")
const MARKERS_PATH := "data/markers/markers.json"
const SIZES := [16, 48]
const TRANSPARENT := "."
const SCHEMA_VERSION := 1
var root: String
var last_error := ""


# {
#   責務: [_init: 基準ディレクトリを保持します]
#   処理: [1: 指定のディレクトリを簡約化して保持します。ファイルは読みません]
#   引数: [content_root: data/を含むプロジェクトのディレクトリ（String）]
#   戻り値: [result: なし（void）]
# }
func _init(content_root: String) -> void:
	root = content_root.simplify_path()


# {
#   責務: [load_textures: markers.jsonを読み、検査して、絵の名前をキーにしたImageTextureの辞書を返します]
#   処理: [
#     1: 前回の失敗理由を空へ戻します
#     2: JsonDocuments.read_objectでmarkers.jsonを読みます。失敗したら理由を残して空を返します
#     3: buildで文書を検査し、画像を作ります。成功した時は理由を空のまま返します
#   ]
#   引数: []
#   戻り値: [result: 絵の名前をキーに持つImageTextureの辞書。読めない・不正なら空（Dictionary）]
# }
func load_textures() -> Dictionary:
	# 前回の失敗理由を残さないよう、読込の最初に空へ戻します。
	last_error = ""
	var read: Dictionary = JsonDocuments.read_object(root.path_join(MARKERS_PATH))
	if not read["ok"]:
		last_error = str(read.get("message", "目印の絵を読めませんでした。"))
		return {}
	var textures := build(read["value"])
	if textures.is_empty():
		last_error = "目印の絵のデータが不正です: " + MARKERS_PATH
	return textures


# {
#   責務: [build: 読込済みの絵の文書を検査し、全部の絵を正方形の画像にします。1つでも不正なら全部を捨てて空を返します]
#   処理: [
#     1: schema_versionが1で、paletteと絵がDictionaryであることを確認します
#     2: paletteの各色が「#rrggbb」であることを確認します
#     3: 各絵が名前付きの配列で、行数が16か48、各行がその行数と同じ長さの文字列で、使う文字が「.」かpaletteにあることを確認します
#     4: 検査を通った絵をImageにし、ImageTextureにして名前付きの辞書へ入れます
#   ]
#   引数: [document: 読込済みの絵の文書（Variant）]
#   戻り値: [result: 絵の名前をキーに持つImageTextureの辞書。不正なら空（Dictionary）]
# }
static func build(document: Variant) -> Dictionary:
	if not document is Dictionary:
		return {}
	var version: Variant = document.get("schema_version")
	if not (version is int or version is float) or float(version) != SCHEMA_VERSION:
		return {}
	var palette: Variant = document.get("palette")
	var sprites: Variant = document.get("sprites")
	if not palette is Dictionary or not sprites is Dictionary:
		return {}
	for key: Variant in palette:
		if not key is String or key.length() != 1 or key == TRANSPARENT:
			return {}
		if not _valid_color(palette[key]):
			return {}
	var textures := {}
	for name: Variant in sprites:
		if not name is String or name.is_empty() or not _valid_rows(sprites[name], palette):
			return {}
		textures[name] = _texture(sprites[name], palette)
	return textures


# {
#   責務: [_valid_color: 色の値が「#rrggbb」の文字列か調べます]
#   処理: [1: 文字列で、長さ7、先頭が#、Godotの16進色として有効かを確認します]
#   引数: [value: 色の値（Variant）]
#   戻り値: [result: 有効ならtrue（bool）]
# }
static func _valid_color(value: Variant) -> bool:
	return value is String and value.length() == 7 and value.begins_with("#") and Color.html_is_valid(value)


# {
#   責務: [_valid_rows: 絵の行が16行か48行の正方形で、使う文字がpaletteか透明の「.」だけかを調べます]
#   処理: [
#     1: 値の行数が16か48の配列であることを確認します
#     2: 各行が行数と同じ長さの文字列で、各文字がpaletteか「.」にあることを確認します
#   ]
#   引数: [
#     rows: 絵の行（Variant）
#     palette: 色の辞書（Dictionary）
#   ]
#   戻り値: [result: 有効ならtrue（bool）]
# }
static func _valid_rows(rows: Variant, palette: Dictionary) -> bool:
	if not rows is Array or not rows.size() in SIZES:
		return false
	var size: int = rows.size()
	for row: Variant in rows:
		if not row is String or row.length() != size:
			return false
		var text: String = row
		for index in size:
			var ch: String = text.substr(index, 1)
			if ch != TRANSPARENT and not palette.has(ch):
				return false
	return true


# {
#   責務: [_texture: 検査済みの行と色から正方形のImageTextureを作ります]
#   処理: [
#     1: 行数と同じ大きさのRGBA画像を透明で作ります
#     2: 各文字に対応する色を画素へ書きます。「.」は透明のままにします
#     3: 画像からImageTextureを作ります
#   ]
#   引数: [
#     rows: 検査済みの行（Array）。16行か48行
#     palette: 検査済みの色の辞書（Dictionary）
#   ]
#   戻り値: [result: 作ったImageTexture（ImageTexture）]
# }
static func _texture(rows: Array, palette: Dictionary) -> ImageTexture:
	var size: int = rows.size()
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	for y in size:
		var row: String = rows[y]
		for x in size:
			var ch := row.substr(x, 1)
			if ch != TRANSPARENT:
				image.set_pixel(x, y, Color.html(palette[ch]))
	return ImageTexture.create_from_image(image)
