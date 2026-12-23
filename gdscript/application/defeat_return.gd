# {
#   責務: [defeat_return: 全滅の後に戻る復活地点を選んで検査し、移動先のマップと位置を返します。画面には触りません。]
#   フィールド: []
# }
extends RefCounted
## 全滅の後に戻る復活地点を選んで検査し、移動先のマップと位置を返します。画面には触りません。

const ReviveContract = preload("res://engine/revive_point_contract.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")


# {
#   責務: [resolve: 保存された復活地点を検査し、使えなければ初期の教会を検査して、移動先を返します]
#   処理: [
#     1: persistenceが無い、またはセーブが未作成（not_found）なら保存値が無いものとして初期の教会へ進みます
#     2: セーブを読めた場合は保存値のrevive_pointを検査し、使えればその地点を選びます
#     3: セーブが壊れて読めない（not_found以外の失敗）場合は、復活地点を決めずに失敗を返します
#     4: 保存値が使えない時は、SaveContract.DEFAULT_STATE["revive_point"]を同じ検査に通して選びます
#     5: 両方使えない時は失敗を返し、移動先は作りません
#   ]
#   引数: [
#     persistence: 保存データを読むサービス（RefCounted。無い時はnull）
#     repository: マップ定義を読むデータ取得先（RefCounted）
#     blocks: ブロック定義（Dictionary）
#   ]
#   戻り値: [result: 成功なら{ok:true, world:マップ定義, entry:{x,y,direction:"front"}, name:地点名}、失敗なら{ok:false, message:利用者向けの理由}（Dictionary）]
# }
static func resolve(persistence: RefCounted, repository: RefCounted, blocks: Dictionary) -> Dictionary:
	var saved: Variant = null
	if persistence != null:
		var loaded: Dictionary = persistence.load_position()
		if loaded["ok"]:
			saved = loaded["value"].get("revive_point")
		elif loaded["error"] != "not_found":
			# 壊れたセーブから作り直すと、別の場所へ飛ばすことになるため、移動せずに理由を返します。
			return {"ok": false, "message": "復活地点を読めませんでした: " + str(loaded["message"])}
	if saved != null:
		var from_save: Dictionary = _check(saved, repository, blocks)
		if from_save["ok"]:
			return _entry(from_save)
	var fallback: Dictionary = _check(SaveContract.DEFAULT_STATE["revive_point"], repository, blocks)
	if fallback["ok"]:
		return _entry(fallback)
	return {"ok": false, "message": "復活地点を使えません: " + str(fallback["message"])}


# {
#   責務: [_check: 復活地点の形・マップ・立てる座標を、教会の登録と同じ規則で検査します]
#   処理: [
#     1: 地点の形と値（map_id・name・x・y）を検査します
#     2: 地点のマップ定義を読み、無ければ失敗を返します
#     3: 座標が立てる場所か検査します
#   ]
#   引数: [
#     point: 検査する地点（Variant）
#     repository: マップ定義を読むデータ取得先（RefCounted）
#     blocks: ブロック定義（Dictionary）
#   ]
#   戻り値: [result: 成功なら{ok:true, point:検査済みの地点, world:マップ定義}、失敗なら{ok:false, message:理由}（Dictionary）]
# }
static func _check(point: Variant, repository: RefCounted, blocks: Dictionary) -> Dictionary:
	var valid: Dictionary = ReviveContract.validate_point(point)
	if not valid["ok"]:
		return valid
	var checked: Dictionary = valid["point"]
	var world: Dictionary = repository.load_map(checked["map_id"])
	if world.is_empty():
		return {"ok": false, "message": repository.last_error}
	valid = ReviveContract.validate_location(checked, world, blocks)
	if not valid["ok"]:
		return valid
	return {"ok": true, "point": checked, "world": world}


# {
#   責務: [_entry: 検査済みの地点から、移動先のマップ・入口・名前の結果を作ります]
#   処理: [1: 検査済みの地点の座標を、正面向きの入口にして結果へまとめます]
#   引数: [checked: _checkが成功した結果（Dictionary）]
#   戻り値: [result: {ok:true, world, entry, name}（Dictionary）]
# }
static func _entry(checked: Dictionary) -> Dictionary:
	var point: Dictionary = checked["point"]
	return {
		"ok": true,
		"world": checked["world"],
		"entry": {"x": int(point["x"]), "y": int(point["y"]), "direction": "front"},
		"name": str(point["name"]),
	}
