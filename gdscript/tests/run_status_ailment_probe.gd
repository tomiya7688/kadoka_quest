# {
#   責務: [run_status_ailment_probe: 毒・まひ・ねむりの効果、状態だけの特技、敵の選び方、戦闘画面の進行を実Godotで検査します]
#   フィールド: [failures: 失敗の説明の一覧, _rolls: 戦闘の乱数が返す値, _roll_count: 戦闘の乱数を引いた回数]
# }
extends SceneTree

const Session = preload("res://engine/battle_session.gd")
const Application = preload("res://application/battle_session_application.gd")
const Repository = preload("res://data/content_repository.gd")
const EnemyAction = preload("res://application/enemy_action.gd")
const StatusSkill = preload("res://engine/status_skill_action.gd")
const StatusTurn = preload("res://engine/status_turn_action.gd")
const EndTurn = preload("res://engine/status_end_turn_contract.gd")
const Stats = preload("res://engine/status_stat_contract.gd")
const Cure = preload("res://engine/status_cure_contract.gd")
const SkillMenu = preload("res://engine/battle_skill_menu.gd")
const Records = preload("res://engine/monster_record_contract.gd")
var failures: PackedStringArray = []
var _value := 0.5
var _roll_count := 0
var _enemy_calls := 0


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 全検査を順に行い、失敗一覧をBase64のJSONで出力します]
#   処理: [1: 数値の契約、特技、敵の選び方、戦闘画面の順に検査し、失敗があれば終了コード1で終わります]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	root.size = Vector2i(960, 540)
	_check_numbers()
	_check_skills()
	_check_resistance_levels()
	_check_wake_boundary()
	_check_invalid_wake_roll()
	_check_unremovable_sleep()
	_check_enemy_choice()
	await _check_no_status_battle()
	await _check_paralysis_scene()
	await _check_sleep_scene()
	await _check_redraw()
	await _check_poison_defeat()
	await _check_status_skill_scene()
	var result := {"ok": failures.is_empty(), "failures": failures}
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
#   責務: [_record: 野生の個体と同じ形の保存個体レコードを作ります]
#   処理: [1: 種族定義から個体レコードを作ります]
#   引数: [
#     id: 個体id（String）
#     species: 種族id（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 個体レコード（Dictionary）]
# }
func _record(id: String, species: String, level: int) -> Dictionary:
	return Records.create_record(id, _repository().load_species(species), id, level, "probe")


# {
#   責務: [_battle: 指定の初期状態で、味方1体と敵1体の戦闘を開始します]
#   処理: [1: 状態を持つ戦闘として開始し、味方を先の順にします]
#   引数: [
#     ally: 味方の種族とレベルの組（Array）
#     enemy: 敵の種族とレベルの組（Array）
#     ally_status: 味方の初期状態（Array）
#     enemy_status: 敵の初期状態（Array）
#   ]
#   戻り値: [result: 開始済みのbattle_session_application（RefCounted）]
# }
func _battle(ally: Array, enemy: Array, ally_status: Array = [], enemy_status: Array = []) -> RefCounted:
	var application = Application.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var statuses := {"allies": {"a1": ally_status}, "enemies": {"e1": enemy_status}}
	var started: Dictionary = application.start_with_statuses(
		[_record("a1", ally[0], ally[1])], [_record("e1", enemy[0], enemy[1])], order, statuses
	)
	_check(started["ok"], "戦闘を開始できる: " + str(started.get("reason", "")))
	return application


# {
#   責務: [_scene: 敵がいつもこうげきする戦闘画面を開始し、決着と停止の通知を記録します]
#   処理: [1: 画面を追加し、乱数は_valueを返して回数を数えます]
#   引数: [
#     application: 開始済みの戦闘（RefCounted）
#     events: 通知を追記する配列（Array）
#   ]
#   戻り値: [result: 戦闘画面（Control）]
# }
func _scene(application: RefCounted, events: Array) -> Control:
	var scene: Control = load("res://application/battle_scene_application.gd").new()
	root.add_child(scene)
	scene.battle_finished.connect(func(winner: String): events.append("finished:" + winner))
	scene.battle_halted.connect(func(reason: String): events.append("halted:" + reason))
	_roll_count = 0
	_enemy_calls = 0
	var chooser := func(_state: Dictionary, _ticket: Dictionary) -> String:
		_enemy_calls += 1
		return "attack"
	var roll := func() -> float:
		_roll_count += 1
		return _value
	var started: Dictionary = scene.start(application, chooser, roll)
	_check(started["ok"], "画面を開始できる")
	return scene


