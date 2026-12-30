# {
#   責務: [run_attack_boost_probe: 攻撃力強化の定義・付与・使い切り・画面の操作を実Godotで検査し、Python比較用の数値を返します]
#   フィールド: [failures: 失敗の説明の一覧]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const Attack = preload("res://engine/normal_attack_action.gd")
const Physical = preload("res://engine/physical_skill_action.gd")
const StatusPhysical = preload("res://engine/status_physical_skill_action.gd")
const Magic = preload("res://engine/magic_skill_action.gd")
const Defend = preload("res://engine/basic_defend_action.gd")
const Heal = preload("res://engine/heal_skill_action.gd")
const PartyItem = preload("res://engine/party_item_action.gd")
const Boost = preload("res://engine/attack_boost_action.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const Application = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const BOOSTS := ["focus", "cheer", "baishiru"]
var failures: PackedStringArray = []
var _document: Dictionary = {}


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全検査とPython比較用の実行を行い、結果をBase64のJSONで出力します]
#   処理: [1: 要求ファイルを読み、定義・付与・開始方法・画面を検査して比較用の結果を集めます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	_document = _repository().load_skills()["value"]
	_document["skills"].append(request["venom"])
	_check_definitions()
	_check_state()
	_check_consume()
	_check_keep()
	_check_focus_next_turn()
	_check_start_paths()
	await _check_scene()
	var results: Array = []
	for case: Dictionary in request["cases"]:
		results.append(_run_case(case))
	var result := {"ok": failures.is_empty(), "failures": failures, "results": results}
	print("KADOKA_CONTRACT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 期待が崩れた場合に説明を記録します]
#   処理: [1: 条件が偽なら追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     message: 説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# {
#   責務: [_repository: 検査用の内容フォルダを読むRepositoryを作ります]
#   処理: [1: 環境変数の内容フォルダを使います]
#   引数: []
#   戻り値: [result: Repository（RefCounted）]
# }
func _repository() -> RefCounted:
	return Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))


# {
#   責務: [_member: 満資源の戦闘参加者の開始情報を作ります]
#   処理: [1: 能力値と習得と装備を組み立てます]
#   引数: [
#     id: 個体id（String）
#     speed: 素早さ（int）
#     attack: 攻撃力（int）
#     defense: 防御力（int）
#     equipment: 装備（Dictionary）
#   ]
#   戻り値: [result: snapshot・skill_ids・equipmentを持つ辞書（Dictionary）]
# }
func _member(id: String, speed: int, attack := 20, defense := 5, equipment := {}) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "species_id": "slime", "name": id},
			"stats": {"hp": 1000, "mp": 50, "attack": attack, "defense": defense, "magic": 10, "speed": speed},
			"hp": 1000,
			"mp": 50,
			"fled": false,
			"alive": true,
		},
		"skill_ids": ["focus", "cheer", "baishiru", "body_bash", "probe_venom", "fireball", "small_heal"],
		"equipment": equipment,
		"resistances": {},
		"status_resistances": {},
	}


# {
#   責務: [_battle: 指定の参加者で全行動処理を持つ戦闘を開始します]
#   処理: [1: 状態付きで開始し、各行動処理を設定して最初のラウンドを始めます]
#   引数: [
#     allies: 味方の開始情報（Array）
#     enemies: 敵の開始情報（Array）
#   ]
#   戻り値: [result: sessionと行動処理と順番を持つ辞書（Dictionary）]
# }
func _battle(allies: Array, enemies: Array) -> Dictionary:
	var teams := {"allies": allies, "enemies": enemies}
	var session = Session.new()
	var statuses := {"allies": {}, "enemies": {}}
	var order: Array = []
	for side: String in teams:
		for member: Dictionary in teams[side]:
			statuses[side][member["snapshot"]["identity"]["id"]] = []
			order.append({"side": side, "id": member["snapshot"]["identity"]["id"]})
	var snapshots := func(list: Array) -> Array: return list.map(func(member): return member["snapshot"])
	_check(session.start_with_statuses(snapshots.call(allies), snapshots.call(enemies), statuses)["ok"], "戦闘を開始できる")
	var actions := {
		"attack": Attack.new(session),
		"physical": Physical.new(session),
		"status": StatusPhysical.new(session),
		"magic": Magic.new(session),
		"defend": Defend.new(session),
		"boost": Boost.new(session),
		"item": PartyItem.new(session),
		"heal": Heal.new(session),
	}
	for name: String in ["attack", "physical", "magic", "boost", "heal"]:
		var started: Dictionary = actions[name].start(teams, _document)
		_check(started["ok"], "%sを設定できる %s" % [name, str(started.get("reason", ""))])
	_check(actions["status"].start(teams, _document, statuses)["ok"], "状態物理を設定できる")
	_check(actions["defend"].start(_document)["ok"], "防御を設定できる")
	_check(session.begin_round(order)["ok"], "ラウンドを開始できる")
	return {"session": session, "actions": actions, "order": order}


