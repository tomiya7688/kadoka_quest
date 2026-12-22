# {
#   責務: [inventory_contract: 所持品文書items.jsonの検証と、個数の増減を行います。ファイルは読み書きしません]
#   フィールド: []
# }
# 設計書: docs/GDScript所持品設計.md
extends RefCounted

const MAX_COUNT := 9007199254740991
# 入手で増やせる所持金の上限です。既に超えている値は減らさず、そのまま保ちます。
const MAX_GOLD := 9999999


# {
#   責務: [validate: 所持品文書の形式を検査し、個数と所持金を整数にそろえた写しを返します]
#   処理: [
#     1: schema_versionが1（省略は1）で、itemsが辞書であることを確認します
#     2: アイテムIDが空でない文字列、個数が0以上の整数であることを確認します
#     3: claimed_events（一度きりのイベントの取得済み記録）が、あれば空でない文字列キーとtrueの辞書であることを確認します
#     4: goldは、キーがある時だけ0以上の整数であることを確認します
#     5: 未知キーを残した写しで、schema_versionと個数と所持金を整数に置き換えます
#   ]
#   引数: [document: items.jsonの内容（Dictionary）]
#   戻り値: [result: 成功時はokとdocument、不正時はokとerrorとmessage（Dictionary）]
# }
static func validate(document: Dictionary) -> Dictionary:
	var version: Variant = document.get("schema_version", 1)
	if not _count(version) or int(version) != 1:
		return _failure("unsupported_schema", "未対応の所持品形式です。")
	if not document.get("items") is Dictionary:
		return _failure("invalid_items", "所持品の一覧がありません。")
	var items := {}
	for item_id: Variant in document["items"]:
		if not item_id is String or item_id.is_empty():
			return _failure("invalid_item_id", "アイテムIDが不正です。")
		if not _count(document["items"][item_id]):
			return _failure("invalid_count", "所持数は0以上の整数にしてください: " + item_id)
		# JSONの数値は小数で読まれるため、整数へ戻さないと「3.0」と書き出されます。
		items[item_id] = int(document["items"][item_id])
	# 取得済み記録が壊れていると二重入手の判定が狂うため、読めない形は拒否します。
	if document.has("claimed_events"):
		if not document["claimed_events"] is Dictionary:
			return _failure("invalid_claimed_events", "取得済みイベントの記録が不正です。")
		for key: Variant in document["claimed_events"]:
			# 値をboolと確かめてから比べます。数値などをtrueと比べるとGodotで実行時エラーになるため、型を先に見ます。
			if (
				not key is String
				or key.is_empty()
				or not (document["claimed_events"][key] is bool)
				or document["claimed_events"][key] != true
			):
				return _failure("invalid_claimed_events", "取得済みイベントの記録が不正です。")
	# 所持金は、キーがあるセーブだけ検査します。キーが無い古いセーブは所持金0として読みます。
	if document.has("gold") and not _count(document["gold"]):
		return _failure("invalid_gold", "所持金の記録が不正です。")
	var normalized := document.duplicate(true)
	normalized["schema_version"] = 1
	normalized["items"] = items
	if document.has("gold"):
		normalized["gold"] = int(document["gold"])
	return {"ok": true, "document": normalized}


# {
#   責務: [gold_of: 検証済みの所持品文書から所持金を返します。読み取るだけで文書は変更しません]
#   処理: [1: goldキーがあればその整数を、無ければ0を返します]
#   引数: [document: 検証済みの所持品文書（Dictionary）]
#   戻り値: [result: 所持金（int）]
# }
static func gold_of(document: Dictionary) -> int:
	return int(document.get("gold", 0))


# {
#   責務: [add_gold: 所持金を増やした所持品文書を作ります。入力は変更しません。上限を超える分は切り捨てますが、既に上限を超えている所持金は減らしません]
#   処理: [
#     1: 文書を検証し、金額が1以上の整数であることを確認します
#     2: 新しい額を、現在額から上限MAX_GOLDまでの範囲で求め、現在額を下回らないようにします
#     3: 写しのgoldへ新しい額を入れて返します
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     amount: 増やす金額。1以上の整数（Variant）
#   ]
#   戻り値: [result: 成功時はokとdocumentとgold（新しい所持金）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func add_gold(document: Dictionary, amount: Variant) -> Dictionary:
	var checked := validate(document)
	if not checked["ok"]:
		return checked
	if not _count(amount) or int(amount) < 1:
		return _failure("invalid_amount", "金額は1以上の整数にしてください。")
	var current := gold_of(checked["document"])
	var gold := maxi(current, mini(current + int(amount), MAX_GOLD))
	var updated: Dictionary = checked["document"]
	updated["gold"] = gold
	return {"ok": true, "document": updated, "gold": gold}