# {
#   責務: [_press: 画面の項目を押して反映を待ちます]
#   処理: [1: 指定の名前のボタンを押し、2フレーム待ちます]
#   引数: [
#     scene: 戦闘画面（Control）
#     label: ボタン名の先頭（String）
#   ]
#   戻り値: [result: 押せたか（bool）]
# }
func _press(scene: Control, label: String) -> bool:
	for button: Button in scene.view.command_buttons:
		if button.text.begins_with(label):
			button.pressed.emit()
			await process_frame
			await process_frame
			return true
	return false


# {
#   責務: [_fight_to_end: こうげきを押し続けて決着まで進めます]
#   処理: [1: 決着か停止の通知が出るまで、最大200回こうげきを押します]
#   引数: [
#     scene: 戦闘画面（Control）
#     events: 通知の配列（Array）
#   ]
#   戻り値: [result: なし（void）]
# }
func _fight_to_end(scene: Control, events: Array) -> void:
	for _turn in 200:
		if not events.is_empty():
			return
		await _press(scene, "こうげき")


# {
#   責務: [_log: 戦闘ログを一つの文字列にします]
#   処理: [1: 行を改行でつなぎます]
#   引数: [scene: 戦闘画面（Control）]
#   戻り値: [result: ログ全体（String）]
# }
func _log(scene: Control) -> String:
	return "\n".join(PackedStringArray(scene.log_lines))


# {
#   責務: [_effects: 指定の個体の状態IDの一覧を返します]
#   処理: [1: Sessionの状態を読み、IDを並べます]
#   引数: [
#     application: 戦闘（RefCounted）
#     side: 陣営（String）
#     id: 個体id（String）
#   ]
#   戻り値: [result: 状態IDの配列（Array）]
# }
func _effects(application: RefCounted, side: String, id: String) -> Array:
	var status: Dictionary = application.status({"side": side, "id": id})
	return status["snapshot"]["status_effects"].map(func(effect): return effect if effect is String else effect["id"])


# {
#   責務: [_check_numbers: 終了時ダメージ・素早さ・治療の指定を検査します]
#   処理: [1: 毒6%と出血の順、まひの素早さ、状態IDを指定した治療を照合します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_numbers() -> void:
	var tick := func(hp: int, maximum: int, effects: Array) -> Dictionary:
		return EndTurn.quote_end_turn({"current_hp": hp, "max_hp": maximum, "status_effects": effects})
	_check(tick.call(100, 100, ["poison"])["total"] == 6, "毒は最大HPの6%")
	_check(tick.call(10, 10, ["poison"])["total"] == 1, "毒は最低1")
	_check(tick.call(100, 119, ["poison"])["total"] == 7, "毒は切り捨て")
	_check(tick.call(100, 100, ["poison", {"id": "poison"}])["total"] == 6, "毒は重ならない")
	var both: Dictionary = tick.call(100, 100, ["bleeding", "poison"])
	_check(both["total"] == 8 and both["entries"][0]["id"] == "bleeding", "出血と毒は一覧の順")
	var short: Dictionary = tick.call(3, 100, ["poison", "bleeding"])
	_check(short["total"] == 3 and short["entries"].size() == 1, "HPが尽きたら止まる")
	var stat := func(effects: Array) -> Dictionary:
		return Stats.quote_stats({"defense": 100, "speed": 100, "status_effects": effects})
	_check(stat.call(["paralysis"])["speed"] == 75 and stat.call(["paralysis"])["defense"] == 100, "まひは素早さだけ0.75")
	_check(stat.call(["paralysis", "paralysis"])["speed"] == 75, "まひは重ならない")
	var mixed: Dictionary = stat.call(["paralysis", "bleeding"])
	_check(mixed["speed"] == 67 and mixed["defense"] == 90, "出血とまひは掛け合わせる")
	_check(stat.call(["poison", "sleep"])["speed"] == 100, "毒とねむりは素早さを変えない")
	var cured: Dictionary = Cure.quote_cure(
		{"status_effects": ["poison", "sleep"], "cure_chance": 1.0, "roll": 0.0, "status_id": "sleep"}
	)
	_check(cured["cured"] and cured["remaining_status_effects"] == ["poison"], "指定の状態だけを治す")
	var missing: Dictionary = Cure.quote_cure({"status_effects": ["poison"], "cure_chance": 1.0, "status_id": "sleep"})
	_check(missing["ok"] and not missing["cured"], "指定の状態がなければ治さない")
	_check(not Cure.quote_cure({"status_effects": [], "cure_chance": 1.0, "status_id": 1})["ok"], "不正な指定は拒否")


