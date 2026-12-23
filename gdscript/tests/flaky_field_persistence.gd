# {
#   責務: [flaky_field_persistence: 検査専用の保存サービスです。指定した回数だけ保存を失敗させ、呼出しを記録し、書く直前に個体を外部変更できます]
#   フィールド: [
#     fail_resources: HP・MPの保存を失敗させる残り回数（int）
#     fail_monsters: 個体idから、保存を失敗させる残り回数への辞書（Dictionary）
#     touch_path: 次の個体の保存の直前に書き換えるmonster.jsonのパス。空なら何もしません（String）
#     calls: 保存の呼出しの記録（Array）
#   ]
# }
extends "res://application/field_persistence.gd"

var fail_resources := 0
var fail_monsters: Dictionary = {}
var touch_path := ""
var calls: Array = []


# {
#   責務: [save_party_resources: 失敗回数が残っていれば失敗を返し、無ければ本来の保存を行います]
#   処理: [1: 呼出しを記録し、残り回数を減らして失敗するか、基底の保存を呼びます]
#   引数: [updates: 個体idから{hp, mp}またはnullへの辞書（Dictionary）]
#   戻り値: [result: 保存結果（Dictionary）]
# }
func save_party_resources(updates: Dictionary) -> Dictionary:
	calls.append("resources")
	if fail_resources > 0:
		fail_resources -= 1
		return {"ok": false, "message": "検査用のHP保存失敗"}
	return super(updates)


# {
#   責務: [save_monster_progress: 指定の個体を失敗させるか外部変更してから、本来の保存を行います]
#   処理: [1: 呼出しを記録し、touch_pathがあれば名前を外部変更し、残り回数があれば失敗を返します]
#   引数: [
#     id: 個体ID（String）
#     digest: 読んだ時のダイジェスト（String）
#     level: 書いた後のレベル（int）
#     experience: 書いた後の経験値（int）
#   ]
#   戻り値: [result: 保存結果（Dictionary）]
# }
func save_monster_progress(id: String, digest: String, level: int, experience: int) -> Dictionary:
	calls.append(id)
	if not touch_path.is_empty() and touch_path.get_base_dir().get_file() == id:
		var text := FileAccess.get_file_as_string(touch_path).replace("個体" + id, "外部変更")
		var file := FileAccess.open(touch_path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		touch_path = ""
	if int(fail_monsters.get(id, 0)) > 0:
		fail_monsters[id] -= 1
		return {"ok": false, "message": "検査用の個体保存失敗"}
	return super(id, digest, level, experience)
