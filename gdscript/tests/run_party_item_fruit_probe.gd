# {
#   責務: [run_party_item_fruit_probe: 戦闘での果物の単体回復（好み別の回復量と拒否）を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const PartyItem = preload("res://engine/party_item_action.gd")
const Catalog = preload("res://engine/fruit_catalog.gd")
var failures: PackedStringArray = []


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全場面を検査し、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 回復量と拒否とみかんを検査し、終了コードを返します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	_check_heal_amounts()
	_check_saved_individual_id()
	_check_refusals()
	_check_orange_unchanged()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_PARTY_ITEM_FRUIT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待動作が成り立たない場合に説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_snapshot: 最大HPを指定した満資源の戦闘個体を作ります]
#   処理: [1: Sessionの開始に必要な個体情報と能力値を組み立てます。種族idは省略時にidと同じ（好みの種族）かslimeにします]
#   引数: [
#     id: 個体id（String）
#     hp: 最大HP（int）
#     speed: 素早さ（int）
#     species_id: 種族id（String）。空なら自動で決める
#   ]
#   戻り値: [result: 戦闘開始用の個体辞書（Dictionary）]
# }
func _snapshot(id: String, hp: int, speed: int, species_id: String = "") -> Dictionary:
	if species_id == "":
		species_id = id if id in ["kadoka", "maru"] else "slime"
	return {
		"identity": {"id": id, "species_id": species_id, "name": id},
		"stats": {"hp": hp, "mp": 0, "attack": 1, "defense": 1, "magic": 1, "speed": speed},
		"hp": hp,
		"mp": 0,
		"fled": false,
		"alive": true,
	}


# {
#   責務: [_catalog: 検査用の果物カタログを検証して返します]
#   処理: [1: りんご（かどか0.25・まる0.30）とみかんを検証します]
#   引数: []
#   戻り値: [result: 検証済みitems辞書（Dictionary）]
# }
func _catalog() -> Dictionary:
	var document := {
		"schema_version": 1,
		"items":
		{
			"apple": {"name": "りんご", "heal_rate": 0.2, "favorites": {"kadoka": 0.25, "maru": 0.30}},
			"orange": {"name": "みかん", "heal_rate": 0.2, "favorites": {}},
		}
	}
	return Catalog.validate(document)["items"]


# {
#   責務: [_start: 傷ついた味方3体と戦闘不能1体の、味方の手番を持つ戦闘を用意します]
#   処理: [
#     1: 最大HP100の味方kadoka・maru・other・downを作り、HPを減らします
#     2: 味方の先頭の手番まで進め、予約を返します
#   ]
#   引数: []
#   戻り値: [result: sessionとticketを持つ辞書（Dictionary）]
# }
func _start() -> Dictionary:
	var session = Session.new()
	var allies := [
		_snapshot("kadoka", 100, 9), _snapshot("maru", 100, 8), _snapshot("other", 100, 7), _snapshot("down", 100, 6)
	]
	_check(session.start(allies, [_snapshot("foe", 30, 1)])["ok"], "Sessionを開始できる")
	for id in ["kadoka", "maru", "other", "down"]:
		session.take_damage({"side": "allies", "id": id}, 100 if id == "down" else 60)
	var order := [{"side": "enemies", "id": "foe"}]
	for id in ["kadoka", "maru", "other"]:
		order.append({"side": "allies", "id": id})
	_check(session.begin_round(order)["ok"], "ラウンドを開始できる")
	return {"session": session, "ticket": session.next_actor()["pending"]["ticket"]}