# {
#   責務: [_next: 次の行動者の予約を返し、ラウンドが終わっていれば次を始めます]
#   処理: [1: 予約が無ければbegin_roundしてから取り出します]
#   引数: [battle: _battleの戻り値（Dictionary）]
#   戻り値: [result: 行動票（Dictionary）]
# }
func _next(battle: Dictionary) -> Dictionary:
	var session: RefCounted = battle["session"]
	if session.snapshot()["phase"] == "round_finished":
		_check(session.begin_round(battle["order"])["ok"], "次のラウンドを開始できる")
	return session.next_actor()["pending"]["ticket"]


# {
#   責務: [_act: 現在の手番で指定の行動を一回実行します]
#   処理: [1: 行動ごとの要求を作り、担当の行動処理へ渡します]
#   引数: [
#     battle: 戦闘（Dictionary）
#     ticket: 行動票（Dictionary）
#     kind: 行動の種類（String）
#     extra: 要求の上書き（Dictionary）
#   ]
#   戻り値: [result: 行動の結果（Dictionary）]
# }
func _act(battle: Dictionary, ticket: Dictionary, kind: String, extra := {}) -> Dictionary:
	var side: String = ticket["actor"]["side"]
	var foe_side := "enemies" if side == "allies" else "allies"
	var foe := {"side": foe_side, "id": battle["session"].snapshot()["teams"][foe_side][0]["identity"]["id"]}
	var strike := {"ticket": ticket, "target": foe, "critical_roll": 0.5, "variance": 1.0}
	var request: Dictionary = {"ticket": ticket}
	match kind:
		"attack":
			request = strike
			request["skill_id"] = "attack"
		"physical":
			request = strike
			request["skill_id"] = "body_bash"
		"status":
			request = strike
			request["skill_id"] = "probe_venom"
			request["status_roll"] = 0.5
		"magic":
			request = {"ticket": ticket, "target": foe, "skill_id": "fireball", "variance": 1.0}
		"defend":
			request["skill_id"] = "defend"
		"heal":
			request = {"ticket": ticket, "target": ticket["actor"], "skill_id": "small_heal"}
		"focus", "cheer", "baishiru":
			request["skill_id"] = kind
	request.merge(extra, true)
	var name := "boost" if kind in BOOSTS else kind
	return battle["actions"][name].resolve(request)


# {
#   責務: [_check_definitions: どの定義も一つの契約だけが受け付け、不正な強化定義は一覧に出ないことを確認します]
#   処理: [1: 配布の全定義と全契約を照合し、durationや両効果を持つ定義を拒否することを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_definitions() -> void:
	for definition: Dictionary in _document["skills"]:
		var accepted: Array = []
		for route: String in SkillMenu.ROUTES:
			if SkillMenu.ROUTES[route].prepare(_document, definition["id"])["ok"]:
				accepted.append(route)
		_check(accepted.size() <= 1, "二重に受け付けない: %s %s" % [definition["id"], str(accepted)])
		if definition["id"] in BOOSTS:
			_check(accepted == ["attack_boost"], "攻撃強化の契約が受け付ける: " + str(definition["id"]))
		if definition["id"] == "focus":
			_check(definition.get("duration_mode") == "next_turn", "focusはnext_turnを明示する")
	var base := {"id": "x", "display_name": "x", "kind": "buff", "attack_multiplier": 1.5, "mp_cost": 1}
	for change: Dictionary in [
		{"duration": 2},
		{"duration": null},
		{"duration_mode": "always"},
		{"duration_mode": 123},
		{"duration_mode": null},
		{"speed_multiplier": 1.2},
		{"attack_multiplier": 0},
		{"attack_multiplier": -1},
		{"target": "single"},
		{"mp_cost": 0},
		{"kind": "physical"},
	]:
		var skill := base.duplicate()
		skill.merge(change, true)
		var usable := SkillMenu.usable({"schema_version": 1, "skills": [skill]}, ["x"])
		_check(usable.filter(func(entry): return entry["route"] == "attack_boost").is_empty(), "受け付けない: " + str(change))
		if change.has("duration") or change.has("speed_multiplier"):
			_check(usable.is_empty(), "一覧に出さない: " + str(change))
	var listed := SkillMenu.usable(_document, BOOSTS)
	_check(listed.map(func(entry): return entry["id"]) == BOOSTS, "三つとも一覧に出る")
	_check(SkillMenu.STATUS_ROUTES.has("attack_boost") == false, "状態付き開始は不要")


