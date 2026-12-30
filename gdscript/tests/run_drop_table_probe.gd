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
	if user_args.size() != 2:
		push_error("コンテンツのルートと検査専用ディレクトリを渡してください")
		quit(1)
		return
	_check_real_file(user_args[0])
	_check_malformed_rows()
	_check_issues(user_args[0])
	_check_unreadable_files(user_args[1])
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
#   責務: [_check_real_file: 実際のdrops.jsonを読み、種族別の生態素材と既存ドロップが正しく定義されていることを確認します]
#   処理: [1: 引数のルートのdata/items/drops.jsonを読みます 2: 種族・道具・確率・個数範囲・固定の報酬を確認します]
#   引数: [root: コンテンツのルート（String）]
#   戻り値: [result: なし（void）]
# }
func _check_real_file(root: String) -> void:
	var loaded: Dictionary = DropTable.load_file(root.path_join(DropTable.DROPS_PATH))
	var tables: Dictionary = loaded["tables"]
	var species_keys: Array = tables.keys()
	species_keys.sort()
	_check(
		(
			species_keys
			== [
				"ball_slime",
				"dice_slime",
				"ghost",
				"hane_nezumi",
				"hidaneko",
				"kadoka",
				"kokedama",
				"kusakaburi",
				"maru",
				"metal_slime",
				"slime",
				"tsunomame",
			]
		),
		"実ファイルの種族は12種: " + str(species_keys)
	)
	var ghost_rows: Array = tables.get("ghost", [])
	_check(ghost_rows.size() == 4, "ghostの行は4件: " + str(ghost_rows))
	if ghost_rows.size() == 4:
		_check(ghost_rows[0]["item_id"] == "magic_drop" and is_equal_approx(ghost_rows[0]["chance"], 0.1), "ghostはまほうのしずく10%")
		_check(ghost_rows[1]["item_id"] == "miracle_water" and is_equal_approx(ghost_rows[1]["chance"], 0.02), "ghostはきせきの水2%")
		_check(ghost_rows[2]["item_id"] == "light_ward" and is_equal_approx(ghost_rows[2]["chance"], 0.04), "ghostは光よけの布4%")
		_check(
			(
				ghost_rows[3]["item_id"] == "spirit_ectoplasm"
				and is_equal_approx(ghost_rows[3]["chance"], 0.35)
				and ghost_rows[3].get("min_qty") == 1
				and ghost_rows[3].get("max_qty") == 2
			),
			"ghostは霊体のしずく35% (1..2)"
		)
	var rows: Array = tables.get("slime", [])
	_check(rows.size() == 3, "slimeの行は3件")
	if rows.size() == 3:
		_check(rows[0]["item_id"] == "apple", "slimeの道具はapple")
		_check(is_equal_approx(rows[0]["chance"], 0.3), "slimeの確率は0.3")
		_check(rows[1]["item_id"] == "ken" and is_equal_approx(rows[1]["chance"], 0.03), "slimeはスライムのけん3%")
		_check(
			(
				rows[2]["item_id"] == "slime_jelly"
				and is_equal_approx(rows[2]["chance"], 0.5)
				and rows[2].get("min_qty") == 1
				and rows[2].get("max_qty") == 2
			),
			"slimeはスライムゼリー50% (1..2)"
		)
	_check(loaded["fixed"] == [], "実ファイルの固定の報酬は空")
	_check(
		(
			loaded["gold"]
			== {
				"slime": 10,
				"ghost": 8,
				"kadoka": 8,
				"maru": 8,
				"kokedama": 9,
				"hane_nezumi": 8,
				"hidaneko": 12,
				"kusakaburi": 10,
				"tsunomame": 10
			}
		),
		"実ファイルの所持金の表: " + str(loaded["gold"])
	)
	# 森の新しい種族は、設計書の既存ドロップを先頭に保ちつつ生態素材も持つことを確かめます。
	var new_drops := {
		"hane_nezumi": ["pear", 0.25, "raw_meat", 0.45],
		"hidaneko": ["herb", 0.12, "raw_meat", 0.35],
		"kusakaburi": ["numb_herb", 0.15, "grass_seed", 0.4],
		"tsunomame": ["apple", 0.2, "bean_sap", 0.4],
	}
	for species_id in new_drops:
		var expected: Array = new_drops[species_id]
		var got: Array = tables.get(species_id, [])
		_check(got.size() >= 2, species_id + "の行は2件以上: " + str(got))
		if got.size() >= 2:
			_check(
				got[0]["item_id"] == expected[0] and is_equal_approx(got[0]["chance"], expected[1]),
				species_id + "の既存ドロップが設計書と違う: " + str(got)
			)
			_check(
				got[1]["item_id"] == expected[2] and is_equal_approx(got[1]["chance"], expected[3]),
				species_id + "の生態素材ドロップが違う: " + str(got)
			)
	# こけだまは、やくそう15%とどくけし草10%に加え、こけの葉45%(1..2)を落とします。
	var kokedama_rows: Array = tables.get("kokedama", [])
	_check(kokedama_rows.size() == 3, "kokedamaの行は3件: " + str(kokedama_rows))
	if kokedama_rows.size() == 3:
		_check(kokedama_rows[0]["item_id"] == "herb" and is_equal_approx(kokedama_rows[0]["chance"], 0.15), "kokedamaはやくそう15%")
		_check(
			kokedama_rows[1]["item_id"] == "antidote_herb" and is_equal_approx(kokedama_rows[1]["chance"], 0.1),
			"kokedamaはどくけし草10%"
		)
		_check(
			(
				kokedama_rows[2]["item_id"] == "moss_leaf"
				and is_equal_approx(kokedama_rows[2]["chance"], 0.45)
				and kokedama_rows[2].get("min_qty") == 1
				and kokedama_rows[2].get("max_qty") == 2
			),
			"kokedamaはこけの葉45% (1..2)"
		)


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
				{"item_id": "raw_meat", "chance": 0.4, "min_qty": 0, "max_qty": 2},
				{"item_id": "raw_meat", "chance": 0.4, "min_qty": 3, "max_qty": 1},
				{"item_id": "raw_meat", "chance": 0.4, "min_qty": 1.5, "max_qty": 2},
				{"item_id": "apple", "chance": 0.2},
				{"item_id": "slime_jelly", "chance": 0.5, "min_qty": 1, "max_qty": 2},
			],
			"bad": "not-an-array",
		},
		"fixed": [{"item_id": "pear", "amount": 0}, {"item_id": "pear", "amount": 2}, "pear"],
		"gold":
		{
			"slime": 4,
			"ghost": 2.0,
			"": 3,
			"bad": 0,
			"frac": 1.5,
			"str": "5",
			"neg": -2,
			"limit": 9999999,
			"over": 10000000,
			"huge": 9.0e18,
			"giant": 1e30,
		},
	}
	var parsed: Dictionary = DropTable.parse(document)
	_check(
		(
			parsed["tables"]
			== {"slime": [{"item_id": "apple", "chance": 0.2}, {"item_id": "slime_jelly", "chance": 0.5, "min_qty": 1, "max_qty": 2}]}
		),
		"不正な行を除いた表になる: " + str(parsed["tables"])
	)
	_check(parsed["fixed"] == [{"item_id": "pear", "amount": 2}], "不正な固定の報酬を除く: " + str(parsed["fixed"]))
	_check(parsed["gold"] == {"slime": 4, "ghost": 2, "limit": 9999999}, "所持金は整数の1以上で上限以下だけ残る: " + str(parsed["gold"]))


