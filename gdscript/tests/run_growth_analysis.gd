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
#     1: 不明な引数、読めない設定、通常の敵の経験値が0以下になる設定、正規data配下への出力は終了コード2で拒否します
#     2: 出力先を絶対パスへ直してから正規data配下かを比べ、表のJSONを書き出します。書出しに失敗すれば終了コード3、成功なら0で終了します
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
	# 0以下のまま進むと、割り算と戦闘数えが終わらないため、開始時に拒否する
	var zero_level := _zero_reward_level(checked["rules"])
	if zero_level > 0:
		printerr("growth analysis rejected: 通常の敵の経験値が0以下です（Lv%d）" % zero_level)
		quit(2)
		return
	# 比較と書込みに同じ絶対パスを使い、相対パスで正規dataを指しても見逃さないようにする
	var target := _absolute_path(output)
	if target.is_empty() or _is_under_canonical_data(target, root):
		printerr("output must not be under canonical data: " + output)
		quit(2)
		return
	var report := _report(checked["rules"], metal.get("experience_reward"))
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(report, "  ", false)):
		printerr("cannot write: " + target)
		quit(3)
		return
	file.close()
	print(RESULT_PREFIX + JSON.stringify({"output": output, "rows": report["levels"].size()}))
	quit(0)


# {
#   責務: [_zero_reward_level: 報酬を持たない通常の敵1体の経験値が0以下になる最初のレベルを探します]
#   処理: [
#     1: Lv1からLv99まで（分析で使う全レベル）、通常の敵1体の経験値を調べます
#     2: 0以下のレベルが見つかれば、その最初のレベルを返します
#   ]
#   引数: [
#     rules: validate済みの設定（Dictionary）
#   ]
#   戻り値: [result: 通常の経験値が0以下の最初のレベル。無ければ0（int）]
# }
func _zero_reward_level(rules: Dictionary) -> int:
	for level in range(1, Rules.MAX_LEVEL):
		if Rules.battle_total(rules, [{"level": level, "reward": null}]) <= 0:
			return level
	return 0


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


# {
#   責務: [_absolute_path: 出力先を、比較と書込みに使う絶対パスへ直します]
#   処理: [
#     1: res://・user://だけglobalizeし、区切りを/にそろえます
#     2: 相対パスはFileAccessと同じ現在ディレクトリを前置し、簡約化します（..を解決し、大文字小文字は変えません）
#     3: 現在ディレクトリを取得できない時は空文字を返します
#   ]
#   引数: [
#     path: 出力先のパス（String）
#   ]
#   戻り値: [result: 絶対パス（String）。取得できない時は空文字（String）]
# }
func _absolute_path(path: String) -> String:
	var absolute := path
	if path.begins_with("res://") or path.begins_with("user://"):
		absolute = ProjectSettings.globalize_path(path)
	absolute = absolute.replace("\\", "/")
	if not absolute.is_absolute_path():
		var directory := DirAccess.open(".")
		if directory == null:
			return ""
		absolute = directory.get_current_dir().replace("\\", "/").path_join(absolute)
	return absolute.simplify_path().trim_suffix("/")


# {
#   責務: [_is_under_canonical_data: 出力先が正規data（基準ディレクトリのdata/）そのものか配下かを判定します]
#   処理: [
#     1: 基準のdata/を絶対パスにし、出力先と合わせて小文字にして比べます（Windowsの大小文字差を無視するため）
#     2: 出力先がdata/と同じか、その配下なら真にします
#     3: 比較できない（空文字）時は安全側に倒し、真にします
#   ]
#   引数: [
#     target: 絶対パスにした出力先（String）
#     root: data/を含む基準ディレクトリ（String）
#   ]
#   戻り値: [result: 正規data配下、または判定できない時はtrue（bool）]
# }
func _is_under_canonical_data(target: String, root: String) -> bool:
	var data_dir := _absolute_path(root.path_join("data")).to_lower()
	var normalized := target.to_lower()
	if data_dir.is_empty() or normalized.is_empty():
		return true
	return normalized == data_dir or normalized.begins_with(data_dir + "/")
