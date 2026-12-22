# {
#   責務: [shop_contract: 店データ（data/items/shops.json）の検査と、道具1個の買う・売るを所持品文書への計算として行います。読込はload_fileの1回だけで、書込みはしません]
#   フィールド: [
#     SHOPS_PATH: 店データの場所（data/からのパス）（String）
#     MAX_PRICE: 買値・売値の上限（int）
#   ]
# }
# 設計書: docs/GDScript店設計.md
extends RefCounted

const SHOPS_PATH := "data/items/shops.json"
const MAX_PRICE := 9999999
const Items = preload("res://engine/inventory_contract.gd")


# {
#   責務: [load_file: 店データのファイルを読み、検査した結果を返します。ファイルは書き換えません]
#   処理: [
#     1: ファイルが無ければ理由を返します
#     2: JSONとして読み、辞書でなければ理由を返します
#     3: validateで検査して返します
#   ]
#   引数: [path: 店データの絶対パス（String）]
#   戻り値: [result: 成功時はokとshops、失敗時はokとerrorとmessage（Dictionary）]
# }
static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("missing_file", "店データがありません。")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return _failure("invalid_json", "店データのJSONが不正です。")
	return validate(parsed)


# {
#   責務: [validate: 店データの形式を検査し、読めた店と道具だけを残した写しを返します。値が不正な行は除きます]
#   処理: [
#     1: schema_versionが1で、shopsが辞書であることを確認します
#     2: 店IDが空でなく、名前が空でない文字列で、itemsが配列の店だけを残します
#     3: 各行を_rowsで検査し、不正な行・同じ道具の2行目以降を除きます
#   ]
#   引数: [document: data/items/shops.jsonの内容（Dictionary）]
#   戻り値: [result: 成功時はokとshops（店IDから{name, items}への辞書）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func validate(document: Dictionary) -> Dictionary:
	var version: Variant = document.get("schema_version")
	if not (version is int or version is float) or float(version) != 1.0:
		return _failure("unsupported_schema", "未対応の店データ形式です。")
	if not document.get("shops") is Dictionary:
		return _failure("invalid_shops", "店の一覧がありません。")
	var shops := {}
	for shop_id: Variant in document["shops"]:
		var shop: Variant = document["shops"][shop_id]
		# 読めない店は、ほかの店を残して除きます。
		if not shop_id is String or shop_id.is_empty() or not shop is Dictionary:
			continue
		var shop_name: Variant = shop.get("name")
		if not shop_name is String or shop_name.is_empty() or not shop.get("items") is Array:
			continue
		shops[shop_id] = {"name": shop_name, "items": _rows(shop["items"])}
	return {"ok": true, "shops": shops}


# {
#   責務: [shop_of: 検査済みの店データから店IDの店を返します]
#   処理: [1: 店IDが無ければ理由を返し、あればその店を返します]
#   引数: [
#     catalog: loadFileまたはvalidateの成功結果（Dictionary）
#     shop_id: 店ID（String）
#   ]
#   戻り値: [result: 成功時はokとshop（{name, items}）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func shop_of(catalog: Dictionary, shop_id: String) -> Dictionary:
	var shops: Dictionary = catalog.get("shops", {})
	if not shops.has(shop_id):
		return _failure("unknown_shop", "店が見つかりません: " + shop_id)
	return {"ok": true, "shop": shops[shop_id]}


# {
#   責務: [buy: 店の道具を1個買い、所持金を減らして道具を1個増やした所持品文書を作ります。入力は変更しません]
#   処理: [
#     1: 店で買える道具（buyがある行）かを確認します
#     2: 所持金を買値の分だけ減らし、足りなければ拒否します
#     3: 減らした文書へ道具を1個加えます。上限を超えれば拒否します
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     shop: shop_ofの店（{name, items}）（Dictionary）
#     item_id: 買う道具ID（String）
#   ]
#   戻り値: [result: 成功時はokとdocumentとcount（買後の個数）とgold（買後の所持金）とprice、失敗時はokとerrorとmessage（Dictionary）]
# }
static func buy(document: Dictionary, shop: Dictionary, item_id: String) -> Dictionary:
	var row := _row_of(shop, item_id)
	if not row.has("buy"):
		return _failure("not_for_sale", "この店では買えません: " + item_id)
	var price: int = row["buy"]
	var spent := Items.shift_gold(document, -price)
	if not spent["ok"]:
		return spent
	var gained := Items.gain(spent["document"], item_id, 1)
	if not gained["ok"]:
		return gained
	return {
		"ok": true,
		"document": gained["document"],
		"count": gained["count"],
		"gold": Items.gold_of(gained["document"]),
		"price": price
	}


