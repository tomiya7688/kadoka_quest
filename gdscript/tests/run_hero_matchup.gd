# {
#   責務: [run_hero_matchup: 開発者専用のheadless入口です。主人公の通常攻撃を固定した1対1を、指定の種族とレベルで指定の回数だけ行い、勝率・主人公の残りHP割合・平均ラウンドをJSONで標準出力へ書きます]
#   フィールド: []
# }
extends SceneTree
## 使い方: KADOKA_CONTENT_ROOT=<worktree> godot --headless --path gdscript --script res://tests/run_hero_matchup.gd -- --hero=hero --spec=kokedama:2,5,9 --battles=100 --seed=1 --max-rounds=80 [--enemy=legacy|attack|skills]
## --enemy: legacy（既定）は従来の分析の選び方、attackは敵が通常攻撃だけ、skillsは戦闘画面と同じ選び方（EnemyAction）で特技も使います。--enemy=skills では、まひ・ねむりの番は休みます（rests）。

const Analysis = preload("res://application/balance_analysis.gd")
const RESULT_PREFIX := "KADOKA_HERO_MATCHUP_RESULT="


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: _runを遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 引数を読み、種族とレベルの組ごとに測定して結果を出力し、終了します]
#   処理: [
#     1: 引数と環境変数を読み、不正なら終了コード2で止めます
#     2: 種族定義を読み込み、各 --spec の種族と各レベルで指定回数の1対1を行います
#     3: 結果をJSON1行として出力し、失敗が無ければ終了コード0で終えます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var options := {"hero": "hero", "specs": [], "battles": 100, "seed": 1, "max_rounds": 80, "enemy": "legacy"}
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--") or not argument.contains("="):
			printerr("不正な引数: " + argument)
			quit(2)
			return
		var name := argument.get_slice("=", 0).trim_prefix("--")
		var value := argument.get_slice("=", 1)
		if name == "hero":
			options["hero"] = value
		elif name == "spec":
			var parts := value.split(":")
			if parts.size() != 2:
				printerr("--specは種族:レベル,レベル,...の形で指定します: " + value)
				quit(2)
				return
			var levels: Array = []
			for text in parts[1].split(","):
				if not text.is_valid_int() or int(text) < 1 or int(text) > 100:
					printerr("レベルは1から100の整数です: " + text)
					quit(2)
					return
				levels.append(int(text))
			options["specs"].append({"species": parts[0], "levels": levels})
		elif name == "enemy":
			if value not in ["legacy", "attack", "skills"]:
				printerr("--enemyはlegacy・attack・skillsのどれかです: " + value)
				quit(2)
				return
			options["enemy"] = value
		elif name in ["battles", "seed", "max-rounds"]:
			if not value.is_valid_int() or int(value) < 1:
				printerr("正の整数を指定してください: " + argument)
				quit(2)
				return
			options[name.replace("-", "_")] = int(value)
		else:
			printerr("知らない引数: " + argument)
			quit(2)
			return
	var root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if root.is_empty():
		printerr("KADOKA_CONTENT_ROOT にデータのあるルートを指定してください")
		quit(2)
		return
	var analysis := Analysis.new(root)
	var choices := {"legacy": "python", "attack": "attack_only", "skills": "production"}
	analysis.set_enemy_choice(choices[options["enemy"]])
	var prepared: Dictionary = analysis.prepare_measure()
	if not prepared["ok"]:
		printerr("種族定義を読めません: " + str(prepared.get("reason", "unknown")))
		quit(2)
		return
	var rows: Array = []
	for spec: Dictionary in options["specs"]:
		for level: int in spec["levels"]:
			rows.append(_measure(analysis, options, spec["species"], level))
	var report := {
		"hero": options["hero"],
		"battles": options["battles"],
		"max_rounds": options["max_rounds"],
		"seed": options["seed"],
		"rows": rows,
	}
	print(RESULT_PREFIX + JSON.stringify(report))
	quit(0)


# {
#   責務: [_measure: 主人公と対象種族の1対1を、指定レベルで指定回数だけ行い、集計を返します]
#   処理: [
#     1: 戦闘ごとにseedを変えて、主人公の通常攻撃を固定した1戦を行います
#     2: 勝ち・負け・引分・失敗の数と、主人公の残りHP割合・ラウンド数の合計を数えます
#     3: 勝率と平均を求めます。失敗した戦闘は勝率の分母に入れず、件数を別に出します
#   ]
#   引数: [
#     analysis: 分析の取得先（Analysis）
#     options: 引数で決めた設定（Dictionary）
#     species_id: 対象の種族ID（String）
#     level: レベル（int）
#   ]
#   戻り値: [result: 集計の行（Dictionary）]
# }
func _measure(analysis: RefCounted, options: Dictionary, species_id: String, level: int) -> Dictionary:
	var hero: String = options["hero"]
	var wins := 0
	var losses := 0
	var draws := 0
	var failed := 0
	var hp_sum := 0.0
	var rounds_sum := 0
	var uses := {}
	var rests := {"allies": 0, "enemies": 0}
	for index in options["battles"]:
		var battle_seed: int = options["seed"] * 1000003 + level * 1009 + index
		var outcome: Dictionary = analysis.measure_fight(hero, species_id, level, battle_seed, options["max_rounds"])
		if not outcome["ok"]:
			failed += 1
			continue
		if outcome["winner"] == hero:
			wins += 1
		elif outcome["winner"] == "":
			draws += 1
		else:
			losses += 1
		hp_sum += float(outcome["left_hp_ratio"])
		rounds_sum += int(outcome["rounds"])
		var fought_rests: Dictionary = analysis.last_rests()
		for side: String in fought_rests:
			rests[side] = int(rests[side]) + int(fought_rests[side])
		var fought_uses: Dictionary = analysis.last_enemy_uses()
		for skill_id: String in fought_uses:
			uses[skill_id] = int(uses.get(skill_id, 0)) + int(fought_uses[skill_id])
	var counted: int = int(options["battles"]) - failed
	return {
		"species": species_id,
		"level": level,
		"battles": counted,
		"wins": wins,
		"losses": losses,
		"draws": draws,
		"failed": failed,
		"win_rate": float(wins) / counted if counted > 0 else 0.0,
		"hero_hp_ratio_avg": hp_sum / counted if counted > 0 else 0.0,
		"rounds_avg": float(rounds_sum) / counted if counted > 0 else 0.0,
		"enemy_uses": uses,
		"rests": rests,
	}