# {
#   責務: [_check_skills: 追加した3つの特技の振り分け先と、こけだまの習得を検査します]
#   処理: [1: 一覧の振り分けと、覚えるレベルを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_skills() -> void:
	var document: Dictionary = _repository().load_skills()["value"]
	var listed: Array = SkillMenu.usable(document, ["paralysis_needle", "sleep_powder", "poison_powder"])
	var routes: Array = listed.map(func(entry): return [entry["id"], entry["route"], entry["target"], entry["mp_cost"]])
	_check(
		(
			routes
			== [
				["paralysis_needle", "status_physical", "enemy", 3],
				["sleep_powder", "status", "enemy", 4],
				["poison_powder", "status", "enemy", 3],
			]
		),
		"特技の振り分け: " + str(routes)
	)
	for pair in [[3, []], [4, ["poison_powder"]], [7, ["poison_powder", "sleep_powder"]]]:
		var application := _battle(["slime", 5], ["kokedama", pair[0]])
		var learned: Array = application.learned_skill_ids({"side": "enemies", "id": "e1"})
		var powders: Array = learned.filter(func(id): return id in ["poison_powder", "sleep_powder"])
		_check(powders == pair[1], "こけだまLv%dの習得: %s" % [pair[0], str(learned)])


# {
#   責務: [_member: 耐性を指定した戦闘参加者の開始情報を作ります]
#   処理: [1: 固定の能力値と習得を組み立てます]
#   引数: [
#     id: 個体id（String）
#     resistances: 状態耐性（Dictionary）
#   ]
#   戻り値: [result: snapshot・skill_idsなどを持つ辞書（Dictionary）]
# }
func _member(id: String, resistances: Dictionary = {}) -> Dictionary:
	return {
		"snapshot":
		{
			"identity": {"id": id, "species_id": "slime", "name": id},
			"stats": {"hp": 100, "mp": 50, "attack": 10, "defense": 5, "magic": 5, "speed": 5},
			"hp": 100,
			"mp": 50,
			"fled": false,
			"alive": true,
		},
		"skill_ids": ["sleep_powder"],
		"equipment": {},
		"status_resistances": resistances,
	}


# {
#   責務: [_check_resistance_levels: 耐性の段階ごとの付く確率と境目、重ならないことを検査します]
#   処理: [1: 段階ごとに確率の直前と同値の判定値で実行し、付与の有無とMPを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_resistance_levels() -> void:
	var document: Dictionary = _repository().load_skills()["value"]
	var chances := {"very_weak": 0.9, "weak": 0.75, "normal": 0.6, "resist": 0.45, "strong": 0.3, "immune": 0.0}
	for level: String in chances:
		var chance: float = chances[level]
		for below in [true, false]:
			var teams := {"allies": [_member("a")], "enemies": [_member("e", {"sleep": level})]}
			var session = Session.new()
			session.start_with_statuses(
				[teams["allies"][0]["snapshot"]],
				[teams["enemies"][0]["snapshot"]],
				{"allies": {"a": []}, "enemies": {"e": []}}
			)
			var action = StatusSkill.new(session)
			_check(action.start(teams, document)["ok"], "特技を構築できる")
			session.begin_round([{"side": "allies", "id": "a"}, {"side": "enemies", "id": "e"}])
			var ticket: Dictionary = session.next_actor()["pending"]["ticket"]
			var target := {"side": "enemies", "id": "e"}
			var preview: Dictionary = action.preview_status(ticket["actor"], "sleep_powder", target)
			_check(preview["ok"] and is_equal_approx(preview["apply_chance"], chance), "%sの確率: %s" % [level, str(preview)])
			var roll: float = maxf(0.0, chance - 0.0001) if below else minf(chance, 0.9999)
			var result: Dictionary = action.resolve(
				{"ticket": ticket, "target": target, "skill_id": "sleep_powder", "status_roll": roll}
			)
			_check(result["ok"] and result["executed"] and result["spent_mp"] == 4, "%sの実行: %s" % [level, str(result)])
			var expected: bool = below and chance > 0.0
			_check(result["applied_status"]["applied"] == expected, "%sの境目 below=%s" % [level, below])
			if expected:
				var again: Dictionary = action.preview_status(ticket["actor"], "sleep_powder", target)
				_check(again["apply_chance"] == 0.0 and again["outcome"] == "already_present", "同じ状態は重ならない")


