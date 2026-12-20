# {
#   責務: [run_drop_table_probe: ドロップ表の読込・不正な行の無視・読めない場合の空の表を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

const DropTable = preload("res://engine/drop_table.gd")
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
#   責務: [_run: 実ファイル・不正な行・無いファイル・壊れたJSONを検査し、結果をBase64のJSONで出力します]
#   処理: [
#     1: 引数のコンテンツ直下の実ファイルで、slimeの表がりんご30%になることを確認します
#     2: 不正な行と不正な種族を含む文書で、正しい行だけが残ることを確認します
#     3: 無いファイルと壊れたJSONで、空の表が返ることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.is_empty():
		push_error("引数にコンテンツのルートを渡してください")
		quit(1)
		return
	_check_real_file(user_args[0])
	_check_malformed_rows()
	_check_unreadable_files()
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_DROP_TABLE_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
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
#   責務: [_check_real_file: 実際のdrops.jsonを読み、slimeがりんご30%で固定の報酬が無いことを確認します]
#   処理: [1: 引数のルートのdata/items/drops.jsonを読みます 2: 種族・道具・確率・固定の報酬を確認します]
#   引数: [root: コンテンツのルート（String）]
#   戻り値: [result: なし（void）]
# }
func _check_real_file(root: String) -> void:
	var loaded: Dictionary = DropTable.load_file(root.path_join(DropTable.DROPS_PATH))
	var tables: Dictionary = loaded["tables"]
	_check(tables.keys() == ["slime"], "実ファイルの種族はslimeだけ: " + str(tables.keys()))
	var rows: Array = tables.get("slime", [])
	_check(rows.size() == 1, "slimeの行は1件")
	if rows.size() == 1:
		_check(rows[0]["item_id"] == "apple", "slimeの道具はapple")
		_check(is_equal_approx(rows[0]["chance"], 0.3), "slimeの確率は0.3")
	_check(loaded["fixed"] == [], "実ファイルの固定の報酬は空")


# {
#   責務: [_check_malformed_rows: 不正な行と不正な種族が無視され、正しい行だけが残ることを確認します]
#   処理: [1: 不正な行を含む文書を解析し、残った表と固定の報酬を比べます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_malformed_rows() -> void:
	var document := {
		"tables":
		{
			"slime":
			[
				{"item_id": "", "chance": 0.5},
				{"item_id": "apple", "chance": 0},
				{"item_id": "apple", "chance": -1.0},
				"apple",
				{"item_id": "pear", "chance": "1"},
				{"item_id": "apple", "chance": 0.2},
			],
			"bad": "not-an-array",
		},
		"fixed": [{"item_id": "pear", "amount": 0}, {"item_id": "pear", "amount": 2}, "pear"],
	}
	var parsed: Dictionary = DropTable.parse(document)
	_check(parsed["tables"] == {"slime": [{"item_id": "apple", "chance": 0.2}]}, "不正な行を除いた表になる: " + str(parsed["tables"]))
	_check(parsed["fixed"] == [{"item_id": "pear", "amount": 2}], "不正な固定の報酬を除く: " + str(parsed["fixed"]))


# {
#   責務: [_check_unreadable_files: 無いファイルと壊れたJSONのどちらも、空の表と空の固定の報酬を返すことを確認します]
#   処理: [
#     1: 存在しないパスを読み、空の表と空の固定の報酬になることを確認します
#     2: 壊れたJSONを書き込んで読み、同じ空の結果になることを確認します
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_unreadable_files() -> void:
	var missing: Dictionary = DropTable.load_file("res://no_such_drops.json")
	_check(missing == {"tables": {}, "fixed": []}, "無いファイルは空の表")
	var file := FileAccess.open("user://broken_drops.json", FileAccess.WRITE)
	_check(file != null, "壊れたJSONを用意できる")
	if file != null:
		file.store_string("{ broken")
		file.close()
	var broken: Dictionary = DropTable.load_file("user://broken_drops.json")
	_check(broken == {"tables": {}, "fixed": []}, "壊れたJSONは空の表")