# {
#   責務: [_check_issues: 実ファイルに不正な部分が無いこと、不正な文書の場所が正しく列挙されること、parseの結果が従来どおりであることを確認します]
#   処理: [
#     1: 実ファイルのissuesが空であることを確認します
#     2: 行・報酬・金額に不正を混ぜた文書で、場所の一覧が期待どおりになることを確認します
#     3: 同じ文書をparseし、不正な部分が除かれた結果が従来どおりであることを確認します。個数1.5はparseでは1として残ります
#   ]
#   引数: [root: コンテンツのルート（String）]
#   戻り値: [result: なし（None）]
# }
func _check_issues(root: String) -> void:
	var real: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join(DropTable.DROPS_PATH)))
	# 同梱の実ファイルに、検査で不正とされる部分が無いことを確かめます。
	_check(real is Dictionary and DropTable.issues(real).is_empty(), "実ファイルは不正な部分が無い")
	# 項目が無い文書は、正しい表として扱われることを確かめます。
	_check(DropTable.issues({}).is_empty(), "項目が無い文書は不正にしない")
	# 行・報酬・金額のそれぞれに不正を混ぜた文書を作り、場所の列挙とparseの結果を確かめます。
	var document := {
		"tables":
		{
			"slime": [{"item_id": "apple", "chance": 0.3}, "apple", {"item_id": "apple", "chance": 1.5}],
			"ghost": "bad",
			"hero": [{"item_id": "", "chance": 0.5}],
		},
		"fixed": [{"item_id": "pear", "amount": 1.5}, {"item_id": "pear", "amount": 0}, {"item_id": "pear", "amount": 2}],
		"gold": {"slime": "5", "ghost": 0, "hero": 2.5, "maru": 3},
	}
	var expected := [
		"tables.slime[1]",
		"tables.ghost",
		"tables.hero[0]",
		"fixed[0]",
		"fixed[1]",
		"gold.slime",
		"gold.ghost",
		"gold.hero",
	]
	_check(DropTable.issues(document) == expected, "不正な場所の一覧: " + str(DropTable.issues(document)))
	var parsed: Dictionary = DropTable.parse(document)
	_check(
		parsed["tables"] == {"slime": [{"item_id": "apple", "chance": 0.3}, {"item_id": "apple", "chance": 1.5}], "hero": []},
		"parseは不正な行だけを除く: " + str(parsed["tables"])
	)
	_check(parsed["fixed"] == [{"item_id": "pear", "amount": 1}, {"item_id": "pear", "amount": 2}], "parseは個数1.5を1として残す")
	_check(parsed["gold"] == {"maru": 3}, "parseは不正な金額を除く: " + str(parsed["gold"]))


# {
#   責務: [_check_unreadable_files: 無いファイルと壊れたJSONのどちらも、空の表と空の固定の報酬を返すことを確認します]
#   処理: [
#     1: 存在しないパスを読み、空の表と空の固定の報酬になることを確認します
#     2: 検査専用ディレクトリ内の壊れたJSONを読み、同じ空の結果になることを確認します
#   ]
#   引数: [fixture_dir: Pythonが作成した検査専用ディレクトリの絶対パス]
#   戻り値: [result: なし（void）]
# }
func _check_unreadable_files(fixture_dir: String) -> void:
	var missing: Dictionary = DropTable.load_file(fixture_dir.path_join("missing_drops.json"))
	_check(missing == {"tables": {}, "fixed": [], "gold": {}}, "無いファイルは空の表")
	# 壊れたJSONの実在を確認してから、存在しないファイルとは別の失敗経路を検査します。
	var broken_path := fixture_dir.path_join("broken_drops.json")
	_check(FileAccess.file_exists(broken_path), "検査専用の壊れたJSONが存在する")
	var broken: Dictionary = DropTable.load_file(broken_path)
	_check(broken == {"tables": {}, "fixed": [], "gold": {}}, "壊れたJSONは空の表")
