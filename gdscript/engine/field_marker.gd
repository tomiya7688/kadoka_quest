# {
#   責務: [field_marker: マップのイベントから、描く目印の位置と絵の名前を決める純粋な計算です。ファイルもNodeも使いません]
#   フィールド: []
# }
# 設計書: docs/GDScript地図の目印設計.md
extends RefCounted

const PlaceUseContract = preload("res://engine/place_use_contract.gd")


# {
#   責務: [markers: マップのイベントを順に調べ、目印を描く位置と絵の名前の一覧を作ります]
#   処理: [
#     1: eventsが配列でなければ空の一覧を返します
#     2: 各イベントについて、Dictionaryでx・yが整数値（1.0のような小数部の無い数を含む）のものだけを使います。1.5のような小数や文字列などは飛ばします
#     3: 取得済みか調べ、絵の名前を決めます。決まらないイベントは飛ばします
#     4: 位置と絵の名前を一覧に加えます
#   ]
#   引数: [
#     world: 読込済みのマップ定義（Dictionary）
#     sprite_names: 使える絵の名前をキーに持つ辞書。値は使いません（Dictionary）
#     claimed: 取得済みの記録（「マップID/イベントID」をキーに持つ辞書）（Dictionary）
#   ]
#   戻り値: [result: {x: x座標（int）, y: y座標（int）, sprite: 絵の名前（String）}の配列（Array）]
# }
static func markers(world: Dictionary, sprite_names: Dictionary, claimed: Dictionary) -> Array:
	var result: Array = []
	var events: Variant = world.get("events", [])
	if not events is Array:
		return result
	var width := _size_of(world.get("width"))
	var height := _size_of(world.get("height"))
	for event: Variant in events:
		if not event is Dictionary or not _is_whole(event.get("x")) or not _is_whole(event.get("y")):
			continue
		var x := int(event["x"])
		var y := int(event["y"])
		var sprite := sprite_for(event, x, y, width, height, sprite_names)
		if sprite.is_empty():
			continue
		# 取得済みの絵がある時だけ、空の絵に変えます。
		if _claimed(world, event, claimed) and sprite_names.has(sprite + "_used"):
			sprite += "_used"
		result.append({"x": x, "y": y, "sprite": sprite})
	return result


# {
#   責務: [sprite_for: 1つのイベントに使う絵の名前を、markerの指定と種類から決めます]
#   処理: [
#     1: markerがnoneなら空を返します
#     2: markerの名前の絵があれば、その名前を返します
#     3: 種類から絵の名前を決めます。requestは既定でpersonにします。出口の矢印は位置から向きを決めます
#     4: 決めた絵が無ければ空を返します
#   ]
#   引数: [
#     event: マップのイベント（Dictionary）
#     x: x座標（int）
#     y: y座標（int）
#     width: マップの幅（int）
#     height: マップの高さ（int）
#     sprite_names: 使える絵の名前をキーに持つ辞書（Dictionary）
#   ]
#   戻り値: [result: 絵の名前。目印を出さない時は空文字（String）]
# }
static func sprite_for(event: Dictionary, x: int, y: int, width: int, height: int, sprite_names: Dictionary) -> String:
	var marker: Variant = event.get("marker")
	if marker is String:
		if marker == "none":
			return ""
		if sprite_names.has(marker):
			return marker
	var kind: Variant = event.get("type")
	var by_kind := ""
	match kind:
		"message":
			by_kind = "sign"
		"inn", "shop", "church":
			by_kind = str(kind)
		# 頼みごとの人は、markerを省いた時も人の絵にします。
		"request":
			by_kind = "person"
		"password_spring":
			by_kind = "spring"
		"open_manager":
			by_kind = "ledger"
		"transition":
			by_kind = _exit_sprite(x, y, width, height)
		_:
			by_kind = "unknown"
	return by_kind if sprite_names.has(by_kind) else ""


