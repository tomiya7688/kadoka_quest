# {
#   責務: [name_edit: 個体の名前を読み、検査してmonster.jsonへ保存します。名前以外の項目とai.jsonには触れません]
#   フィールド: [persistence: 個体を読み書きするfield_persistence（RefCounted）]
# }
# 設計書: docs/GDScript個体名変更設計.md
extends RefCounted

const Contract = preload("res://engine/name_edit_contract.gd")
const NO_SAVE_REASON := "まだ冒険を保存していないため、名前を変えられません。"
var persistence: RefCounted


# {
#   責務: [_init: 個体の保存窓口を保持します]
#   処理: [1: field_persistenceを保持します]
#   引数: [target_persistence: field_persistence（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(target_persistence: RefCounted) -> void:
	persistence = target_persistence


# {
#   責務: [options: 1体の今の名前と、保存をやり直す時のダイジェストを作ります。何も書きません]
#   処理: [
#     1: 所有一覧を読み、セーブが無い場合と読めない個体がある場合は理由を返します
#     2: 対象の個体をダイジェストつきで読み、今の名前と最大文字数を返します
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・monster_id・name・digest・max_length、失敗時はok・message（Dictionary）]
# }
func options(monster_id: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	return {
		"ok": true,
		"monster_id": monster_id,
		"name": str(loaded["monster"].get("name", "")),
		"digest": loaded["digest"],
		"max_length": Contract.MAX_LENGTH,
	}


# {
#   責務: [rename: 1体の名前を検査して保存します。変わらない時は書かずに成功を返します]
#   処理: [
#     1: 入力を検査し、前後の空白を除いた名前を作ります
#     2: 個体を読み、名前を決めた時から変わっていないことを確かめます
#     3: monster.jsonの名前だけを保存します
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     expected_digest: optionsで読んだ個体のダイジェスト（String）
#     text: 入力された名前（String）
#   ]
#   戻り値: [result: 成功時はok・name・saved・message、失敗時はok・message（Dictionary）]
# }
func rename(monster_id: String, expected_digest: String, text: String) -> Dictionary:
	var valid: Dictionary = Contract.validate(text)
	if not valid["ok"]:
		return valid
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	if loaded["digest"] != expected_digest:
		return {"ok": false, "message": "個体が外部で変更されたため名前を変えません。開き直してください。"}
	var name := str(valid["name"])
	if str(loaded["monster"].get("name", "")) == name:
		return {"ok": true, "name": name, "saved": false, "message": "名前はそのままです。"}
	var saved: Dictionary = persistence.save_monster_name(monster_id, expected_digest, name)
	if not saved["ok"]:
		return {"ok": false, "message": "名前を保存できませんでした: " + str(saved.get("message", ""))}
	return {"ok": true, "name": name, "saved": true, "message": "%s に名前を変えました。" % name}


# {
#   責務: [_load: 名前を変える個体を、所有一覧の検査とダイジェストつきで読みます]
#   処理: [
#     1: 所有一覧を読み、セーブが無い場合と読めない個体がある場合は断ります
#     2: 対象の個体が一覧にあることを確かめ、ダイジェストつきで読み直します
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・monster・digest、失敗時はok・message（Dictionary）]
# }
func _load(monster_id: String) -> Dictionary:
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		if roster.get("error") == "not_found":
			return {"ok": false, "message": NO_SAVE_REASON}
		return {"ok": false, "message": "仲間を読めません: " + str(roster.get("message", ""))}
	if not roster["skipped"].is_empty():
		return {"ok": false, "message": "読めない仲間がいるため名前を変えられません: " + str(roster["skipped"][0])}
	if not roster["records"].has(monster_id):
		return {"ok": false, "message": "仲間が見つかりません: " + monster_id}
	var read: Dictionary = persistence.read_monster(monster_id)
	if not read["ok"]:
		return {"ok": false, "message": "仲間を読めません: " + str(read.get("message", ""))}
	return {"ok": true, "monster": read["value"], "digest": read["digest"]}
