# {
#   責務: [victory_progress: 勝利した戦闘で保存する値（HP・MPと個体のレベル・経験値）を一度だけ計算し、失敗した分だけを持って書き直せるようにします]
#   フィールド: [
#     write_resources: HP・MPの更新を書く関数。テストで差し替えられます（Callable）
#     write_monster: 個体のレベル・経験値を書く関数。テストで差し替えられます（Callable）
#     gained: 味方1体が受け取る経験値（int）
#     _repository: 正規dataの取得先（RefCounted）
#     _persistence: フィールドの保存サービス（RefCounted）
#     _resources: まだ書けていないHP・MPの更新。残りが無ければ空（Dictionary）
#     _monsters: まだ書けていない個体の{id, name, digest, level, experience, leveled, error}の配列（Array）
#     _saved: 書けた個体の同じ形の配列（Array）
#     _rejected: 値が不正などで書かない個体の理由の配列（Array）
#     _resource_error: HP・MPの直近の保存失敗の理由（String）
#   ]
# }
extends RefCounted

const Rules = preload("res://engine/experience_rules.gd")
const SaveContract = preload("res://engine/field_save_contract.gd")

var write_resources: Callable
var write_monster: Callable
var gained := 0
var _repository: RefCounted
var _persistence: RefCounted
var _resources: Dictionary = {}
var _monsters: Array = []
var _saved: Array = []
var _rejected: Array = []
var _resource_error := ""


# {
#   責務: [_init: 依存を保持し、書込み関数を保存サービスの処理に設定します]
#   処理: [1: 取得先と保存サービスを保持し、HP・MPと個体の書込み関数を設定します]
#   引数: [
#     repository: 正規dataの取得先（RefCounted）
#     persistence: フィールドの保存サービス（RefCounted）
#   ]
#   戻り値: [result: なし（void）]
# }
func _init(repository: RefCounted, persistence: RefCounted) -> void:
	_repository = repository
	_persistence = persistence
	write_resources = persistence.save_party_resources
	write_monster = persistence.save_monster_progress


# {
#   責務: [prepare: 勝利した戦闘の終了時の状態から、書き込む値を一度だけ計算します。何も書きません]
#   処理: [
#     1: セーブが未作成（not_found）なら、何も保存しません
#     2: 味方の現在HP・MPの更新を作ります
#     3: 倒した敵の経験値を合計し、倒れていない（HPが1以上の）保存されている味方ごとに、今の保存値から書いた後のレベルと経験値を計算します
#   ]
#   引数: [
#     teams: 戦闘Sessionのsnapshotのteams（Dictionary）
#     enemies: 敵の個体idから{level, reward}への辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func prepare(teams: Dictionary, enemies: Dictionary) -> void:
	var loaded: Dictionary = _persistence.load_position()
	if not loaded["ok"] and loaded.get("error") == "not_found":
		return
	_resources = SaveContract.battle_updates(teams["allies"], "allies")
	var checked: Dictionary = Rules.validate(_repository.load_experience())
	if not checked["ok"]:
		_rejected.append(str(checked["message"]))
		return
	var rules: Dictionary = checked["rules"]
	gained = Rules.battle_total(rules, Rules.defeated(teams["enemies"], enemies))
	if gained <= 0:
		return
	for member: Dictionary in teams["allies"]:
		# 倒れている仲間には経験値を渡しません。
		if int(member["hp"]) > 0:
			_plan_member(rules, member["identity"])