# {
#   責務: [_check_state: 最大値の保持・対象の選び方・一予約一回・snapshotの形を確認します]
#   処理: [1: 味方3体で強化を重ね、対象と倍率を照合します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_state() -> void:
	var battle := _battle([_member("a1", 90), _member("a2", 80), _member("a3", 70)], [_member("e1", 1)])
	var session: RefCounted = battle["session"]
	var shape: Array = session.snapshot()["teams"]["allies"][0].keys()
	var ticket := _next(battle)
	var first := _act(battle, ticket, "focus")
	_check(first["executed"] and first["multiplier"] == 1.5 and first["target"]["id"] == "a1", "ためるは本人: " + str(first))
	_check(first["spent_mp"] == 2, "MPを2使う")
	ticket = _next(battle)
	var cheer := _act(battle, ticket, "cheer")
	_check(cheer["target"]["id"] == "a2", "一番低い味方、同じなら先頭: " + str(cheer["target"]))
	ticket = _next(battle)
	var third := _act(battle, ticket, "cheer")
	_check(third["target"]["id"] == "a3", "残りの低い味方: " + str(third["target"]))
	_check(session.snapshot()["teams"]["allies"][0].keys() == shape, "snapshotの形は変えない")
	_next(battle)
	_act(battle, session.next_actor()["pending"]["ticket"], "defend")
	ticket = _next(battle)
	var again := _act(battle, ticket, "focus")
	_check(again["multiplier"] == 1.5 and again["previous_multiplier"] == 1.5, "同じ倍率は重ねない: " + str(again))
	ticket = _next(battle)
	var weaker := _act(battle, ticket, "baishiru")
	_check(weaker["target"]["id"] == "a2" and weaker["multiplier"] == 1.3, "低い方へ付ける: " + str(weaker))
	_check(session.attack_multiplier({"side": "allies", "id": "a2"}) == 1.3, "大きい方を残す")
	# 戦闘不能の味方は、倍率が一番低くても選びません。
	ticket = _next(battle)
	_check(session.take_damage({"side": "allies", "id": "a2"}, 5000)["ok"], "a2を倒す")
	var skipped := _act(battle, ticket, "cheer")
	_check(skipped["target"]["id"] == "a3", "戦闘不能を選ばない: " + str(skipped))
	# 同じ予約で二回は付与できません。
	battle = _battle([_member("a1", 90)], [_member("e1", 1)])
	session = battle["session"]
	ticket = _next(battle)
	_check(not session.apply_attack_multiplier(ticket, ticket["actor"], 1.5)["ok"], "取得前は付与できない")
	_check(session.claim(ticket)["ok"], "予約を取得")
	_check(session.apply_attack_multiplier(ticket, ticket["actor"], 1.2)["ok"], "付与できる")
	_check(not session.apply_attack_multiplier(ticket, ticket["actor"], 2.0)["ok"], "一予約一回")
	_check(session.attack_multiplier(ticket["actor"]) == 1.2, "拒否で変わらない")


