# {
#   責務: [request_contract: 頼みごと（type: request）の定義を検査し、道具の足りている数を求め、渡した後の所持品文書を計算します。ファイルは読み書きしません]
#   フィールド: []
# }
# 設計書: docs/GDScript頼みごと設計.md
extends RefCounted

const Inventory = preload("res://engine/inventory_contract.gd")

# {
#   責務: [MAX_QUANTITY: 頼みごとの1道具あたりの個数の上限です。道具の入手と同じ99です]
# }
const MAX_QUANTITY := 99


# {
#   責務: [parse: 頼みごとの定義を検査し、needsとreward（items・gold）を整数にそろえた形で返します。不正なら理由を返します]
#   処理: [
#     1: eventがDictionaryで、idが空でない文字列であることを確認します
#     2: needsを1件以上の並びとして検査します。各道具は既知のIDで、個数は1以上99以下の整数です。同じ道具の重複は拒否します
#     3: rewardがDictionaryであることを確認します。reward.itemsは省略可ですが、あれば同じ規則で検査します
#     4: reward.goldは省略時0とし、あれば0以上かつ所持金の上限以下の整数であることを確認します
#     5: 道具もお金も無い報酬は拒否します
#   ]
#   引数: [
#     event: 頼みごとのイベント（Variant。JSONの値）
#     known_items: 既知の道具IDをキーに持つ辞書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok・needs（{item_id, quantity}の並び）・items（同じ形）・gold（int）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func parse(event: Variant, known_items: Dictionary) -> Dictionary:
	if not event is Dictionary:
		return _failure("invalid_request", "頼みごとの指定が不正です。")
	var id: Variant = event.get("id")
	if not id is String or id.is_empty():
		return _failure("invalid_id", "頼みごとのidが不正です。")
	var needs := _entries(event.get("needs"), known_items, "invalid_needs", false)
	if not needs["ok"]:
		return needs
	if not event.get("reward") is Dictionary:
		return _failure("invalid_reward", "頼みごとの報酬が不正です。")
	var reward: Dictionary = event["reward"]
	var items := {"ok": true, "entries": []}
	if reward.has("items"):
		items = _entries(reward["items"], known_items, "invalid_reward_items", true)
		if not items["ok"]:
			return items
	# 所持金は省略を0とします。JSONの小数表記は整数なら受け、範囲外と小数は拒否します。
	var gold: Variant = reward.get("gold", 0)
	if not _whole(gold) or gold < 0 or gold > Inventory.MAX_GOLD:
		return _failure("invalid_gold", "報酬の所持金は0以上の整数で、上限以下にしてください。")
	if items["entries"].is_empty() and int(gold) == 0:
		return _failure("empty_reward", "報酬が空です。道具かお金を入れてください。")
	return {"ok": true, "needs": needs["entries"], "items": items["entries"], "gold": int(gold)}


# {
#   責務: [progress: 必要な道具ごとに、持っている数と必要な数を並べます。文書は変更しません]
#   処理: [
#     1: 所持品文書を検証し、不正なら空の並びを返します
#     2: 必要な道具ごとに、所持数（無ければ0）と必要数を並べます
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     needs: 検査済みの必要な道具の並び（Array）
#   ]
#   戻り値: [result: {item_id, have, need}の並び（Array）]
# }
static func progress(document: Dictionary, needs: Array) -> Array:
	var checked := Inventory.validate(document)
	if not checked["ok"]:
		return []
	var counts: Dictionary = checked["document"]["items"]
	var rows: Array = []
	for need: Dictionary in needs:
		rows.append({"item_id": need["item_id"], "have": counts.get(need["item_id"], 0), "need": need["quantity"]})
	return rows


# {
#   責務: [satisfied: 必要な道具が全部足りているかを返します。文書は変更しません]
#   処理: [
#     1: progressで行を求め、行が無ければ足りないとします
#     2: 1行でも持っている数が必要数に届かなければ足りないとします
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     needs: 検査済みの必要な道具の並び（Array）
#   ]
#   戻り値: [result: 全部足りていればtrue（bool）]
# }
static func satisfied(document: Dictionary, needs: Array) -> bool:
	var rows := progress(document, needs)
	if rows.is_empty():
		return false
	for row: Dictionary in rows:
		if row["have"] < row["need"]:
			return false
	return true