# {
#   責務: [_hp: 指定した味方の現在HPを返します]
#   処理: [1: snapshotの味方から探します]
#   引数: [
#     session: 戦闘Session（RefCounted）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: 現在HP（int）。見つからなければ-1]
# }
func _hp(session: RefCounted, id: String) -> int:
	for member: Dictionary in session.snapshot()["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return int(member["hp"])
	return -1


# {
#   責務: [_check_heal_amounts: 好みごとの回復量と対象外の不変を検査します]
#   処理: [
#     1: かどか（0.25）・まる（0.30）・好み無し（0.20）で別々の戦闘に使います
#     2: 回復量、手番の進行、他の味方が変わらないことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_heal_amounts() -> void:
	for expected: Array in [["kadoka", 65], ["maru", 70], ["other", 60]]:
		var started := _start()
		var session: RefCounted = started["session"]
		var before: Dictionary = session.snapshot()
		var used: Dictionary = PartyItem.new(session).resolve_fruit(
			{"ticket": started["ticket"], "item_id": "apple", "target_id": expected[0]}, _catalog()
		)
		_check(used["ok"] and used["executed"], "%s: 実行できる: %s" % [expected[0], used])
		_check(
			_hp(session, expected[0]) == expected[1],
			"%s: HPが%dになる: %d" % [expected[0], expected[1], _hp(session, expected[0])]
		)
		_check(
			used["healed"] == [{"id": expected[0], "healed": expected[1] - 40, "restored": 0, "cured": []}],
			"%s: 実回復量を返す: %s" % [expected[0], used]
		)
		_check(int(session.snapshot()["cursor"]) == int(before["cursor"]) + 1, "%s: 手番を一つ消費する" % expected[0])
		for id in ["kadoka", "maru", "other", "down"]:
			if id != expected[0]:
				_check(_hp(session, id) == _hp_of(before, id), "%s: 他の味方（%s）は変わらない" % [expected[0], id])


# {
#   責務: [_check_saved_individual_id: 保存個体のid（monster_…）でも、種族idの好みで回復することを検査します]
#   処理: [
#     1: idがmonster_kadoka_1で種族idがkadokaの味方にりんごを使います
#     2: 基準の0.20ではなく好みの0.25で回復したことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_saved_individual_id() -> void:
	var session = Session.new()
	var allies := [_snapshot("monster_kadoka_1", 100, 9, "kadoka")]
	_check(session.start(allies, [_snapshot("foe", 30, 1)])["ok"], "保存個体のidでSessionを開始できる")
	session.take_damage({"side": "allies", "id": "monster_kadoka_1"}, 60)
	_check(
		session.begin_round([{"side": "enemies", "id": "foe"}, {"side": "allies", "id": "monster_kadoka_1"}])["ok"],
		"ラウンドを開始できる"
	)
	var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
	var used: Dictionary = PartyItem.new(session).resolve_fruit(
		{"ticket": ticket, "item_id": "apple", "target_id": "monster_kadoka_1"}, _catalog()
	)
	_check(used["ok"] and used["executed"], "保存個体のidで実行できる: %s" % used)
	_check(_hp(session, "monster_kadoka_1") == 65, "好み0.25で回復する: %d" % _hp(session, "monster_kadoka_1"))


# {
#   責務: [_hp_of: 保存したsnapshotから味方のHPを返します]
#   処理: [1: snapshotの味方から探します]
#   引数: [
#     snapshot: Sessionのsnapshot（Dictionary）
#     id: 味方のid（String）
#   ]
#   戻り値: [result: HP（int）。見つからなければ-1]
# }
func _hp_of(snapshot: Dictionary, id: String) -> int:
	for member: Dictionary in snapshot["teams"]["allies"]:
		if member["identity"]["id"] == id:
			return int(member["hp"])
	return -1


# {
#   責務: [_check_refusals: 不正な要求が何も変えずに拒否されることを検査します]
#   処理: [
#     1: 未知の果物、戦闘不能、対象不在、キーの過不足を拒否することを確認します
#     2: 拒否の前後でsnapshotが同じことを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_refusals() -> void:
	var started := _start()
	var session: RefCounted = started["session"]
	var ticket: Dictionary = started["ticket"]
	var action = PartyItem.new(session)
	var before: Dictionary = session.snapshot()
	var cases := {
		"unknown_fruit": {"ticket": ticket, "item_id": "durian", "target_id": "kadoka"},
		"target_dead": {"ticket": ticket, "item_id": "apple", "target_id": "down"},
		"invalid_target": {"ticket": ticket, "item_id": "apple", "target_id": "nobody"},
		"invalid_fruit_request": {"ticket": ticket, "item_id": "apple"},
	}
	for reason: String in cases:
		var refused: Dictionary = action.resolve_fruit(cases[reason], _catalog())
		_check(not refused["ok"] and refused.get("reason") == reason, "%sで拒否する: %s" % [reason, refused])
	var extra := {"ticket": ticket, "item_id": "apple", "target_id": "kadoka", "extra": 1}
	_check(action.resolve_fruit(extra, _catalog()).get("reason") == "invalid_fruit_request", "余分なキーは拒否する")
	_check(
		(
			action.resolve_fruit({"ticket": ticket, "item_id": 1, "target_id": "kadoka"}, _catalog()).get("reason")
			== "invalid_fruit_request"
		),
		"型違いは拒否する"
	)
	_check(action.resolve_fruit("x", _catalog()).get("reason") == "invalid_fruit_request", "辞書以外は拒否する")
	_check(session.snapshot() == before, "拒否は何も変えない")


# {
#   責務: [_check_orange_unchanged: みかんの既存resolveが生存味方全員を従来どおり回復することを検査します]
#   処理: [1: resolveを実行し、生存者が20回復し戦闘不能は0のままであることを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_orange_unchanged() -> void:
	var started := _start()
	var session: RefCounted = started["session"]
	var used: Dictionary = PartyItem.new(session).resolve({"ticket": started["ticket"]})
	_check(used["ok"] and used["executed"], "みかんを実行できる: " + str(used))
	for id in ["kadoka", "maru", "other"]:
		_check(_hp(session, id) == 60, "%s: みかんで20回復する: %d" % [id, _hp(session, id)])
	_check(_hp(session, "down") == 0, "戦闘不能はみかんでも回復しない")