# {
#   責務: [_check_consume: 通常攻撃・物理・状態物理で使い切り、敵も同じ構造で持てることを確認します]
#   処理: [1: 強化の後に攻撃し、ダメージと倍率を倍率なしの戦闘と比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_consume() -> void:
	for kind: String in ["attack", "physical", "status"]:
		var battle := _battle([_member("a1", 90, 101)], [_member("e1", 1)])
		var session: RefCounted = battle["session"]
		_act(battle, _next(battle), "focus")
		_act(battle, _next(battle), "defend")
		var boosted := _act(battle, _next(battle), kind)
		_check(boosted["ok"] and boosted["executed"], "%s: 実行できる %s" % [kind, str(boosted)])
		_check(session.attack_multiplier({"side": "allies", "id": "a1"}) == 1.0, "%s: 使い切る" % kind)
		_act(battle, _next(battle), "defend")
		var plain := _act(battle, _next(battle), kind)
		_check(_dealt(kind, boosted) > _dealt(kind, plain), "%s: 次は元通り" % kind)
	# ダメージが小さくても実行した攻撃は使い切ります。
	var weak := _battle([_member("a1", 90, 0)], [_member("e1", 1, 20, 999)])
	_act(weak, _next(weak), "focus")
	_act(weak, _next(weak), "defend")
	_act(weak, _next(weak), "attack")
	_check(weak["session"].attack_multiplier({"side": "allies", "id": "a1"}) == 1.0, "無力な攻撃でも使い切る")
	# 敵も倍率を持てて、敵の通常攻撃で使い切ります。
	var foe := _battle([_member("a1", 1)], [_member("e1", 90, 101)])
	var ticket := _next(foe)
	foe["session"].claim(ticket)
	_check(foe["session"].apply_attack_multiplier(ticket, ticket["actor"], 2.0)["ok"], "敵にも付与できる")
	foe["session"].finish(ticket)
	_act(foe, _next(foe), "defend")
	var strike := _act(foe, _next(foe), "attack")
	_check(strike["numbers"]["effective_attack"] == 202, "敵の攻撃へ反映: " + str(strike["numbers"]))
	_check(foe["session"].attack_multiplier(ticket["actor"]) == 1.0, "敵も使い切る")


# {
#   責務: [_dealt: 行動の結果から与えたダメージを取り出します]
#   処理: [1: 状態物理はdealt、他はnumbers.dealtを返します]
#   引数: [
#     kind: 行動の種類（String）
#     result: 行動の結果（Dictionary）
#   ]
#   戻り値: [result: ダメージ（int）]
# }
func _dealt(kind: String, result: Dictionary) -> int:
	return int(result["dealt"]) if kind == "status" else int(result["numbers"]["dealt"])


# {
#   責務: [_check_keep: 通常強化（cheer）は魔法・防御・道具・回復・拒否の行動で倍率が残ることを確認します]
#   処理: [1: cheerの後に各行動を行い、倍率が変わらないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_keep() -> void:
	var me := {"side": "allies", "id": "a1"}
	for kind: String in ["magic", "defend", "item", "heal"]:
		var battle := _battle([_member("a1", 90)], [_member("e1", 1)])
		_act(battle, _next(battle), "cheer")
		_act(battle, _next(battle), "defend")
		var result := _act(battle, _next(battle), kind)
		_check(result["ok"] and result["executed"], "%s: 実行できる %s" % [kind, str(result)])
		_check(battle["session"].attack_multiplier(me) == 1.2, "%s: cheerは倍率が残る" % kind)
	var rejected := _battle([_member("a1", 90)], [_member("e1", 1)])
	var session: RefCounted = rejected["session"]
	_act(rejected, _next(rejected), "focus")
	_act(rejected, _next(rejected), "defend")
	var ticket := _next(rejected)
	for kind: String in ["attack", "physical", "status"]:
		_check(not _act(rejected, ticket, kind, {"variance": 5.0})["ok"], "%s: 不正な要求を拒否" % kind)
		_check(session.attack_multiplier(me) == 1.5, "%s: 拒否では残る" % kind)
	_check(session.pay_mp(me, session.snapshot()["teams"]["allies"][0]["mp"])["ok"], "MPを0にする")
	_check(_act(rejected, ticket, "baishiru")["reason"] == "insufficient_mp", "強化のMP不足")
	_check(_act(rejected, ticket, "physical")["reason"] == "insufficient_mp", "物理のMP不足")
	_check(session.attack_multiplier(me) == 1.5, "MP不足では残る")
	_check(session.take_damage(me, 5000)["ok"], "行動者を倒す")
	var cancelled := _act(rejected, ticket, "attack")
	_check(cancelled["ok"] and not cancelled["executed"], "取消になる: " + str(cancelled))
	_check(session.attack_multiplier(me) == 1.5, "取消では残る")


