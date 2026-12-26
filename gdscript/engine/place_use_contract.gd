# {
#   責務: [place_use_contract: 場所で使う道具と特技の仕掛け（type: use_requirement）の定義を検査し、範囲と一致を判定します。ファイルは読み書きしません]
#   フィールド: []
# }
# 設計書: docs/GDScript場所で使う道具と特技設計.md
extends RefCounted

const TYPE := "use_requirement"
const KIND_ITEM := "item"
const KIND_SKILL := "skill"
const MAX_QUANTITY := 99
const DEFAULT_LOOK_TEXT := "何かに使えそうな場所だ。"
const DEFAULT_RESULT_TEXT := "仕掛けが動いた。"


# {
#   責務: [parse: 仕掛けの定義を検査し、省略値を補った形で返します。不正なら理由を返します]
#   処理: [
#     1: eventがDictionaryで、typeがuse_requirement、x・yが整数であることを確認します
#     2: radiusは省略時0で、0以上の整数であることを確認します
#     3: requiredはkindがitemかskill、idが空でない文字列であることを確認します
#     4: consumeは省略時falseです。boolであること、skillには書かれていないことを確認します
#     5: effectは省略時messageです。gain_itemは既知の道具と1〜99の個数（省略は1）、onceはbool（省略はfalse）を確認します
#     6: 結果の文はeffect.status、無ければtext、どちらも空なら既定の文にします
#   ]
#   引数: [
#     event: マップのイベント（Variant。JSONの値）
#     known_items: 既知の道具IDをキーに持つ辞書（Dictionary）
#   ]
#   戻り値: [result: 成功時はok・x・y・radius・required_kind・required_id・consume・item（message時は空文字）・quantity・once・message、失敗時はokとmessage（Dictionary）]
# }
static func parse(event: Variant, known_items: Dictionary) -> Dictionary:
	if not event is Dictionary or event.get("type") != TYPE:
		return _failure("仕掛けの指定が不正です。")
	if not _whole(event.get("x")) or not _whole(event.get("y")):
		return _failure("仕掛けの位置が不正です。")
	var radius: Variant = event.get("radius", 0)
	if not _whole(radius) or radius < 0:
		return _failure("radiusは0以上の整数にしてください。")
	var required: Variant = event.get("required")
	if not required is Dictionary:
		return _failure("requiredがありません。")
	var kind: Variant = required.get("kind")
	if not kind is String or kind not in [KIND_ITEM, KIND_SKILL]:
		return _failure("required.kindはitemかskillにしてください。")
	var required_id: Variant = required.get("id")
	if not required_id is String or required_id.is_empty():
		return _failure("required.idが不正です。")
	var consume: Variant = event.get("consume", false)
	if not consume is bool:
		return _failure("consumeはtrueかfalseにしてください。")
	if kind == KIND_SKILL and event.has("consume"):
		return _failure("特技の仕掛けにconsumeは書けません。")
	var effect: Variant = event.get("effect", {})
	if not effect is Dictionary:
		return _failure("effectが不正です。")
	var effect_kind: Variant = effect.get("kind", "message")
	if not effect_kind is String or effect_kind not in ["message", "gain_item"]:
		return _failure("effect.kindはmessageかgain_itemにしてください。")
	var once: Variant = effect.get("once", false)
	if not once is bool:
		return _failure("effect.onceはtrueかfalseにしてください。")
	var item := ""
	var quantity := 1
	if effect_kind == "gain_item":
		var item_id: Variant = effect.get("item")
		if not item_id is String or not known_items.has(item_id):
			return _failure("effect.itemの道具IDが不正です: " + str(item_id))
		var count: Variant = effect.get("quantity", 1)
		if not _whole(count) or count < 1 or count > MAX_QUANTITY:
			return _failure("effect.quantityは1以上99以下の整数にしてください。")
		item = item_id
		quantity = int(count)
	var message := str(effect.get("status", ""))
	if message.is_empty():
		message = str(event.get("text", ""))
	return {
		"ok": true,
		"x": int(event["x"]),
		"y": int(event["y"]),
		"radius": int(radius),
		"required_kind": kind,
		"required_id": required_id,
		"consume": consume,
		"item": item,
		"quantity": quantity,
		"once": once,
		"message": DEFAULT_RESULT_TEXT if message.is_empty() else message,
	}


# {
#   責務: [is_once: 仕掛けが一度きりかを返します。取得済みの表示と、終わった仕掛けを飛ばす判定に使います]
#   処理: [1: effectがDictionaryで、onceがtrueの時だけ真を返します]
#   引数: [event: マップのイベント（Dictionary）]
#   戻り値: [result: 一度きりならtrue（bool）]
# }
static func is_once(event: Dictionary) -> bool:
	var effect: Variant = event.get("effect")
	return effect is Dictionary and effect.get("once") is bool and effect.get("once") == true