# {
#   責務: [complete: 頼みごとを終えた後の所持品文書を、入力を変えずに作ります。道具の減少、報酬、取得済みの記録を1つの文書にします]
#   処理: [
#     1: claim_keyが空でなく、文書が正しく、requestが検査済みの形（needs・items・gold）であることを確認します
#     2: claimed_eventsに既にclaim_keyがあれば、already_claimedで拒否します
#     3: 必要な道具を順に減らします。1件でも不足なら、全体を失敗にします
#     4: 報酬の道具を順に入れます。1件でも上限を超えたら、全体を失敗にします
#     5: 所持金が1以上なら上限までを加えます。増えた額を求めます
#     6: recordが真ならclaimed_eventsにclaim_keyを記録し、写しを返します。途中の計算は写しで行うため、失敗時は入力も保存先も変わりません
#   ]
#   引数: [
#     document: 所持品文書（Dictionary）
#     request: parseの成功結果（needs・items・goldを持つDictionary）
#     claim_key: 取得済みを記録するキー。「マップID/イベントID」（String）
#     record: 取得済みの確認と記録をするか。何度でも動く仕掛けはfalseにし、claim_keyを使いません（bool）
#   ]
#   戻り値: [result: 成功時はok・document・gained（{item_id, amount}の並び）・gold_gained（int）、失敗時はokとerrorとmessage（Dictionary）]
# }
static func complete(document: Dictionary, request: Dictionary, claim_key: String, record: bool = true) -> Dictionary:
	if record and claim_key.is_empty():
		return _failure("invalid_claim_key", "取得済みの記録キーが空です。")
	if not request.get("needs") is Array or not request.get("items") is Array or not request.has("gold"):
		return _failure("invalid_request", "頼みごとの形が不正です。")
	var checked := Inventory.validate(document)
	if not checked["ok"]:
		return checked
	var working: Dictionary = checked["document"]
	var claimed: Dictionary = working.get("claimed_events", {})
	if record and claimed.has(claim_key):
		return _failure("already_claimed", "この頼みごとは既に済んでいます。")
	# 途中の結果は写しに積み、1件でも拒否されたら写しを捨てます。
	for need: Dictionary in request["needs"]:
		var consumed := Inventory.consume(working, need["item_id"], need["quantity"])
		if not consumed["ok"]:
			return consumed
		working = consumed["document"]
	var gained: Array = []
	for reward: Dictionary in request["items"]:
		var added := Inventory.gain(working, reward["item_id"], reward["quantity"])
		if not added["ok"]:
			return added
		working = added["document"]
		gained.append({"item_id": reward["item_id"], "amount": reward["quantity"]})
	var before := Inventory.gold_of(working)
	var gold := int(request["gold"])
	# 0円の加算は契約で拒否されるため、1円以上の時だけ呼びます。
	if gold > 0:
		var with_gold := Inventory.add_gold(working, gold)
		if not with_gold["ok"]:
			return with_gold
		working = with_gold["document"]
	if record:
		var next_claimed: Dictionary = working.get("claimed_events", {})
		next_claimed[claim_key] = true
		working["claimed_events"] = next_claimed
	return {"ok": true, "document": working, "gained": gained, "gold_gained": Inventory.gold_of(working) - before}


# {
#   責務: [_entries: 道具の並びを検査し、{item_id, quantity}の並びにします]
#   処理: [
#     1: 値がArrayであることを確認します。空が許されない時は空も拒否します
#     2: 各要素がDictionaryで、item_idが既知の道具、quantityが1以上99以下の整数であることを確認します
#     3: 同じ道具が2回出たら拒否します
#   ]
#   引数: [
#     value: 検査する値（Variant）
#     known_items: 既知の道具IDをキーに持つ辞書（Dictionary）
#     invalid_error: 形が不正な時のエラー識別子（String）
#     allow_empty: 空の並びを許すならtrue（bool）
#   ]
#   戻り値: [result: 成功時はokとentries、失敗時はokとerrorとmessage（Dictionary）]
# }
static func _entries(value: Variant, known_items: Dictionary, invalid_error: String, allow_empty: bool) -> Dictionary:
	if not value is Array or (value.is_empty() and not allow_empty):
		return _failure(invalid_error, "道具の一覧が不正です。")
	var seen := {}
	var entries: Array = []
	for entry: Variant in value:
		if not entry is Dictionary:
			return _failure(invalid_error, "道具の指定が不正です。")
		var item_id: Variant = entry.get("item_id")
		if not item_id is String or item_id.is_empty() or not known_items.has(item_id):
			return _failure("invalid_item_id", "道具IDが不正です: " + str(item_id))
		if seen.has(item_id):
			return _failure("duplicate_item", "同じ道具が2回書かれています: " + item_id)
		var quantity: Variant = entry.get("quantity")
		if not _whole(quantity) or quantity < 1 or quantity > MAX_QUANTITY:
			return _failure("invalid_quantity", "個数は1以上99以下の整数にしてください。")
		seen[item_id] = true
		entries.append({"item_id": item_id, "quantity": int(quantity)})
	return {"ok": true, "entries": entries}


# {
#   責務: [_whole: 値が整数値（intか、有限で小数部の無いfloat）かを調べます。boolと文字列は拒否します]
#   処理: [1: intなら真、有限のfloatで小数部が0なら真を返します。それ以外は偽です]
#   引数: [value: 調べる値（Variant）]
#   戻り値: [result: 整数値ならtrue（bool）]
# }
static func _whole(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and value == floorf(value)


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