# {
#   責務: [_check_focus_next_turn: ためるが使用ターンでは不消費で、次の自分の番の行動後に解除されることを確認します]
#   処理: [
#     1: 使用直後は1.5倍が残り、次の番の非物理行動後に1.0倍へ戻ることを確認します
#     2: 次の番にもう一度ためるを使った場合は1.5倍を維持することを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_focus_next_turn() -> void:
	var me := {"side": "allies", "id": "a1"}
	for kind: String in ["magic", "defend", "item", "heal"]:
		var battle := _battle([_member("a1", 90)], [_member("e1", 1)])
		var used := _act(battle, _next(battle), "focus")
		_check(used["ok"] and used["executed"], "focus: 使用できる")
		_check(battle["session"].attack_multiplier(me) == 1.5, "focus: 使用ターンでは消費しない")
		_act(battle, _next(battle), "defend")
		var next_action := _act(battle, _next(battle), kind)
		_check(next_action["ok"] and next_action["executed"], "%s: 次の番で実行できる" % kind)
		_check(battle["session"].attack_multiplier(me) == 1.0, "%s: 次の番の行動後にfocusが解除される" % kind)
	var refocused := _battle([_member("a1", 90)], [_member("e1", 1)])
	_act(refocused, _next(refocused), "focus")
	_act(refocused, _next(refocused), "defend")
	var again := _act(refocused, _next(refocused), "focus")
	_check(again["ok"] and again["executed"], "focus: 次の番に再使用できる")
	_check(refocused["session"].attack_multiplier(me) == 1.5, "focus: 再使用時は次の番へ持ち越す")


# {
#   責務: [_check_start_paths: start・状態付き開始・遊び用の開始の全てで一覧に出て使えることを確認します]
#   処理: [1: レベル8の主人公で三通りに開始してためるを使います]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_start_paths() -> void:
	var none := {"allies": {"a1": []}, "enemies": {"e1": []}}
	for path: String in ["start", "start_with_statuses", "start_for_play"]:
		var application = _application(path, none)
		var me := {"side": "allies", "id": "a1"}
		var ids: Array = application.battle_skills(me).map(func(entry): return entry["id"])
		_check(ids.has("focus"), "%s: 一覧に出る %s" % [path, str(ids)])
		var ticket: Dictionary = application.next_actor()["pending"]["ticket"]
		# 敵が先の場合は、敵の手番を防御で進めます。
		if ticket["actor"]["side"] == "enemies":
			_check(application.resolve_basic_defend({"ticket": ticket, "skill_id": "defend"})["ok"], "敵の手番を進める")
			ticket = application.next_actor()["pending"]["ticket"]
		var result: Dictionary = application.resolve_attack_boost_skill({"ticket": ticket, "skill_id": "focus"})
		_check(result["ok"] and result["executed"], "%s: 使える %s" % [path, str(result)])
		_check(application.attack_boosts()["teams"]["allies"]["a1"] == 1.5, "%s: 倍率を読める" % path)


# {
#   責務: [_application: レベル8の主人公と敵一体の戦闘を指定の入口で開始します]
#   処理: [1: 保存個体の形を作り、入口を呼びます]
#   引数: [
#     path: 開始の入口の名前（String）
#     statuses: 状態付き開始の初期状態（Dictionary）
#   ]
#   戻り値: [result: 開始済みのSession application（RefCounted）]
# }
func _application(path: String, statuses: Dictionary) -> RefCounted:
	var record := func(id: String, species: String, level: int) -> Dictionary:
		var monster := {"id": id, "species_id": species, "name": id, "schema_version": 1, "level": level}
		monster.merge({"plus_choices": [], "equipment_id": null})
		return {"monster": monster, "ai": {"schema_version": 1}}
	var application = Application.new(_repository())
	var allies := [record.call("a1", "hero", 8)]
	var enemies := [record.call("e1", "slime", 40)]
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary
	if path == "start_with_statuses":
		started = application.start_with_statuses(allies, enemies, order, statuses)
	else:
		started = application.call(path, allies, enemies, order)
	_check(started["ok"], "%sで開始できる %s" % [path, str(started.get("reason", ""))])
	return application


