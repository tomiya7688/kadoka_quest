# {
#   責務: [run_fruit_catalog_probe: 果物カタログの読込と不正文書の拒否を実Godotで検証します]
#   フィールド: [failures: 失敗した期待動作の説明の一覧]
# }
extends SceneTree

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
#   責務: [_run: 正常な読込と不正文書を検査し、結果をBase64のJSONで出力します]
#   処理: [1: 実ファイルの4種・割合・好みを確認します 2: 好み別の回復割合と回復量を確認します 3: 不正文書が失敗を返すことを確認します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.is_empty():
		push_error("引数にコンテンツのルートを渡してください")
		quit(1)
		return
	var loaded: Dictionary = Catalog.load_file(user_args[0].path_join(Catalog.FRUITS_PATH))
	_expect(loaded.get("ok", false), "実ファイルを読めること")
	var items: Dictionary = loaded.get("items", {})
	var ids := items.keys()
	ids.sort()
	# 同じフォルダのmedicines.jsonも読むため、果物5種に薬11種を加えた16件になります。
	_expect(
		(
			ids
			== [
				"antidote_herb",
				"apple",
				"herb",
				"herb_plus",
				"herb_special",
				"magic_drop",
				"magic_water",
				"miracle_water",
				"numb_herb",
				"orange",
				"orange_bundle",
				"panacea",
				"pear",
				"persimmon",
				"styptic_herb",
				"wake_herb",
			]
		),
		"果物5種と薬11種の16件が読めること"
	)
	for id: String in ["apple", "pear", "orange", "orange_bundle", "persimmon"]:
		_expect(is_equal_approx(items[id]["heal_rate"], 0.2), id + "のheal_rateが0.2であること")
	var table := {
		"apple": {"kadoka": 0.25, "maru": 0.30},
		"pear": {"kadoka": 0.25, "maru": 0.30},
		"orange": {"kadoka": 0.30, "maru": 0.25},
		"persimmon": {"kadoka": 0.30},
	}
	for id: String in table:
		_expect(items.get(id, {}).get("favorites", {}) == table[id], id + "の好み補正が表どおりであること")
	var rate_cases: Array = [
		["apple", "kadoka", 0.25],
		["apple", "maru", 0.30],
		["orange", "kadoka", 0.30],
		["persimmon", "maru", 0.20],
	]
	for rate_case: Array in rate_cases:
		var rate_result: Dictionary = Catalog.heal_rate_for(items, rate_case[0], rate_case[1])
		_expect(
			rate_result.get("ok", false) and is_equal_approx(rate_result.get("rate", 0.0), rate_case[2]),
			"%sを%sが使う回復割合が%sであること" % [rate_case[0], rate_case[1], rate_case[2]]
		)
	_expect(not Catalog.heal_rate_for(items, "unknown", "kadoka").get("ok", true), "未知の果物は失敗すること")
	# まとめたみかんは好みを持たず、どの種族でも基準の割合になることを確認します。
	_expect(items.get("orange_bundle", {}).get("favorites", null) == {}, "まとめたみかんは好み補正を持たないこと")
	var bundle_rate: Dictionary = Catalog.heal_rate_for(items, "orange_bundle", "kadoka")
	_expect(bundle_rate.get("ok", false) and is_equal_approx(bundle_rate.get("rate", 0.0), 0.2), "まとめたみかんは好みが無く基準0.2になること")
	_expect(Catalog.heal_amount(100, 0.25) == 25, "最大HP100で割合0.25なら25回復すること")
	_expect(Catalog.heal_amount(1, 0.2) == 1, "最大HP1でも1以上回復すること")
	var good := {"schema_version": 1, "items": {"a": {"name": "あ", "heal_rate": 0.2, "favorites": {}}}}
	_expect(Catalog.validate(good).get("ok", false), "最小の正常文書を受理すること")
	var bad_documents: Array = [
		{},
		{"schema_version": 2, "items": good["items"]},
		{"schema_version": 1},
		{"schema_version": 1, "items": {"a": {"heal_rate": 0.2, "favorites": {}}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "heal_rate": 0, "favorites": {}}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "heal_rate": 0.2}}},
		{"schema_version": 1, "items": {"a": {"name": "あ", "heal_rate": 0.2, "favorites": {"kadoka": "x"}}}},
		{"schema_version": 1, "items": {"a": 5}},
	]
	for index in bad_documents.size():
		var result: Dictionary = Catalog.validate(bad_documents[index])
		_expect(not result.get("ok", true) and result.has("error"), "不正文書%dを拒否すること" % index)
	_expect(not Catalog.load_file("res://no_such_fruits.json").get("ok", true), "欠落ファイルを拒否すること")
	var result := {"ok": failures.is_empty(), "failures": failures}
	print("KADOKA_FRUIT_CATALOG_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_expect: 期待が偽なら説明を記録します]
#   処理: [1: 条件が偽なら一覧へ追加します]
#   引数: [
#     condition: 期待動作が成り立つか（bool）
#     message: 失敗時の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