# {
#   責務: [save_pending: 残っている保存だけを1回ずつ書き、書けた分を残りから外します]
#   処理: [
#     1: HP・MPの残りがあれば書きます。セーブが無くなった場合（not_found）は対象から外します
#     2: 残りの個体を1体ずつ書き、書けた個体を保存済みへ移し、失敗は理由を持って残します
#   ]
#   引数: []
#   戻り値: [result: 1件でも書けたか（bool）]
# }
func save_pending() -> bool:
	var wrote := false
	if not _resources.is_empty():
		var result: Dictionary = write_resources.call(_resources)
		_resource_error = ""
		if result["ok"]:
			wrote = true
			_resources = {}
		elif result.get("error") == "not_found":
			_resources = {}
		else:
			_resource_error = str(result.get("message", "HP・MPを保存できませんでした。"))
	var left: Array = []
	for entry: Dictionary in _monsters:
		var written: Dictionary = write_monster.call(entry["id"], entry["digest"], entry["level"], entry["experience"])
		if written["ok"]:
			wrote = true
			_saved.append(entry)
		else:
			entry["error"] = str(written.get("message", "個体を保存できませんでした。"))
			left.append(entry)
	_monsters = left
	return wrote


# {
#   責務: [has_pending: 書き直す対象が残っているかを返します]
#   処理: [1: HP・MPか個体の残りがあれば真にします]
#   引数: []
#   戻り値: [result: 残りがあればtrue（bool）]
# }
func has_pending() -> bool:
	return not _resources.is_empty() or not _monsters.is_empty()


# {
#   責務: [message: 保存できた経験値とレベル上昇を、フィールドへ出す文にします]
#   処理: [1: 1体でも保存できていれば経験値の文を作り、レベルが上がった個体ごとの文を続けます]
#   引数: []
#   戻り値: [result: 表示する文。保存できた個体が無ければ空（String）]
# }
func message() -> String:
	if _saved.is_empty():
		return ""
	var text := "経験値を%d手に入れた。" % gained
	for entry: Dictionary in _saved:
		if entry["leveled"]:
			text += "%sはLv%dになった。" % [entry["name"], entry["level"]]
	return text


# {
#   責務: [error_text: 保存できなかった内容を、フィールドの文の末尾へ足す形にします]
#   処理: [1: HP・MPの失敗と、個体ごとの失敗・書かない理由を、それぞれ括弧書きにします]
#   引数: []
#   戻り値: [result: 失敗が無ければ空（String）]
# }
func error_text() -> String:
	var text := ""
	if not _resource_error.is_empty():
		text += "（HP・MPの保存失敗: " + _resource_error + "）"
	var reasons: Array = _rejected.duplicate()
	for entry: Dictionary in _monsters:
		reasons.append("%s: %s" % [entry["name"], entry["error"]])
	if not reasons.is_empty():
		text += "（経験値の保存失敗: " + " / ".join(PackedStringArray(reasons)) + "）"
	return text


# {
#   責務: [_plan_member: 味方1体の保存されている個体から、書いた後のレベルと経験値を計算して残りへ加えます]
#   処理: [
#     1: 保存されていない個体（仮のパーティ）は対象にしません。読めない個体は理由を記録します
#     2: Lv100は対象外、経験値が不正な個体は書き換えず理由を記録します
#     3: 種族の曲線でレベル上昇を計算し、読んだ時のダイジェストと一緒に残りへ加えます
#   ]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     identity: 味方のid・species_id・name（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _plan_member(rules: Dictionary, identity: Dictionary) -> void:
	var read: Dictionary = _persistence.read_monster(identity["id"])
	if not read["ok"]:
		if read.get("error") != "not_found":
			_rejected.append("%s: %s" % [identity["name"], read.get("message", "個体を読込できません")])
		return
	var monster: Dictionary = read["value"]
	var level := int(monster.get("level", 1))
	if level >= Rules.MAX_LEVEL:
		return
	var experience: int = Rules.experience_value(monster)
	if experience < 0:
		_rejected.append("%s: 保存されている経験値が不正です" % identity["name"])
		return
	var species: Dictionary = _repository.load_species(str(monster["species_id"]))
	var after: Dictionary = Rules.apply(rules, level, experience, gained, species.get("experience_curve"))
	(
		_monsters
		. append(
			{
				"id": identity["id"],
				"name": str(monster["name"]),
				"digest": read["digest"],
				"level": after["level"],
				"experience": after["experience"],
				"leveled": after["level"] > level,
				"error": "",
			}
		)
	)