# {
#   責務: [shift_gold: 所持金を指定の額だけ増減した所持品文書を作ります。入力は変更しません。切り捨てはせず、範囲外は拒否します]
#   処理: [
#     1: 文書を検証し、現在額に増減を足します
#     2: 結果が0未満なら所持金不足として拒否します
#     3: 増やす場合に結果がMAX_GOLDを超えるなら拒否します。既に上限を超えている所持金を減らす操作は拒否しません
#     4: 写しのgoldへ新しい額を入れて返します
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     delta: 増減する金額。負数は支払い、正数は受け取り（int）
#   ]
#   戻り値: [result: 成功時はokとdocumentとgold、失敗時はokとerrorとmessage（Dictionary）]
# }
static func shift_gold(document: Dictionary, delta: int) -> Dictionary:
	var checked := validate(document)
	if not checked["ok"]:
		return checked
	var gold := gold_of(checked["document"]) + delta
	if gold < 0:
		return _failure("insufficient_gold", "所持金が足りません。")
	if delta > 0 and gold > MAX_GOLD:
		return _failure("gold_overflow", "所持金の上限を超えるため、受け取れません。")
	var updated: Dictionary = checked["document"]
	updated["gold"] = gold
	return {"ok": true, "document": updated, "gold": gold}


# {
#   責務: [gain: 指定アイテムを増やした所持品文書を作ります。入力は変更しません]
#   処理: [1: 文書・ID・数量を検査し、上限を超えなければ個数を加えます]
#   引数: [
#     document: items.jsonの内容（Dictionary）
#     item_id: アイテムID（String）
#     amount: 増やす数。1以上の整数（Variant）
#   ]
#   戻り値: [result: 成功時はokとdocumentとcount、不正時はokとerrorとmessage（Dictionary）]
# }
static func gain(document: Dictionary, item_id: String, amount: Variant) -> Dictionary:
	return _change(document, item_id, amount, 1)


# {
#   責務: [consume: 指定アイテムを減らした所持品文書を作ります。入力は変更しません]
#   処理: [1: 文書・ID・数量を検査し、所持数が足りれば個数を減らします。0個になってもキーは残します]
#   引数: [
#     document: items.jsonの内容（Dictionary）
#     item_id: アイテムID（String）
#     amount: 減らす数。1以上の整数（Variant）
#   ]
#   戻り値: [result: 成功時はokとdocumentとcount、不足や不正時はokとerrorとmessage（Dictionary）]
# }
static func consume(document: Dictionary, item_id: String, amount: Variant) -> Dictionary:
	return _change(document, item_id, amount, -1)


# {
#   責務: [_change: 入手と消費に共通する検査と増減を行います]
#   処理: [1: 文書・ID・数量を検査し、増減後の個数が0以上かつ上限以下の場合だけ写しへ反映します]
#   引数: [
#     document: items.jsonの内容（Dictionary）
#     item_id: アイテムID（String）
#     amount: 増減する数（Variant）
#     sign: 入手は1、消費は-1（int）
#   ]
#   戻り値: [result: 成功時はokとdocumentとcount、失敗時はokとerrorとmessage（Dictionary）]
# }
static func _change(document: Dictionary, item_id: String, amount: Variant, sign: int) -> Dictionary:
	var checked := validate(document)
	if not checked["ok"]:
		return checked
	if item_id.is_empty():
		return _failure("invalid_item_id", "アイテムIDが不正です。")
	if not _count(amount) or int(amount) < 1:
		return _failure("invalid_amount", "数量は1以上の整数にしてください。")
	var items: Dictionary = checked["document"]["items"]
	var count: int = items.get(item_id, 0) + sign * int(amount)
	if count < 0:
		return _failure("insufficient", "所持数が足りません: " + item_id)
	if count > MAX_COUNT:
		return _failure("count_overflow", "所持数の上限を超えます: " + item_id)
	items[item_id] = count
	return {"ok": true, "document": checked["document"], "count": count}


# {
#   責務: [_count: 値が個数として正確に扱える0以上の整数かを判定します]
#   処理: [1: 数値型・有限・小数部なし・範囲内を確認します。真偽値と文字列は拒否します]
#   引数: [value: 判定する値（Variant）]
#   戻り値: [result: 個数として扱える場合はtrue（bool）]
# }
static func _count(value: Variant) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	return float(value) == floorf(float(value)) and value >= 0 and value <= MAX_COUNT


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