# {
#   責務: [_check_wake_boundary: 目覚めの確率2/3の境目と、番が使い終わることを検査します]
#   処理: [1: 境目の前後の判定値でrest_turnを呼びます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_wake_boundary() -> void:
	for pair in [[0.6666, true], [0.6667, false]]:
		var application := _battle(["slime", 30], ["slime", 5], ["poison", "paralysis", "sleep"])
		var ticket: Dictionary = application.next_actor()["pending"]["ticket"]
		_check(application.blocking_status(ticket["actor"]) == "sleep", "まひよりねむりを先に判定する")
		var result: Dictionary = application.rest_turn(ticket, "sleep", pair[0])
		_check(result["ok"] and result["executed"] and result["woke"] == pair[1], "目覚めの境目 %s" % str(pair))
		var left: Array = _effects(application, "allies", "a1")
		_check(left == (["poison", "paralysis"] if pair[1] else ["poison", "paralysis", "sleep"]), "残る状態: " + str(left))
		var step: Dictionary = application.next_actor()
		_check(step["pending"]["ticket"]["actor"]["side"] == "enemies", "休んだ番は使い終わる")
	var plain := _battle(["slime", 30], ["slime", 5], ["poison", "bleeding"])
	_check(plain.blocking_status({"side": "allies", "id": "a1"}) == "", "毒と出血は番を止めない")


# {
#   責務: [_check_invalid_wake_roll: ねむりの目覚め判定が不正な値の時、予約を残さず拒否し、正しい値で続けられることを検査します]
#   処理: [1: NaN・INF・負・1.0を渡し、拒否理由と残存状態を確かめる  2: 同じ予約を正しい判定値で使い、番が進むことを確かめる]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_invalid_wake_roll() -> void:
	for bad in [NAN, INF, -INF, -0.001, 1.0]:
		var application := _battle(["slime", 30], ["slime", 5], ["sleep"])
		var ticket: Dictionary = application.next_actor()["pending"]["ticket"]
		var rejected: Dictionary = application.rest_turn(ticket, "sleep", bad)
		_check(rejected == {"ok": false, "reason": "invalid_cure_roll"}, "不正な判定値を拒否する: " + str(bad))
		_check(_effects(application, "allies", "a1") == ["sleep"], "拒否後も状態を変えない: " + str(bad))
		var result: Dictionary = application.rest_turn(ticket, "sleep", 0.5)
		_check(result["ok"] and result["executed"] and result["woke"], "拒否後も予約が残らず正しい値で続けられる: " + str(bad))
		_check(_effects(application, "allies", "a1") == [], "正しい判定値で目を覚ます: " + str(bad))


# {
#   責務: [_check_unremovable_sleep: 解除できない眠りが番を止めないことを、まひや普通の眠りとの比較で検査します]
#   処理: [1: 解除不可のみ・解除不可とまひ・普通の眠りの3通りで番の判定を確かめる]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_unremovable_sleep() -> void:
	var hidden := {"id": "sleep", "removable": false}
	var cases := [
		[[hidden], ""],
		[[hidden, "paralysis"], "paralysis"],
		[["sleep"], "sleep"],
	]
	for entry in cases:
		var application := _battle(["slime", 30], ["slime", 5], entry[0])
		var actor := {"side": "allies", "id": "a1"}
		_check(
			application.blocking_status(actor) == entry[1], "番の判定 %s: %s" % [str(entry[0]), application.blocking_status(actor)]
		)


