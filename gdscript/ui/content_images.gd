# {
#   責務: [content_images: External PNG adaptation/cache と置物の定義（objects.json）の読込; no game outcomes or species repository access.]
#   フィールド: [
#     asset_root: asset・基準ディレクトリ（String）
#     species: 種族（Dictionary）
#     cache: cache（Dictionary）
#     content_root: data/を含むコンテンツの基準ディレクトリ（String）
#     warned: 一度出した警告の文。同じ警告を繰り返さないために持ちます（Dictionary）
#     definitions_cache: 置物の定義。まだ読んでいなければnull（Variant）
#   ]
# }
extends RefCounted
## External PNG adaptation/cache; no game outcomes or species repository access.

const ObjectRepository = preload("res://data/object_repository.gd")
const OBJECT_CELL := 64

var asset_root: String
var species: Dictionary = {}
var cache: Dictionary = {}
var content_root: String
var warned: Dictionary = {}
var definitions_cache: Variant = null


# {
#   責務: [_init: content・画像一覧が利用する初期状態と依存を設定する]
#   処理: [1: content・画像一覧が利用する初期状態と依存を設定する]
#   引数: [root_path: content・基準ディレクトリ（String）]
#   戻り値: [result: なし（void）。必要な状態更新は処理内で行う]
# }
func _init(root_path: String) -> void:
	content_root = root_path.simplify_path()
	asset_root = root_path.path_join("assets").simplify_path()


# {
#   責務: [object_definitions: 置物の定義を最初の1回だけ読み、以後は同じ辞書を返します]
#   処理: [
#     1: 読込済みならそのまま返します
#     2: object_repository で読み、使えなかった理由を警告に出します
#   ]
#   引数: []
#   戻り値: [result: 置物IDをキーにした定義の辞書（Dictionary）]
# }
func object_definitions() -> Dictionary:
	if definitions_cache == null:
		var repository := ObjectRepository.new(content_root)
		definitions_cache = repository.load_definitions()
		for message: String in repository.errors:
			warn_once(message)
	return definitions_cache


# {
#   責務: [object_texture: 置物の絵を読み、定義の大きさ（幅×64、高さ×64）と合うものだけを返します]
#   処理: [
#     1: texture で assets の内側の絵を読みます（同じ絵の読込は1回だけ）
#     2: 絵が無いか大きさが違えば、理由を1回だけ警告してnullを返します
#   ]
#   引数: [item: 置物の配置。image_path・width・heightを持ちます（Dictionary）]
#   戻り値: [result: 絵のTexture2D。使えなければnull（Variant）]
# }
func object_texture(item: Dictionary) -> Variant:
	var path := str(item.get("image_path", ""))
	var image: Variant = texture(path)
	if image == null:
		warn_once("置物の絵を読めません: " + path)
		return null
	if image.get_size() != Vector2(int(item["width"]), int(item["height"])) * OBJECT_CELL:
		warn_once("置物の絵の大きさが定義と違います: " + path)
		return null
	return image


# {
#   責務: [warn_once: 同じ警告を1回だけ出します]
#   処理: [1: まだ出していない文なら記録して push_warning します]
#   引数: [message: 警告の文（String）]
#   戻り値: [result: なし（void）]
# }
func warn_once(message: String) -> void:
	if not warned.has(message):
		warned[message] = true
		push_warning(message)


# {
#   責務: [texture: content・画像一覧のtextureを求める]
#   処理: [1: content・画像一覧のtextureを求める]
#   引数: [relative: relative（String）]
#   戻り値: [result: content・画像一覧のtextureを求めるための結果（Variant）]
# }
func texture(relative: String) -> Variant:
	if relative.is_empty():
		return null
	var path := asset_root.path_join(relative).simplify_path()
	if relative.is_absolute_path() or not path.begins_with(asset_root + "/"):
		return null
	if not cache.has(path):
		cache[path] = null
		if FileAccess.file_exists(path):
			var image := Image.load_from_file(path)
			if image != null and not image.is_empty():
				cache[path] = ImageTexture.create_from_image(image)
	return cache[path]


# {
#   責務: [character_texture: content・画像一覧のキャラクター・textureを求める]
#   処理: [1: content・画像一覧のキャラクター・textureを求める]
#   引数: [
#     species_id: 種族・識別子（String）
#     direction: direction（String）
#   ]
#   戻り値: [result: content・画像一覧のキャラクター・textureを求めるための結果（Variant）]
# }
func character_texture(species_id: String, direction: String) -> Variant:
	var definition: Dictionary = species.get(species_id, {})
	var sprites: Dictionary = definition.get("field_sprites", {})
	return texture(str(sprites.get(direction, definition.get("field_sprite_path", ""))))


# {
#   責務: [portrait_texture: 種族の戦闘用の絵（species.json の portrait_path）を安全に読み、無ければnullを返します。]
#   処理: [
#     1: species から種族定義を探し、portrait_path を取り出します
#     2: texture で、assets の内側にある画像だけを読みます（読めなければnull）
#   ]
#   引数: [
#     species_id: 種族・識別子（String）
#   ]
#   戻り値: [result: 絵のTexture2D。無い・読めない場合はnull（Variant）]
# }
func portrait_texture(species_id: String) -> Variant:
	var definition: Dictionary = species.get(species_id, {})
	return texture(str(definition.get("portrait_path", "")))


# {
#   責務: [block_texture: content・画像一覧のブロック・textureを求める]
#   処理: [1: content・画像一覧のブロック・textureを求める]
#   引数: [block: ブロック（Dictionary）]
#   戻り値: [result: content・画像一覧のブロック・textureを求めるための結果（Variant）]
# }
func block_texture(block: Dictionary) -> Variant:
	var appearance: Dictionary = block.get("appearance", {})
	if appearance.get("type") == "path":
		return texture(str(appearance.get("value", "")))
	return null
