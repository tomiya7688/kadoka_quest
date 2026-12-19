# {
#   責務: [map_item_event: マップイベントのgive_itemを検査し、既存の所持品の保存経路で道具を持ち物に加えます]
#   フィールド: []
# }
# 設計書: docs/GDScript所持品設計.md
extends RefCounted

const FruitCatalog = preload("res://engine/fruit_catalog.gd")

# {
#   責務: [MAX_QUANTITY: give_itemで一度に加えられる数量の上限です。巨大な値でint変換が不正になるのを防ぎます]
# }
const MAX_QUANTITY := 99


# {
#   責務: [apply: give_itemの指定を検査し、問題がなければ所持品へ加えて保存します。不正なら何も変えず理由を返します]
#   処理: [
#     1: 指定がDictionaryで、item_idが空でないStringかつ既知の道具IDであることを確認します
#     2: quantityを確認します。省略時は1、整数でない・1未満・MAX_QUANTITYを超える値は失敗にします
#     3: 所持品のgainへ渡して保存し、結果を返します
#   ]
#   引数: [
#     spec: give_itemのフィールド（item_idとquantity）を持つ辞書（Variant）
#     inventory: 所持品（Inventory）
#     known_items: 既知の道具IDをキーに持つ辞書（Dictionary）
#   ]
#   戻り値: [result: 成功時はokとitem_idとquantityとcount、失敗時はokとerrorとmessage（Dictionary）]
# }
static func apply(spec: Variant, inventory: RefCounted, known_items: Dictionary) -> Dictionary:
	if not spec is Dictionary:
		return _failure("invalid_event", "give_itemの指定が不正です。")
	var item_id: Variant = spec.get("item_id")
	if not item_id is String or item_id.is_empty() or not known_items.has(item_id):
		return _failure("invalid_item_id", "道具IDが不正です: " + str(item_id))
	var quantity: Variant = spec.get("quantity", 1)
	# JSON由来の整数はfloatで届くため、小数部のないfloatも整数として扱います。
	var whole: bool = quantity is int or (quantity is float and is_finite(quantity) and quantity == floorf(quantity))
	if not whole or quantity < 1 or quantity > MAX_QUANTITY:
		return _failure("invalid_quantity", "数量は1以上99以下の整数にしてください。")
	var gained: Dictionary = inventory.gain(item_id, int(quantity))
	if not gained["ok"]:
		return gained
	return {"ok": true, "item_id": item_id, "quantity": int(quantity), "count": gained["count"]}


# {
#   責務: [_failure: 理由付きの失敗結果を作ります]
#   処理: [1: エラー識別子と表示文をまとめます]
#   引数: [
#     error: エラー識別子（String）
#     message: 表示文（String）
#   ]
#   戻り値: [result: okがfalseの結果（Dictionary）]
# }
static func _failure(error: String, message: String) -> Dictionary:
	return {"ok": false, "error": error, "message": message}
