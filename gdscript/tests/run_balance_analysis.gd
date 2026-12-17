# {
#   責務: [run_balance_analysis: 開発者専用のheadless入口です。引数で受けた設定でバランス分析を実行し、結果のJSONをファイルへ書き出します。正規dataは書き換えません]
#   フィールド: []
# }
extends SceneTree
## 使い方: godot --headless --path gdscript --script res://tests/run_balance_analysis.gd -- --levels=1,25 --battles=20 --seed=1 --max-rounds=80 --species=slime,hero --output=out.json

const Analysis = preload("res://application/balance_analysis.gd")
const Contract = preload("res://engine/balance_analysis_contract.gd")
const RESULT_PREFIX := "KADOKA_BALANCE_RESULT="


# {
#   責務: [_initialize: 引数を解釈して分析を実行し、JSONを出力して終了します]
#   処理: [
#     1: --key=value形式の引数から設定を作り、不正な数値は拒否します
#     2: 分析を実行し、成功ならJSONを--outputまたは既定の reports/balance_report.json へ書きます
#     3: 終了コードは成功0、設定・分析の拒否は2、書出し失敗は3です
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	var options := _parse(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(str(options["error"]))
		quit(2)
		return
	var root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if root.is_empty():
		root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var started := Time.get_ticks_msec()
	var analysis = Analysis.new(root)
	var result: Dictionary = analysis.analyze(
		options["species"], options["levels"], options["battles"], options["seed"], options["max_rounds"]
	)
	if not result["ok"]:
		printerr("balance analysis rejected: " + str(result.get("reason", "unknown")))
		quit(2)
		return
	var output: String = options["output"] if options.has("output") else root.path_join("reports/balance_report.json")
	# 正規data配下への出力は、種族定義を上書きするため書込み前に拒否します。
	if _is_under_canonical_data(output, root):
		printerr("output must not be under canonical data: " + output)
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		printerr("cannot write: " + output)
		quit(3)
		return
	# 書込みの成否を確認し、失敗時もファイルを閉じてから非0で終了します。
	var stored := file.store_string(JSON.stringify(result["report"], "  ", false))
	file.close()
	if not stored:
		printerr("write failed: " + output)
		quit(3)
		return
	print(
		(
			RESULT_PREFIX
			+ JSON.stringify(
				{
					"output": output,
					"elapsed_ms": Time.get_ticks_msec() - started,
					"matchups": result["report"]["matchups"].size()
				}
			)
		)
	)
	quit(0)


# {
#   責務: [_is_under_canonical_data: 出力先が正規data（基準ディレクトリのdata/）配下かを判定します]
#   処理: [
#     1: 出力先と基準のdata/を絶対パスへ変換し、区切りを/にそろえて簡約化し小文字にします
#     2: 出力先がdata/そのもの、またはその配下なら真にします
#   ]
#   引数: [
#     output: 出力先パス（String）
#     root: data/を含む基準ディレクトリ（String）
#   ]
#   戻り値: [result: 正規data配下ならtrue（bool）]
# }
func _is_under_canonical_data(output: String, root: String) -> bool:
	var data_dir := _normalize(root.path_join("data"))
	var target := _normalize(output)
	# 比較できない（空文字）時は安全側に倒し、正規data配下として拒否する
	if data_dir.is_empty() or target.is_empty():
		return true
	return target == data_dir or target.begins_with(data_dir + "/")


# {
#   責務: [_normalize: パスを絶対パス・/区切り・簡約化・小文字へそろえます（Windowsの大小文字差を無視するため）]
#   処理: [1: res://・user://だけglobalizeし、それ以外はそのまま使います 2: 相対パスはFileAccessと同じプロセスの現在ディレクトリを前置します 3: 現在ディレクトリを取得できない時は空文字を返します 4: 簡約化して小文字にします]
#   引数: [path: 正規化するパス（String）]
#   戻り値: [result: 比較用に正規化したパス。取得できない時は空文字（String）]
# }
func _normalize(path: String) -> String:
	var absolute := path
	if path.begins_with("res://") or path.begins_with("user://"):
		absolute = ProjectSettings.globalize_path(path)
	absolute = absolute.replace("\\", "/")
	if not absolute.is_absolute_path():
		var directory := DirAccess.open(".")
		if directory == null:
			return ""
		absolute = directory.get_current_dir().replace("\\", "/").path_join(absolute)
	return absolute.simplify_path().trim_suffix("/").to_lower()


# {
#   責務: [_parse: --key=value形式の引数を、既定値つきの設定へ変換します]
#   処理: [1: levels（重複除去・昇順）・battles・seed・max-rounds・species・outputを読み、数値でない値や不明な引数はerrorにします]
#   引数: [arguments: -- の後ろの引数（PackedStringArray）]
#   戻り値: [result: levels・battles・seed・max_rounds・species・outputを持つ辞書、またはerror（Dictionary）]
# }
func _parse(arguments: PackedStringArray) -> Dictionary:
	var options := {
		"levels": Contract.DEFAULT_LEVELS.duplicate(),
		"battles": Contract.DEFAULT_BATTLES,
		"seed": Contract.DEFAULT_SEED,
		"max_rounds": Contract.DEFAULT_MAX_ROUNDS,
		"species": []
	}
	for argument: String in arguments:
		if not argument.begins_with("--") or not argument.contains("="):
			return {"error": "invalid argument: " + argument}
		var name := argument.get_slice("=", 0).trim_prefix("--")
		var value := argument.substr(argument.find("=") + 1)
		match name:
			"levels":
				var levels: Array = []
				for part: String in value.split(",", false):
					if not part.is_valid_int():
						return {"error": "invalid levels: " + value}
					levels.append(part.to_int())
				# Python版のsorted(set(...))に合わせ、重複を除いて昇順にします。
				levels.sort()
				var unique_levels: Array = []
				for level: int in levels:
					if unique_levels.is_empty() or unique_levels[-1] != level:
						unique_levels.append(level)
				options["levels"] = unique_levels
			"battles", "seed", "max-rounds":
				if not value.is_valid_int():
					return {"error": "invalid %s: %s" % [name, value]}
				options[name.replace("-", "_")] = value.to_int()
			"species":
				options["species"] = Array(value.split(",", false))
			"output":
				options["output"] = value
			_:
				return {"error": "unknown option: " + name}
	return options