# {
#   責務: [_check_enemy_choice: こけだまが状態の特技を選び、付かない相手には使わないことを検査します]
#   処理: [1: 野生と同じ性格で乱数の種を変えて選び、状態のある相手と耐性のある相手では選ばないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_enemy_choice() -> void:
	var document: Dictionary = _repository().load_skills()["value"]
	var cases := [["slime", []], ["slime", ["poison"]], ["ghost", []], ["slime", ["poison", "sleep"]]]
	var counts: Array = []
	for case: Array in cases:
		var application := _battle([case[0], 9], ["kokedama", 9], case[1])
		var first: Dictionary = application.next_actor()["pending"]["ticket"]
		if first["actor"]["side"] == "allies":
			application.resolve_basic_defend({"ticket": first, "skill_id": "defend"})
		var ticket: Dictionary = application.next_actor()["pending"]["ticket"]
		var random := RandomNumberGenerator.new()
		random.seed = 7
		var picked := {}
		var ai: Dictionary = _record("e1", "kokedama", 9)["ai"]
		for _index in 600:
			var chosen: String = EnemyAction.choose(
				application.snapshot(), ticket, application, ai, document, false, func() -> float: return random.randf()
			)
			picked[chosen] = picked.get(chosen, 0) + 1
		counts.append(picked)
	_check(counts[0].get("poison_powder", 0) > 0 and counts[0].get("sleep_powder", 0) > 0, "両方を選ぶことがある: " + str(counts[0]))
	_check(counts[1].get("poison_powder", 0) == 0 and counts[1].get("sleep_powder", 0) > 0, "毒の相手に毒を使わない: " + str(counts[1]))
	_check(counts[2].get("poison_powder", 0) == 0 and counts[2].get("sleep_powder", 0) > 0, "効かない相手に使わない: " + str(counts[2]))
	_check(
		counts[3].get("poison_powder", 0) == 0 and counts[3].get("sleep_powder", 0) == 0, "両方かかった相手には使わない: " + str(counts[3])
	)


# {
#   責務: [_check_no_status_battle: 状態の特技を誰も持たない戦闘が、状態なしのまま乱数を余分に引かないことを検査します]
#   処理: [1: 通常の開始口で始め、状態を持たないこと、番を止めないこと、最初の入力待ちまで乱数を引かないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_no_status_battle() -> void:
	_value = 0.0
	var application = Application.new(_repository())
	var order := [{"side": "allies", "id": "a1"}, {"side": "enemies", "id": "e1"}]
	var started: Dictionary = application.start_for_play([_record("a1", "ghost", 30)], [_record("e1", "ghost", 1)], order)
	_check(started["ok"], "通常の戦闘を開始できる: " + str(started.get("reason", "")))
	_check(not application.status({"side": "allies", "id": "a1"})["ok"], "状態を持たない戦闘になる")
	_check(application.blocking_status({"side": "allies", "id": "a1"}) == "", "番を止めない")
	var events: Array = []
	var scene := _scene(application, events)
	_check(_roll_count == 0 and not scene.view.command_buttons.is_empty(), "乱数を引かずに入力を待つ: %d" % _roll_count)
	scene.queue_free()


# {
#   責務: [_check_paralysis_scene: まひの25%の境目と、味方・敵が動けなくても最後まで進むことを検査します]
#   処理: [1: 判定値の前後で入力待ちかを確認し、敵の行動選択を呼ばないことと決着を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_paralysis_scene() -> void:
	_value = 0.25
	var events: Array = []
	var scene := _scene(_battle(["slime", 5], ["slime", 5], ["paralysis"]), events)
	_check(not scene.view.command_buttons.is_empty() and not _log(scene).contains("まひして"), "25%の同値は動ける")
	scene.queue_free()
	_value = 0.2499
	events = []
	scene = _scene(_battle(["slime", 5], ["slime", 5], ["paralysis"]), events)
	_check(events == ["finished:enemies"], "味方が動けなくても決着する: " + str(events))
	_check(_log(scene).contains("はまひして動けない"), "まひの文")
	scene.queue_free()
	events = []
	scene = _scene(_battle(["slime", 9], ["slime", 1], [], ["paralysis"]), events)
	_value = 0.2
	await _fight_to_end(scene, events)
	_check(events == ["finished:allies"] and _enemy_calls == 0, "動けない敵は行動を選ばない: %s %d" % [str(events), _enemy_calls])
	scene.queue_free()