# {
#   責務: [_check_scene: 戦闘画面でためるを選ぶと次の攻撃だけが強くなることを確認します]
#   処理: [1: ためる/ぼうぎょの後に二回こうげきする二戦を比べ、重ねがけの文も確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_scene() -> void:
	var damages: Array = []
	for first: String in ["ためる", "ぼうぎょ"]:
		var session := _application("start_for_play", {})
		var scene: Control = await _open(session)
		if first == "ためる":
			await _press(scene, "とくぎ")
		await _press(scene, first)
		if first == "ためる":
			_check(scene.log_lines.has("a1のためる。a1の次の攻撃が強くなった。"), "強化の文: " + str(scene.log_lines))
		var dealt: Array = []
		for turn in 2:
			var before: int = session.snapshot()["teams"]["enemies"][0]["hp"]
			await _press(scene, "こうげき")
			dealt.append(before - int(session.snapshot()["teams"]["enemies"][0]["hp"]))
		damages.append(dealt)
		scene.queue_free()
		await process_frame
	_check(damages[0][0] > damages[1][0], "ためた次の攻撃が増える: " + str(damages))
	_check(damages[0][1] == damages[1][1], "その次は元通り: " + str(damages))
	var twice := _application("start_for_play", {})
	var repeated: Control = await _open(twice)
	for turn in 2:
		await _press(repeated, "とくぎ")
		await _press(repeated, "ためる")
	_check(repeated.log_lines.has("a1のためる。これ以上強くならなかった。"), "重ねない文: " + str(repeated.log_lines))
	repeated.queue_free()
	await process_frame


# {
#   責務: [_open: Sessionを戦闘画面へつなぎます]
#   処理: [1: 敵は常にぼうぎょし、乱数は0.5固定で開始します]
#   引数: [session: 開始済みSession（RefCounted）]
#   戻り値: [result: 戦闘シーン（Control）]
# }
func _open(session: RefCounted) -> Control:
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	var started: Dictionary = scene.start(
		session, func(_state: Dictionary, _ticket: Dictionary) -> String: return "defend", func() -> float: return 0.5, null
	)
	_check(started["ok"], "戦闘画面を開始できる")
	await process_frame
	await process_frame
	return scene


# {
#   責務: [_press: 指定の文字で始まるボタンを押します]
#   処理: [1: 一致するボタンを押して反映を待ちます]
#   引数: [
#     scene: 戦闘シーン（Control）
#     prefix: ボタンの文字の先頭（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _press(scene: Control, prefix: String) -> void:
	for button: Button in scene.view.command_buttons:
		if button.text.begins_with(prefix):
			button.pressed.emit()
			await process_frame
			await process_frame
			return
	_check(false, "ボタンがある: " + prefix)


# {
#   責務: [_run_case: Pythonと同じ条件で、強化の後に二回攻撃して数値を返します]
#   処理: [1: 敵のぼうぎょの有無に合わせた行動順で、強化・攻撃・攻撃を実行します]
#   引数: [case: 攻撃力・防御力・強化id・攻撃の種類・乱数・guard・装備を持つ辞書（Dictionary）]
#   戻り値: [result: 二回分の実効攻撃力・ダメージ・残りHPと最後の倍率（Array）]
# }
func _run_case(case: Dictionary) -> Array:
	var guarded: bool = case["guard"]
	var ally := _member("a1", 50, int(case["attack"]), 5, case["equipment"])
	var battle := _battle([ally], [_member("e1", 90 if guarded else 1, 20, int(case["defense"]))])
	var observed: Array = []
	var step := 0
	while observed.size() < 2:
		var ticket := _next(battle)
		if ticket["actor"]["side"] == "enemies":
			if guarded:
				_act(battle, ticket, "defend")
			else:
				battle["session"].claim(ticket)
				battle["session"].finish(ticket)
			continue
		if step == 0:
			_act(battle, ticket, case["boost"])
		else:
			var roll := {"critical_roll": case["roll"], "variance": case["variance"]}
			var result := _act(battle, ticket, case["path"], roll)
			var numbers: Dictionary = result["numbers"]
			if case["path"] == "status":
				numbers = numbers["physical"]
			(
				observed
				. append(
					{
						"attack": numbers["effective_attack"],
						"hp": battle["session"].snapshot()["teams"]["enemies"][0]["hp"],
						"multiplier": battle["session"].attack_multiplier({"side": "allies", "id": "a1"}),
					}
				)
			)
		step += 1
	return observed
