# {
#   責務: [run_item_name_probe: 道具の表示名の読込を実Godotで実行し、道具IDから名前への辞書を1行で出力します]
#   フィールド: []
# }
extends SceneTree

const ItemNameRepository = preload("res://data/item_name_repository.gd")


# {
#   責務: [_initialize: コンテンツのルートから表示名を読み、結果を出力して終了します]
#   処理: [
#     1: KADOKA_CONTENT_ROOTの場所から道具の表示名を読みます
#     2: 結果をbase64のJSONで1行出力し、終了コード0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var names: Dictionary = ItemNameRepository.load_names(OS.get_environment("KADOKA_CONTENT_ROOT"))
	print("KADOKA_NAME_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify({"names": names})))
	quit(0)