# {
#   責務: [sell: 道具を1個減らし、店の売値の分だけ所持金を増やした所持品文書を作ります。入力は変更しません]
#   処理: [
#     1: 店で売れる道具（sellがある行）かを確認します
#     2: 道具を1個減らします。持っていなければ拒否します
#     3: 所持金を売値の分だけ増やします。上限を超えれば拒否し、超えた分は捨てません
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     shop: shop_ofの店（{name, items}）（Dictionary）
#     item_id: 売る道具ID（String）
#   ]
#   戻り値: [result: 成功時はokとdocumentとcount（売後の個数）とgold（売後の所持金）とprice、失敗時はokとerrorとmessage（Dictionary）]
# }
static func sell(document: Dictionary, shop: Dictionary, item_id: String) -> Dictionary:
	var row := _row_of(shop, item_id)
	if not row.has("sell"):
		return _failure("not_sellable", "この店では売れません: " + item_id)
	var price: int = row["sell"]
	var consumed := Items.consume(document, item_id, 1)
	if not consumed["ok"]:
		return consumed
	var earned := Items.shift_gold(consumed["document"], price)
	if not earned["ok"]:
		return earned
	return {"ok": true, "document": earned["document"], "count": consumed["count"], "gold": earned["gold"], "price": price}


# {
#   責務: [_rows: 店の行の並びを検査し、道具IDから{buy, sell}の辞書へまとめます]
#   処理: [
#     1: 道具IDが空でない文字列の行だけを見ます
#     2: 同じ道具IDの2行目以降は、1行目の値に関係なく除きます
#     3: _price_rowで値を検査し、不正な行を除きます
#   ]
#   引数: [rows: 店の行の並び（Array）]
#   戻り値: [result: 道具IDから{buy, sell}への辞書（Dictionary）]
# }
static func _rows(rows: Array) -> Dictionary:
	var items := {}
	var seen := {}
	for row: Variant in rows:
		if not row is Dictionary or not row.get("item_id") is String or row["item_id"].is_empty():
			continue
		var item_id: String = row["item_id"]
		if seen.has(item_id):
			continue
		seen[item_id] = true
		var prices := _price_row(row)
		if not prices.is_empty():
			items[item_id] = prices
	return items


# {
#   責務: [_price_row: 1行の買値と売値を検査し、使える値だけを返します]
#   処理: [
#     1: buyとsellのうち、ある方の値を1以上9999999以下の整数として確認します。1つでも不正なら行ごと除きます
#     2: 両方無い行は除きます。両方あって売値が買値を超える行も除きます
#   ]
#   引数: [row: 店の1行（Dictionary）]
#   戻り値: [result: {buy, sell}のうち存在する値だけを持つ辞書。除く行は空の辞書（Dictionary）]
# }
static func _price_row(row: Dictionary) -> Dictionary:
	var prices := {}
	for key: String in ["buy", "sell"]:
		if not row.has(key):
			continue
		if not _is_price(row[key]):
			return {}
		prices[key] = int(row[key])
	if prices.is_empty():
		return {}
	if prices.has("buy") and prices.has("sell") and prices["sell"] > prices["buy"]:
		return {}
	return prices


# {
#   責務: [_is_price: 値が金額として使える整数かを判定します]
#   処理: [1: 数値型・有限・小数部なし・1以上MAX_PRICE以下を確認します。真偽値と文字列は拒否します]
#   引数: [value: 判定する値（Variant）]
#   戻り値: [result: 金額として使える場合はtrue（bool）]
# }
static func _is_price(value: Variant) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	return float(value) == floorf(float(value)) and value >= 1 and value <= MAX_PRICE


# {
#   責務: [_row_of: 店の中の道具の行を返します]
#   処理: [1: 店のitemsから道具IDの行を取り出します。無ければ空の辞書を返します]
#   引数: [
#     shop: 店（{name, items}）（Dictionary）
#     item_id: 道具ID（String）
#   ]
#   戻り値: [result: {buy, sell}の行。無ければ空（Dictionary）]
# }
static func _row_of(shop: Dictionary, item_id: String) -> Dictionary:
	var items: Dictionary = shop.get("items", {})
	return items.get(item_id, {})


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
