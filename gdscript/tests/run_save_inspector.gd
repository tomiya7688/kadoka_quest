# {
#   責務: [run_save_inspector: 開発者専用のheadless入口です。指定したセーブを読むだけで整合性検査し、結果のJSONを標準出力へ書きます。セーブは書き換えません]
#   フィールド: []
# }
extends SceneTree
## 使い方: godot --headless --path gdscript --script res://tests/run_save_inspector.gd -- --save=default [--save-root=PATH]

const Inspector = preload("res://application/save_inspector.gd")
const FieldSave = preload("res://data/field_save_store.gd")
const Contract = preload("res://engine/save_check_contract.gd")
const RESULT_PREFIX := "KADOKA_SAVE_CHECK_RESULT="


# {
#   責務: [_initialize: 引数を解釈して1つのセーブを検査し、結果のJSONを出力して終了します]
#   処理: [
#     1: --key=value形式の引数を読み、--saveが無い・不明な引数があれば終了コード2で止めます
#     2: 基準ディレクトリはKADOKA_CONTENT_ROOT、無ければリポジトリ直下とし、セーブ保存先は--save-root、無ければ既定の保存先を使います
#     3: セーブが無い・名前が不正な時は終了コード2、検査できた時は結果JSONを出し、errorの有無で終了コード0か1にします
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
	var save_root: String = options["save_root"] if options.has("save_root") else FieldSave.configured_root()
	var inspector = Inspector.new(save_root, root)
	var checked: Dictionary = inspector.inspect(options["save"])
	if not checked["ok"]:
		printerr("save check rejected: " + str(checked.get("message", "unknown")))
		quit(2)
		return
	var summary: Dictionary = checked["result"]
	var report := {
		"ok": summary["ok"],
		"save": options["save"],
		"counts": summary["counts"],
		"issues": summary["issues"],
	}
	print(RESULT_PREFIX + JSON.stringify(report))
	quit(Contract.exit_code(summary))


# {
#   責務: [_parse: --key=value形式の引数を、セーブ名と保存先の設定へ変換します]
#   処理: [
#     1: save（必須）とsave-root（任意）を読み、値が空・不明な引数・--saveの無いものはerrorにします
#   ]
#   引数: [arguments: -- の後ろの引数（PackedStringArray）]
#   戻り値: [result: save・save_rootを持つ辞書、またはerror（Dictionary）]
# }
func _parse(arguments: PackedStringArray) -> Dictionary:
	var options := {}
	for argument: String in arguments:
		if not argument.begins_with("--") or not argument.contains("="):
			return {"error": "invalid argument: " + argument}
		var name := argument.get_slice("=", 0).trim_prefix("--")
		var value := argument.substr(argument.find("=") + 1)
		match name:
			"save":
				options["save"] = value
			"save-root":
				if value.is_empty():
					return {"error": "empty save-root"}
				options["save_root"] = value
			_:
				return {"error": "unknown option: " + name}
	if not options.has("save") or str(options["save"]).is_empty():
		return {"error": "--save is required"}
	return options