# {
#   責務: [_check_sleep_scene: ねむった味方と敵の番が進み、目を覚ますことを検査します]
#   処理: [1: 目覚める判定値と目覚めない判定値で、ログと決着を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_sleep_scene() -> void:
	_value = 0.5
	var events: Array = []
	var application := _battle(["slime", 5], ["slime", 5], ["sleep"], ["sleep"])
	var scene := _scene(application, events)
	_check(_log(scene).contains("眠っていて動けない") and _log(scene).contains("目を覚ました"), "ねむりの文")
	_check(not scene.view.command_buttons.is_empty() and _enemy_calls == 0, "両方眠っても入力待ちへ進む")
	_check(_effects(application, "allies", "a1") == [] and _effects(application, "enemies", "e1") == [], "目を覚ます")
	scene.queue_free()
	_value = 0.9
	events = []
	scene = _scene(_battle(["slime", 5], ["slime", 5], ["sleep"]), events)
	_check(events == ["finished:enemies"], "味方が眠り続けても決着する: " + str(events))
	scene.queue_free()
	events = []
	scene = _scene(_battle(["slime", 9], ["slime", 1], [], ["sleep"]), events)
	await _fight_to_end(scene, events)
	_check(events == ["finished:allies"] and _enemy_calls == 0, "敵が眠り続けても決着する: " + str(events))
	scene.queue_free()


# {
#   責務: [_check_redraw: 同じ番を描き直しても、まひを二度判定しないことを検査します]
#   処理: [1: 特技や道具の一覧から戻り、進行を呼び直しても乱数の回数が増えないことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_redraw() -> void:
	_value = 0.9
	var events: Array = []
	var scene := _scene(_battle(["slime", 5], ["kokedama", 5], ["paralysis"]), events)
	var before := _roll_count
	_check(before == 1, "まひの判定は1回: %d" % before)
	await process_frame
	scene._advance()
	await process_frame
	_value = 0.0
	scene._advance()
	await process_frame
	_check(_roll_count == before and not _log(scene).contains("まひして"), "描き直しで判定し直さない")
	scene.queue_free()


# {
#   責務: [_check_poison_defeat: 毒で倒れた時の勝敗と文を検査します]
#   処理: [1: HPを1にした敵と味方で、ラウンドの終わりの決着を確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_poison_defeat() -> void:
	_value = 0.5
	for case in [["enemies", "finished:allies"], ["allies", "finished:enemies"]]:
		var side: String = case[0]
		var statuses: Array = [["poison"] if side == "allies" else [], ["poison"] if side == "enemies" else ["sleep"]]
		var application := _battle(["slime", 30], ["slime", 30], statuses[0], statuses[1])
		var id := "a1" if side == "allies" else "e1"
		var member: Dictionary = application.snapshot()["teams"][side][0]
		application._session.take_damage({"side": side, "id": id}, int(member["hp"]) - 1)
		var events: Array = []
		var scene := _scene(application, events)
		# 敵はぼうぎょではなくこうげきするため、味方を倒さないようにレベルを同じにして1回だけ進めます。
		await _press(scene, "ぼうぎょ")
		_check(events == [case[1]], "毒で決着する %s: %s" % [side, str(events)])
		_check(_log(scene).contains("は毒で1のダメージ"), "毒の文: " + _log(scene))
		scene.queue_free()


# {
#   責務: [_check_status_skill_scene: 画面から状態の特技を使い、付いた時と効かない時の文と表示を検査します]
#   処理: [1: 一時内容のスライムが覚えた特技を、普通の相手と耐性のある相手へ使います]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_status_skill_scene() -> void:
	_value = 0.1
	for case in [["slime", "は毒になった", ["poison"]], ["ghost", "には効かなかった", []]]:
		var application := _battle(["slime", 9], [case[0], 9])
		var events: Array = []
		var scene := _scene(application, events)
		var mp: int = application.snapshot()["teams"]["allies"][0]["mp"]
		await _press(scene, "とくぎ")
		_check(await _press(scene, "どくのこな"), "どくのこなを選べる")
		_check(_log(scene).contains(case[1]), "%sへの文: %s" % [case[0], _log(scene)])
		_check(_effects(application, "enemies", "e1") == case[2], "%sの状態" % case[0])
		_check(application.snapshot()["teams"]["allies"][0]["mp"] == mp - 3, "MPを使う")
		if not case[2].is_empty():
			var shown := false
			for label: Label in scene.view.enemy_cards[0].find_children("*", "Label", true, false):
				shown = shown or label.text == "毒"
			_check(shown, "敵の状態名を表示する")
			await _press(scene, "とくぎ")
			await _press(scene, "しびれ針")
			_check(_effects(application, "enemies", "e1") == ["poison", "paralysis"], "しびれ針でまひ: " + _log(scene))
		scene.queue_free()