# {
#   責務: [in_range: 主人公の位置が仕掛けの範囲内かを返します]
#   処理: [
#     1: イベントの位置が整数でなければ範囲外にします
#     2: radiusが0以上の整数でなければ0とみなします（不正な定義の理由を、仕掛けのマスで出せるようにするためです）
#     3: 縦横の距離の合計がradius以下なら範囲内です
#   ]
#   引数: [
#     event: マップのイベント（Dictionary）
#     x: 主人公のx座標（int）
#     y: 主人公のy座標（int）
#   ]
#   戻り値: [result: 範囲内ならtrue（bool）]
# }
static func in_range(event: Dictionary, x: int, y: int) -> bool:
	if not _whole(event.get("x")) or not _whole(event.get("y")):
		return false
	var radius: Variant = event.get("radius", 0)
	var reach := int(radius) if _whole(radius) and radius >= 0 else 0
	return absi(int(event["x"]) - x) + absi(int(event["y"]) - y) <= reach


# {
#   責務: [candidates: 範囲内で必要なものが一致する仕掛けを、イベントの並び順で返します。終わった一度きりの仕掛けは飛ばします]
#   処理: [
#     1: eventsが配列でなければ空を返します
#     2: use_requirementで、required.kindとidが一致し、範囲内のものを選びます
#     3: 一度きりで「マップID/イベントID」が記録にあるものは飛ばします
#   ]
#   引数: [
#     world: 読込済みのマップ定義（Dictionary）
#     x: 主人公のx座標（int）
#     y: 主人公のy座標（int）
#     kind: itemかskill（String）
#     id: 使う道具か特技のID（String）
#     claimed: 取得済みの記録（Dictionary）
#   ]
#   戻り値: [result: 一致したイベントの配列（Array）]
# }
static func candidates(world: Dictionary, x: int, y: int, kind: String, id: String, claimed: Dictionary) -> Array:
	var found: Array = []
	var events: Variant = world.get("events", [])
	if not events is Array:
		return found
	for event: Variant in events:
		if not event is Dictionary or event.get("type") != TYPE:
			continue
		var required: Variant = event.get("required")
		if not required is Dictionary or str(required.get("kind")) != kind or str(required.get("id")) != id:
			continue
		if not in_range(event, x, y):
			continue
		if is_once(event) and claimed.has(claim_key(world, event)):
			continue
		found.append(event)
	return found


# {
#   責務: [claim_key: 一度きりの仕掛けの記録キー「マップID/イベントID」を作ります]
#   処理: [1: どちらかが空なら空文字、両方あれば斜線でつなぎます]
#   引数: [
#     world: 読込済みのマップ定義（Dictionary）
#     event: マップのイベント（Dictionary）
#   ]
#   戻り値: [result: 記録キー。作れなければ空文字（String）]
# }
static func claim_key(world: Dictionary, event: Dictionary) -> String:
	var map_id := str(world.get("id", ""))
	var event_id := str(event.get("id", ""))
	if map_id.is_empty() or event_id.is_empty():
		return ""
	return "%s/%s" % [map_id, event_id]


# {
#   責務: [look_text: 仕掛けを調べた時の文を返します]
#   処理: [
#     1: 終わった一度きりの仕掛けはclaimed_textを返します。無ければ手がかりの文にします
#     2: それ以外はlook_textを返します。無ければ既定の文にします
#   ]
#   引数: [
#     event: マップのイベント（Dictionary）
#     finished: 一度きりの仕掛けが終わっているか（bool）
#   ]
#   戻り値: [result: 表示する文（String）]
# }
static func look_text(event: Dictionary, finished: bool) -> String:
	if finished:
		var done := str(event.get("claimed_text", ""))
		if not done.is_empty():
			return done
	var text := str(event.get("look_text", ""))
	return DEFAULT_LOOK_TEXT if text.is_empty() else text


# {
#   責務: [_whole: 値が整数値（intか、有限で小数部の無いfloat）かを調べます]
#   処理: [1: intなら真、有限のfloatで小数部が0なら真を返します]
#   引数: [value: 調べる値（Variant）]
#   戻り値: [result: 整数値ならtrue（bool）]
# }
static func _whole(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and value == floorf(value)


# {
#   責務: [_failure: 理由付きの失敗結果を作ります]
#   処理: [1: okがfalseの辞書にします]
#   引数: [message: 表示文（String）]
#   戻り値: [result: okがfalseの結果（Dictionary）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
