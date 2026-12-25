# {
#   責務: [pending_resources: セーブへ書けていない味方の現在HP・MPの更新を、書けるまで持ちます]
#   フィールド: [
#     _updates: 個体idから{hp, mp}またはnull（保存値の削除）への辞書。残りが無ければ空（Dictionary）
#   ]
# }
extends RefCounted

const SaveContract = preload("res://engine/field_save_contract.gd")

var _updates: Dictionary = {}


# {
#   責務: [add: 更新を残りへ加えます]
#   処理: [1: 同じ個体の前の更新は、後の更新で置き換えます]
#   引数: [updates: 個体idから{hp, mp}またはnullへの辞書（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func add(updates: Dictionary) -> void:
	_updates.merge(updates, true)


# {
#   責務: [flush: 残っている更新を1回だけ書きます]
#   処理: [
#     1: 残りが無ければ、何も書かずに成功を返します
#     2: 書けたら残りを消します。セーブが未作成（not_found）は保存対象がないので、残りを捨てます
#     3: それ以外の失敗は残りを持ったまま、理由を返します
#   ]
#   引数: [persistence: フィールドの保存サービス（RefCounted）]
#   戻り値: [result: 成功はok。失敗はok=falseとmessage、セーブ未作成はerrorがnot_found（Dictionary）]
# }
func flush(persistence: RefCounted) -> Dictionary:
	if _updates.is_empty():
		return {"ok": true}
	var result: Dictionary = persistence.save_party_resources(_updates.duplicate(true))
	if result["ok"] or result.get("error") == "not_found":
		_updates.clear()
	else:
		result["message"] = str(result.get("message", "HP・MPを保存できませんでした。"))
	return result


# {
#   責務: [overlay: 保存値へ未保存の更新を重ねた値を返します]
#   処理: [1: セーブ契約の反映と同じ規則で重ね、削除の更新は保存値の無い状態にします。元の辞書は変えません]
#   引数: [saved: 個体idから{hp, mp}への保存値の辞書（Dictionary）]
#   戻り値: [result: 重ねた後の個体idから{hp, mp}への辞書（Dictionary）]
# }
func overlay(saved: Dictionary) -> Dictionary:
	return SaveContract.apply_resources({SaveContract.RESOURCES_KEY: saved}, _updates)[SaveContract.RESOURCES_KEY]


# {
#   責務: [is_empty: 未保存の更新が無いかを返します]
#   処理: [1: 残りの辞書が空かを調べます]
#   引数: []
#   戻り値: [result: 残りが無ければtrue（bool）]
# }
func is_empty() -> bool:
	return _updates.is_empty()


# {
#   責務: [clear: 残りを全て捨てます]
#   処理: [1: 残りの辞書を空にします]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func clear() -> void:
	_updates.clear()
