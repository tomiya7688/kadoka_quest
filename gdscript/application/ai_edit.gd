# {
#   責務: [ai_edit: 個体のAIの行動指針を切り替え、AIを初期状態へ戻します。書くのはai.jsonだけで、名前やLvには触れません]
#   フィールド: [
#     persistence: 個体のAIを読み書きし、種族のAI傾向も一覧から渡すfield_persistence（RefCounted）
#   ]
# }
# 設計書: docs/GDScript個体AI変更設計.md
extends RefCounted

const Contract = preload("res://engine/ai_edit_contract.gd")
const NO_SAVE_REASON := "まだ冒険を保存していないため、AIを変えられません。"
var persistence: RefCounted


# {
#   責務: [_init: AIの保存窓口を保持します]
#   処理: [1: field_persistenceを保持します]
#   引数: [target_persistence: field_persistence（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _init(target_persistence: RefCounted) -> void:
	persistence = target_persistence


# {
#   責務: [options: 1体のAIの設定と、保存をやり直す時のダイジェストを作ります。何も書きません]
#   処理: [
#     1: 所有一覧とAIの文書を読み、読めない個体があれば理由を返します
#     2: 種族のAI傾向と、いまの行動指針・戦闘回数・行動回数を返します
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・monster_id・name・digest・profile・ai_profile・tactic・tactic_label・battles・actions、失敗時はok・message（Dictionary）]
# }
func options(monster_id: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	var ai: Dictionary = loaded["ai"]
	var tactic := str(ai.get("tactic", "balanced"))
	return {
		"ok": true,
		"monster_id": monster_id,
		"name": loaded["name"],
		"digest": loaded["digest"],
		"profile": loaded["profile"],
		"ai_profile": str(ai.get("profile", "normal")),
		"tactic": tactic,
		"tactic_label": Contract.tactic_label(tactic),
		"battles": ai.get("battles", 0),
		"actions": ai.get("actions", 0),
	}


# {
#   責務: [cycle_tactic: 1体の行動指針を定義済みの次の指針へ切り替えて保存します]
#   処理: [
#     1: AIの文書を読み、選択肢を作った時から変わっていないことを確かめます
#     2: 次の行動指針を決め、ai.jsonだけを保存します
#     3: 保存できたら、変わった後の指針を結果に入れます
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     expected_digest: optionsで読んだAIのダイジェスト（String）
#   ]
#   戻り値: [result: 成功時はok・message・tactic・tactic_label・digest、失敗時はok・message（Dictionary）]
# }
func cycle_tactic(monster_id: String, expected_digest: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	if loaded["digest"] != expected_digest:
		return _failure("個体のAIが外部で変更されたため行動指針を変えません。開き直してください。")
	var next := Contract.next_tactic(loaded["ai"].get("tactic", "balanced"))
	var planned: Dictionary = Contract.plan_tactic(loaded["ai"], next)
	if not planned["ok"]:
		return _failure(str(planned["message"]))
	var saved: Dictionary = persistence.save_monster_ai(monster_id, expected_digest, planned["ai"])
	if not saved["ok"]:
		return _failure("行動指針を保存できませんでした: " + str(saved.get("message", "")))
	return {
		"ok": true,
		"message": "%s の行動指針を %s に変更しました。" % [loaded["name"], Contract.tactic_label(next)],
		"tactic": next,
		"tactic_label": Contract.tactic_label(next),
		"digest": _current_digest(monster_id),
	}


# {
#   責務: [reset_ai: 1体のAIを、種族のAI傾向に合わせた初期状態へ戻して保存します。行動指針は残します]
#   処理: [
#     1: AIの文書と種族のAI傾向を読み、選択肢を作った時から変わっていないことを確かめます
#     2: すでに初期状態と同じ内容なら、書かずにそのことを返します
#     3: そうでなければai.jsonだけを保存します
#   ]
#   引数: [
#     monster_id: 個体ID（String）
#     expected_digest: optionsで読んだAIのダイジェスト（String）
#   ]
#   戻り値: [result: 成功時はok・saved・message・digest、失敗時はok・message（Dictionary）]
# }
func reset_ai(monster_id: String, expected_digest: String) -> Dictionary:
	var loaded := _load(monster_id)
	if not loaded["ok"]:
		return loaded
	if loaded["digest"] != expected_digest:
		return _failure("個体のAIが外部で変更されたため初期化しません。開き直してください。")
	var planned: Dictionary = Contract.plan_reset(loaded["ai"], str(loaded["profile"]))
	if not planned["ok"]:
		return _failure(str(planned["message"]))
	if not planned["changed"]:
		return {
			"ok": true,
			"saved": false,
			"message": "%s のAIはすでに初期状態です。" % loaded["name"],
			"digest": loaded["digest"],
		}
	var saved: Dictionary = persistence.save_monster_ai(monster_id, expected_digest, planned["ai"])
	if not saved["ok"]:
		return _failure("AIを保存できませんでした: " + str(saved.get("message", "")))
	return {
		"ok": true,
		"saved": true,
		"message": "%s のAIだけ初期化しました。名前・Lv・＋・装備は維持されています。" % loaded["name"],
		"digest": _current_digest(monster_id),
	}


# {
#   責務: [_current_digest: 保存した後のAIのダイジェストを読み直して返します]
#   処理: [1: AIの文書を読み直し、読めた時だけダイジェストを返します]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: ダイジェスト。読めない時は空（String）]
# }
func _current_digest(monster_id: String) -> String:
	var reread: Dictionary = persistence.read_monster_ai(monster_id)
	return str(reread.get("digest", "")) if reread["ok"] else ""


# {
#   責務: [_load: 行動指針や初期化に必要な、個体の名前・種族のAI傾向・AIの文書を読みます]
#   処理: [
#     1: 所有一覧を読み、セーブが無い場合と読めない個体がある場合は断ります
#     2: 対象の個体を一覧から探し、種族の定義からAI傾向を読みます
#     3: AIの文書をダイジェストつきで読みます
#   ]
#   引数: [monster_id: 個体ID（String）]
#   戻り値: [result: 成功時はok・name・profile・ai・digest、失敗時はok・message（Dictionary）]
# }
func _load(monster_id: String) -> Dictionary:
	var roster: Dictionary = persistence.read_owned_roster()
	if not roster["ok"]:
		if roster.get("error") == "not_found":
			return _failure(NO_SAVE_REASON)
		return _failure("仲間を読めません: " + str(roster.get("message", "")))
	# 読めない個体があると一覧と食い違うため、1体でもあればAIを変えません。
	if not roster["skipped"].is_empty():
		return _failure("読めない仲間がいるためAIを変えられません: " + str(roster["skipped"][0]))
	if not roster["records"].has(monster_id):
		return _failure("仲間が見つかりません: " + monster_id)
	var record: Dictionary = roster["records"][monster_id]
	var read: Dictionary = persistence.read_monster_ai(monster_id)
	if not read["ok"]:
		return _failure("AIを読めません: " + str(read.get("message", "")))
	return {
		"ok": true,
		"name": str(record["monster"].get("name", monster_id)),
		"profile": str(record["species"].get("ai_profile", "normal")),
		"ai": read["value"],
		"digest": read["digest"],
	}


# {
#   責務: [_failure: 画面へ出せる失敗結果を作ります]
#   処理: [1: ok=falseとmessageを返します]
#   引数: [message: 理由（String）]
#   戻り値: [result: ok=falseとmessageを持つ辞書（Dictionary）]
# }
static func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