# {
#   責務: [_exit_sprite: 出口の矢印を、マップの端のどの向きにあるかで決めます]
#   処理: [
#     1: 左の端なら左、右の端なら右、上の端なら上、下の端なら下を返します
#     2: 角は左右を先に調べるため、左右の矢印になります
#     3: 端でなければ上の矢印を返します
#   ]
#   引数: [
#     x: x座標（int）
#     y: y座標（int）
#     width: マップの幅（int）
#     height: マップの高さ（int）
#   ]
#   戻り値: [result: 出口の絵の名前（String）]
# }
static func _exit_sprite(x: int, y: int, width: int, height: int) -> String:
	if x == 0:
		return "exit_left"
	if x == width - 1:
		return "exit_right"
	if y == 0:
		return "exit_up"
	if y == height - 1:
		return "exit_down"
	return "exit_up"


# {
#   責務: [_claimed: イベントが一度きりで取得済みかを、取得済みの記録から調べます]
#   処理: [
#     1: マップIDかイベントIDが空なら未取得として返します
#     2: typeがrequestなら、「マップID/イベントID」が取得済みの記録にあるかだけで決めて返します
#     3: typeがuse_requirementなら、effect.onceがtrueで記録にある時だけ取得済みと返します
#     4: 入手の定義を選びます。typeがgive_itemの単独イベントは自身、それ以外はthenを使います（thenのtypeがgive_itemの時だけ）
#     5: 入手の定義がgive_itemでonceがtrueで、「マップID/イベントID」が記録にあれば取得済みと返します
#   ]
#   引数: [
#     world: 読込済みのマップ定義（Dictionary）
#     event: マップのイベント（Dictionary）
#     claimed: 取得済みの記録（Dictionary）
#   ]
#   戻り値: [result: 取得済みならtrue（bool）]
# }
static func _claimed(world: Dictionary, event: Dictionary, claimed: Dictionary) -> bool:
	var map_id := str(world.get("id", ""))
	var event_id := str(event.get("id", ""))
	if map_id.is_empty() or event_id.is_empty():
		return false
	# 頼みごとは、渡した後に書かれる取得済みの記録だけで終わりを判定します。
	if event.get("type") == "request":
		return claimed.has("%s/%s" % [map_id, event_id])
	if event.get("type") == PlaceUseContract.TYPE:
		return PlaceUseContract.is_once(event) and claimed.has("%s/%s" % [map_id, event_id])
	# 単独のgive_itemは自身が入手の定義です。それ以外はthenを入手の定義として見ます。
	var grant: Variant = event if event.get("type") == "give_item" else event.get("then")
	if not grant is Dictionary or grant.get("type") != "give_item" or grant.get("once") != true:
		return false
	return claimed.has("%s/%s" % [map_id, event_id])


# {
#   責務: [_is_whole: 値が整数値（intか、有限で小数部の無いfloat）かを調べます。JSONの1.0は整数として扱います]
#   処理: [1: intならtrue、有限のfloatで小数部が0ならtrueを返します。1.5などの小数はfalseです]
#   引数: [value: 調べる値（Variant）]
#   戻り値: [result: 整数値ならtrue（bool）]
# }
static func _is_whole(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and value == floorf(value)


# {
#   責務: [_is_number: 値が有限の数（整数または小数）かを調べます]
#   処理: [1: int、または有限のfloatならtrueを返します]
#   引数: [value: 調べる値（Variant）]
#   戻り値: [result: 有限の数ならtrue（bool）]
# }
static func _is_number(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value)


# {
#   責務: [_size_of: マップの幅・高さの値を整数にします。数でなければ0を返します]
#   処理: [1: 有限の数なら整数にして返し、それ以外は0を返します]
#   引数: [value: マップの幅または高さ（Variant）]
#   戻り値: [result: 整数の寸法（int）]
# }
static func _size_of(value: Variant) -> int:
	return int(value) if _is_number(value) else 0
