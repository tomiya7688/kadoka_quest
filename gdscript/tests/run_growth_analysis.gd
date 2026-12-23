# {
#   責務: [run_growth_analysis: 開発者専用のheadless入口です。経験値の設定から、曲線とレベルごとの成長の速さを表にしてJSONへ書き出します。正規dataは書き換えません]
#   フィールド: []
# }
extends SceneTree
## 使い方: godot --headless --path gdscript --script res://tests/run_growth_analysis.gd -- --output=out.json

const Rules = preload("res://engine/experience_rules.gd")
const Repository = preload("res://data/content_repository.gd")
const RESULT_PREFIX := "KADOKA_GROWTH_RESULT="
const CURVES := ["very_easy", "easy", "normal", "hard"]
const LEVELS := [1, 5, 10, 20, 30, 50, 70, 99]
const SPANS := [[1, 10], [10, 20], [20, 50], [50, 100]]
const METAL_SPECIES := "metal_slime"


# {
#   責務: [_initialize: 表を作り、--outputまたは既定の reports/growth_report.json へ書いて終了します]
#   処理: [
#     1: 不明な引数、読めない設定、正規data配下への出力は終了コード2で拒否します
#     2: 表のJSONを書き出し、書出しに失敗すれば終了コード3、成功なら0で終了します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if root.is_empty():
		root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var output := root.path_join("reports/growth_report.json")
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--output="):
			printerr("unknown option: " + argument)
			quit(2)
			return
		output = argument.trim_prefix("--output=")
	var repository = Repository.new(root)
	var checked: Dictionary = Rules.validate(repository.load_experience())
	var metal: Dictionary = repository.load_species(METAL_SPECIES)
	if not checked["ok"] or metal.is_empty():
		printerr("growth analysis rejected: " + str(checked.get("message", repository.last_error)))
		quit(2)
		return
	var data_root := ProjectSettings.globalize_path(root.path_join("data")).simplify_path().to_lower()
	if ProjectSettings.globalize_path(output).replace("\\", "/").simplify_path().to_lower().begins_with(data_root + "/"):
		printerr("output must not be under canonical data: " + output)
		quit(2)
		return
	var report := _report(checked["rules"], metal.get("experience_reward"))
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(report, "  ", false)):
		printerr("cannot write: " + output)
		quit(3)
		return
	file.close()
	print(RESULT_PREFIX + JSON.stringify({"output": output, "rows": report["levels"].size()}))
	quit(0)


# {
#   責務: [_report: 曲線×レベルの表と、区間ごとの累積を作ります]
#   処理: [
#     1: 各行に必要経験値、同じレベルの通常敵1体の経験値、必要な戦闘数、メタルスライム1体の経験値と倍率を入れます
#     2: 区間ごとに、同じレベルの通常敵と戦い続けた時の必要経験値の合計と戦闘数を数えます
#   ]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     metal_reward: メタルスライムのexperience_reward（Variant）
#   ]
#   戻り値: [result: levelsとspansを持つ辞書（Dictionary）]
# }
func _report(rules: Dictionary, metal_reward: Variant) -> Dictionary:
	var rows: Array = []
	var spans: Array = []
	for curve: String in CURVES:
		for level: int in LEVELS:
			var normal: int = Rules.battle_total(rules, [{"level": level, "reward": null}])
			var metal: int = Rules.battle_total(rules, [{"level": level, "reward": metal_reward}])
			var need: int = Rules.required(rules, level, curve)
			(
				rows
				. append(
					{
						"curve": curve,
						"level": level,
						"required": need,
						"normal_experience": normal,
						"battles": ceili(float(need) / normal),
						"metal_experience": metal,
						"metal_ratio": snappedf(float(metal) / normal, 0.01),
					}
				)
			)
		for span: Array in SPANS:
			spans.append(_span(rules, curve, span[0], span[1]))
	return {"levels": rows, "spans": spans}


# {
#   責務: [_span: 区間の始めのレベルから終わりのレベルまでの累積の必要経験値と戦闘数を数えます]
#   処理: [1: 余りを持ち越しながら、味方と同じレベルの通常敵1体との戦闘を、終わりのレベルに届くまで数えます]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#     curve: 曲線の名前（String）
#     from_level: 始めのレベル（int）
#     to_level: 終わりのレベル（int）
#   ]
#   戻り値: [result: curve・from・to・required・battlesを持つ辞書（Dictionary）]
# }
func _span(rules: Dictionary, curve: String, from_level: int, to_level: int) -> Dictionary:
	var total := 0
	for level in range(from_level, to_level):
		total += Rules.required(rules, level, curve)
	var state := {"level": from_level, "experience": 0}
	var battles := 0
	while state["level"] < to_level:
		var gained: int = Rules.battle_total(rules, [{"level": state["level"], "reward": null}])
		state = Rules.apply(rules, state["level"], state["experience"], gained, curve)
		battles += 1
	return {"curve": curve, "from": from_level, "to": to_level, "required": total, "battles": battles}
