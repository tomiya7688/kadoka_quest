# {
#   責務: [run_save_migration_probe: テストが渡す専用の保存先で、版1・版2・版3のセーブを実Godotの入口で読み、保存し、拒否の場合にファイルが変わらないことを確かめます]
#   フィールド: [
#     _results: 確認項目ごとの結果の配列（Array）
#   ]
# }
extends SceneTree

const SaveStore = preload("res://data/field_save_store.gd")
const ContentRepository = preload("res://data/content_repository.gd")
const Contract = preload("res://engine/field_save_contract.gd")
const Migration = preload("res://engine/save_migration.gd")
const Persistence = preload("res://application/field_persistence.gd")
const Inventory = preload("res://application/inventory.gd")
const RESULT_PREFIX := "KADOKA_SAVE_MIGRATION_RESULT="

var _results: Array = []


# {
#   責務: [_initialize: 要求ファイルを読み、確認を1フレーム後に実行します]
#   処理: [1: 確認を遅らせて実行します。要求の読込とGodotの初期化を分けるためです]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 版ごとの読込・保存・拒否・変換・復旧の確認を順に実行し、結果を1行で出力して終了します]
#   処理: [
#     1: 要求ファイルから専用の保存先を読みます。実際のセーブには触れません
#     2: 版1・版2・版3それぞれで、読込・位置の読込・所持品・検査・保存を確かめます
#     3: 変換の純粋な確認、復旧、変換失敗の拒否を確かめます
#     4: 結果を結果の行として出力し、終了コードは0にします（判定はテスト側が行います）
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var root: String = request["save_root"]
	var store := SaveStore.new(root)
	var content_root := OS.get_environment("KADOKA_CONTENT_ROOT")
	if content_root.is_empty():
		content_root = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var content := ContentRepository.new(content_root)
	var blocks: Dictionary = content.load_blocks()
	_check("blocks_loaded", not blocks.is_empty())
	for version: int in [1, 2, 3]:
		_check_version_profile(store, content, blocks, "v%d" % version, version)
	_check_pure_migration()
	_check_validate_document()
	_check_restore(store)
	_check_recovery_skips_unmigratable(store)
	_check_bad_flags(store)
	print(RESULT_PREFIX + Marshalls.utf8_to_base64(JSON.stringify(_results)))
	quit(0)


# {
#   責務: [_check: 1つの確認項目の結果を記録します]
#   処理: [1: 名前と合否を結果の配列へ追加します]
#   引数: [
#     label: 確認項目の名前（String）
#     passed: 合格ならtrue（bool）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(label: String, passed: bool) -> void:
	_results.append({"label": label, "ok": passed})


# {
#   責務: [_state: 版ごとのセーブ状態を作ります。版1は印を持たず、版2と版3は新しい印を持ちます]
#   処理: [
#     1: 現在地・復活地点・編成など、どの版でも同じ項目を作ります
#     2: 版2以上では、flagsに本編を終えた印の新しいキーを足します
#     3: 知らない項目（mod_keep）を入れ、移行で残ることを確かめられるようにします
#   ]
#   引数: [version: 版（int）]
#   戻り値: [result: セーブ状態（Dictionary）]
# }
func _state(version: int) -> Dictionary:
	var flags := {"story_complete": true, "ghost_entrance_open": false}
	if version >= 2:
		flags[Migration.STORY_MAIN_COMPLETE] = false
	return {
		"schema_version": version,
		"map_id": "starting_town",
		"player": {"x": 18, "y": 14, "direction": "front"},
		"revive_point": {"map_id": "starting_town", "x": 18, "y": 11, "name": "はじまりの街の教会"},
		"current_party": [],
		"flags": flags,
		"mod_keep": {"value": 7},
	}


# {
#   責務: [_write: 保存先のファイルを、指定の文字列でそのまま書きます（ファイルの内容を正確に作るため）]
#   処理: [
#     1: 上位フォルダを作ります
#     2: 文字列をそのまま書きます
#   ]
#   引数: [
#     path: 書く先のパス（String）
#     text: 書く内容（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# {
#   責務: [_snapshot: フォルダの中の全ファイルの内容のsha256を、相対パスごとに集めます（変化の検査に使います）]
#   処理: [
#     1: フォルダ直下のファイルのsha256を集めます
#     2: 下位のフォルダを同じ方法で再帰的に集めます
#   ]
#   引数: [folder: 集めるフォルダの絶対パス（String）]
#   戻り値: [result: 相対パスからsha256への辞書（Dictionary）]
# }
func _snapshot(folder: String) -> Dictionary:
	var result := {}
	_collect(folder, "", result)
	return result


# {
#   責務: [_collect: _snapshotの再帰の本体。隠しファイルも含めて集めます]
#   処理: [
#     1: フォルダを開けなければ何もしません
#     2: ファイルのsha256を相対パスつきで記録します
#     3: 下位フォルダを再帰で集めます
#   ]
#   引数: [
#     folder: 今見ているフォルダの絶対パス（String）
#     prefix: 相対パスの接頭辞（String）
#     result: 集めた結果を書き込む辞書（Dictionary）
#   ]
#   戻り値: [result: なし（void）]
# }
func _collect(folder: String, prefix: String, result: Dictionary) -> void:
	var directory := DirAccess.open(folder)
	if directory == null:
		return
	directory.include_hidden = true
	for file in directory.get_files():
		result[prefix + file] = FileAccess.get_file_as_string(folder.path_join(file)).sha256_text()
	for sub in directory.get_directories():
		_collect(folder.path_join(sub), prefix + sub + "/", result)


# {
#   責務: [_check_version_profile: 版1・版2・版3のセーブを1つずつ作り、読込・位置・所持品・保存の入口で結果を確かめます]
#   処理: [
#     1: 専用の名前でセーブを作り、所持品と検査に必要な他のファイルも置きます
#     2: 読込は、版1と版2では今の版の値を返し、版3では新しい版として止めることを確かめます
#     3: 版3では、読込・位置・所持品・保存のどれもファイルを変えないことを確かめます
#     4: 版1では、保存すると版2になり、元の版1が世代に残ることを確かめます
#   ]
#   引数: [
#     store: 保存先（RefCounted）
#     content: 地図などの定義を読む取得先（RefCounted）
#     blocks: ブロック定義（Dictionary）
#     name: セーブ名（String）
#     version: 版（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check_version_profile(store: RefCounted, content: RefCounted, blocks: Dictionary, name: String, version: int) -> void:
	var path: String = store.resolve_profile(name)["path"]
	var text := JSON.stringify(_state(version))
	_write(path.path_join("state.json"), text)
	_write(path.path_join("items/items.json"), JSON.stringify({"schema_version": 1, "items": {"orange": 2}, "gold": 100}))
	_write(path.path_join("meta.json"), JSON.stringify({"schema_version": 1, "name": name}))
	var digest := text.sha256_text()
	var before := _snapshot(path)
	var loaded: Dictionary = store.load_profile(name)
	var persistence := Persistence.new(content, store, blocks, name)
	var position: Dictionary = persistence.load_position()
	var items: Dictionary = Inventory.new(store, name).load_items()
	var checked: Dictionary = Contract.validate_document(_state(version))
	if version <= 2:
		_check("%s_load_ok" % name, loaded["ok"])
		_check("%s_load_digest_is_file" % name, loaded.get("digest", "") == digest)
		_check("%s_load_migrated_to_2" % name, loaded.get("value", {}).get("schema_version", 0) == 2)
		_check(
			"%s_load_story_main_false" % name,
			loaded.get("value", {}).get("flags", {}).get(Migration.STORY_MAIN_COMPLETE) == false
		)
		_check(
			"%s_load_keeps_old_story_complete" % name, loaded.get("value", {}).get("flags", {}).get("story_complete") == true
		)
		_check("%s_load_keeps_unknown" % name, loaded.get("value", {}).get("mod_keep", {}).get("value") == 7)
		_check("%s_position_ok" % name, position["ok"])
		_check("%s_inventory_ok" % name, items.get("ok", false))
		_check("%s_validate_ok" % name, checked["ok"])
		_check("%s_read_only_unchanged" % name, _snapshot(path) == before)
		if version == 1:
			# 版1の本体は、保存で版2へ書き換わり、元の版1の本体は世代に残ります。
			var saved: Dictionary = store.save_profile(name, loaded["value"], digest, {})
			_check("%s_save_ok" % name, saved.get("ok", false))
			var after_text := FileAccess.get_file_as_string(path.path_join("state.json"))
			_check("%s_saved_as_2" % name, JSON.parse_string(after_text).get("schema_version", 0) == 2)
			var generation := FileAccess.get_file_as_string(path.path_join("backups/state.1.json"))
			_check("%s_generation_keeps_v1" % name, generation == text)
			_check("%s_generation_is_v1" % name, JSON.parse_string(generation).get("schema_version", 0) == 1)
	else:
		_check("%s_load_refused_future" % name, loaded.get("error", "") == "future_schema")
		_check("%s_load_future_message" % name, loaded.get("message", "") == Migration.FUTURE_MESSAGE)
		_check("%s_position_refused_future" % name, position.get("error", "") == "future_schema")
		_check("%s_inventory_refused_future" % name, not items.get("ok", true))
		_check("%s_validate_refused_future" % name, checked.get("error", "") == "future_schema")
		_check("%s_validate_future_message" % name, checked.get("message", "") == Migration.FUTURE_MESSAGE)
		var refused: Dictionary = store.save_profile(name, _state(2), digest, {})
		_check("%s_save_refused_future" % name, refused.get("error", "") == "future_schema")
		var persistence_refused: Dictionary = persistence.save_party_resources({})
		_check("%s_party_save_refused_future" % name, persistence_refused.get("error", "") == "future_schema")
		_check("%s_refusals_unchanged" % name, _snapshot(path) == before)
	# 店の購入は所持品の変更と同じ経路で、版を読んでから書きます。版1・版2は購入でき、版3は拒否されます。
	var shop := {"items": {"orange": {"buy": 5}}}
	var bought: Dictionary = Inventory.new(store, name).buy(shop, "orange")
	if version <= 2:
		_check("%s_shop_buy_ok" % name, bought.get("ok", false))
		var stored_items: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path.path_join("items/items.json")))
		_check("%s_shop_buy_applied" % name, stored_items["items"].get("orange", 0) == 3 and stored_items.get("gold", 0) == 95)
	else:
		_check("%s_shop_buy_refused_future" % name, bought.get("error", "") == "future_schema")
		_check("%s_shop_refusal_unchanged" % name, _snapshot(path) == before)


# {
#   責務: [_check_pure_migration: 変換の写し・決定性・印の扱い・入力の不変を確かめます]
#   処理: [
#     1: 版1を2回変換し、同じ結果になることを確かめます
#     2: 入力が変わらないことを確かめます
#     3: 古い印が真でも偽でも、新しい印はfalseになることを確かめます
#     4: 新しい印がすでに真なら、そのまま残ることを確かめます
#     5: 版2の入力は変わらないことを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_pure_migration() -> void:
	var old := _state(1)
	var before := old.duplicate(true)
	var first: Dictionary = Migration.migrate(old)
	var second: Dictionary = Migration.migrate(old)
	_check("migrate_ok", first["ok"])
	_check("migrate_deterministic", first == second)
	_check("migrate_input_unchanged", old == before)
	_check("migrate_from_1", first.get("from", 0) == 1 and first.get("changed", false) == true)
	_check("migrate_story_false_from_old_true", first["value"]["flags"][Migration.STORY_MAIN_COMPLETE] == false)
	_check("migrate_old_story_kept", first["value"]["flags"]["story_complete"] == true)
	_check("migrate_unknown_kept", first["value"]["mod_keep"] == {"value": 7})
	var no_old := _state(1)
	no_old["flags"].erase("story_complete")
	_check(
		"migrate_story_false_without_old", Migration.migrate(no_old)["value"]["flags"][Migration.STORY_MAIN_COMPLETE] == false
	)
	var kept := _state(1)
	kept["flags"][Migration.STORY_MAIN_COMPLETE] = true
	_check("migrate_existing_true_kept", Migration.migrate(kept)["value"]["flags"][Migration.STORY_MAIN_COMPLETE] == true)
	var no_version := _state(1)
	no_version.erase("schema_version")
	var missing: Dictionary = Migration.migrate(no_version)
	_check("migrate_missing_version_is_1", missing["ok"] and missing["from"] == 1)
	# 読んだ直後の版2は、写しを作っても中身が変わらないため、changedはfalseです（数値の型の違いに影響されないことを確かめます）。
	var from_file: Dictionary = JSON.parse_string(JSON.stringify(_state(2)))
	_check("migrate_file_v2_unchanged", Migration.migrate(from_file)["changed"] == false)
	var from_file_1: Dictionary = JSON.parse_string(JSON.stringify(_state(1)))
	_check("migrate_file_v1_changed", Migration.migrate(from_file_1)["changed"] == true)
	var current := _state(2)
	var current_before := current.duplicate(true)
	var same: Dictionary = Migration.migrate(current)
	_check("migrate_current_unchanged", same["ok"] and same["changed"] == false and current == current_before)


# {
#   責務: [_check_validate_document: 版の範囲の検査と、未対応・新しい版の理由を確かめます]
#   処理: [
#     1: 版1・版2は受け付け、版3は新しい版として拒否することを確かめます
#     2: 0・文字列・小数の版は未対応として拒否することを確かめます
#     3: 版のキーが無い旧形式は版1として受け付けることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _check_validate_document() -> void:
	_check("validate_v1_ok", Contract.validate_document(_state(1))["ok"])
	_check("validate_v2_ok", Contract.validate_document(_state(2))["ok"])
	var future: Dictionary = Contract.validate_document(_state(3))
	_check("validate_v3_future", future.get("error", "") == "future_schema")
	for bad: Variant in [0, "2", 2.5, null]:
		var invalid := _state(2)
		invalid["schema_version"] = bad
		_check(
			"validate_unsupported_%s" % str(bad), Contract.validate_document(invalid).get("error", "") == "unsupported_schema"
		)
	var legacy := _state(1)
	legacy.erase("schema_version")
	_check("validate_missing_version_ok", Contract.validate_document(legacy)["ok"])


# {
#   責務: [_check_restore: 壊れた版1の本体を、版1の世代から復旧し、版3の新しい本体は復旧で触らないことを確かめます]
#   処理: [
#     1: 版1を保存して世代を作り、本体を壊します
#     2: 読込は壊れたセーブとして候補を返し、その候補で復旧すると、読込は版2になることを確かめます
#     3: 復旧の前後で、世代と退避ファイルが変わらないことを確かめます
#     4: 版3の本体は、復旧を求めても壊れていないとは扱わず、ファイルを変えないことを確かめます
#   ]
#   引数: [store: 保存先（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _check_restore(store: RefCounted) -> void:
	var name := "restore"
	var path: String = store.resolve_profile(name)["path"]
	var v1 := JSON.stringify(_state(1))
	_write(path.path_join("state.json"), v1)
	var digest := v1.sha256_text()
	var saved: Dictionary = store.save_profile(name, _state(2), digest, {})
	_check("restore_setup_saved", saved.get("ok", false))
	_write(path.path_join("state.json"), "{broken")
	var corrupt: Dictionary = store.load_profile(name)
	_check("restore_corrupt_detected", corrupt.get("error", "") == "corrupt")
	var candidate: Dictionary = corrupt.get("candidate", {})
	_check("restore_candidate_is_v1", candidate.get("value", {}).get("schema_version", 0) == 1)
	var generations_before := _snapshot(path.path_join("backups"))
	var restored: Dictionary = store.restore_profile(name, candidate.get("digest", ""))
	_check("restore_ok", restored.get("ok", false))
	var reloaded: Dictionary = store.load_profile(name)
	_check("restore_reload_ok", reloaded.get("ok", false))
	_check("restore_reload_is_2", reloaded.get("value", {}).get("schema_version", 0) == 2)
	_check("restore_generations_unchanged", _snapshot(path.path_join("backups")) == generations_before)
	_check("restore_broken_kept", FileAccess.file_exists(path.path_join("state.json.broken")))

	var future := "future_restore"
	var future_path: String = store.resolve_profile(future)["path"]
	var future_text := JSON.stringify(_state(3))
	_write(future_path.path_join("state.json"), future_text)
	var future_before := _snapshot(future_path)
	var refused: Dictionary = store.restore_profile(future, "")
	_check("restore_future_refused", refused.get("error", "") == "future_schema")
	_check("restore_future_unchanged", _snapshot(future_path) == future_before)


# {
#   責務: [_check_recovery_skips_unmigratable: 復旧の候補は今の版へ移行できる世代だけにし、読めない世代は飛ばすことを確かめます]
#   処理: [
#     1: 本体を壊し、世代1を版3、世代2を版1にして、候補が世代2になり、復旧後に版2として読めることを確かめます
#     2: 本体を壊し、読める世代が1つも無い時は候補が無く、世代ファイルが変わらないことを確かめます
#   ]
#   引数: [store: 保存先（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _check_recovery_skips_unmigratable(store: RefCounted) -> void:
	# 世代1が新しい版で、世代2が版1の場合は、世代2を候補にします。
	var skip_name := "recovery_skip"
	var skip_path: String = store.resolve_profile(skip_name)["path"]
	_write(skip_path.path_join("state.json"), "{broken")
	_write(skip_path.path_join("backups/state.1.json"), JSON.stringify(_state(3)))
	_write(skip_path.path_join("backups/state.2.json"), JSON.stringify(_state(1)))
	var skipped: Dictionary = store.load_profile(skip_name)
	_check("recovery_skip_candidate_is_generation_2", skipped.get("candidate", {}).get("generation", 0) == 2)
	_check("recovery_skip_candidate_is_v1", skipped.get("candidate", {}).get("value", {}).get("schema_version", 0) == 1)
	var skip_restored: Dictionary = store.restore_profile(skip_name, skipped.get("candidate", {}).get("digest", ""))
	_check("recovery_skip_restore_ok", skip_restored.get("ok", false))
	var skip_reloaded: Dictionary = store.load_profile(skip_name)
	_check("recovery_skip_reload_is_2", skip_reloaded.get("value", {}).get("schema_version", 0) == 2)

	# 読める世代が1つも無い場合は、候補が無く、世代ファイルも変わりません。
	var none_name := "recovery_none"
	var none_path: String = store.resolve_profile(none_name)["path"]
	_write(none_path.path_join("state.json"), "{broken")
	_write(none_path.path_join("backups/state.1.json"), JSON.stringify(_state(3)))
	_write(none_path.path_join("backups/state.2.json"), JSON.stringify(_state(3)))
	var generations_before := _snapshot(none_path.path_join("backups"))
	var none: Dictionary = store.load_profile(none_name)
	_check("recovery_none_no_candidate", not none.has("candidate"))
	_check("recovery_none_generations_unchanged", _snapshot(none_path.path_join("backups")) == generations_before)


# {
#   責務: [_check_bad_flags: flagsが辞書でない版1が、読込・復旧・保存のどれでも壊れたセーブとして退避されず、ファイルも変わらないことを確かめます]
#   処理: [
#     1: flagsを文字列にした版1を書きます
#     2: 読込は変換失敗を返し、退避ファイルを作らないことを確かめます
#     3: 復旧は変換失敗をそのまま返し、保存も変換失敗で拒否し、ファイルが変わらないことを確かめます
#   ]
#   引数: [store: 保存先（RefCounted）]
#   戻り値: [result: なし（void）]
# }
func _check_bad_flags(store: RefCounted) -> void:
	var name := "badflags"
	var path: String = store.resolve_profile(name)["path"]
	var broken_state := _state(1)
	broken_state["flags"] = "not-a-dictionary"
	var text := JSON.stringify(broken_state)
	_write(path.path_join("state.json"), text)
	var digest := text.sha256_text()
	var before := _snapshot(path)
	var loaded: Dictionary = store.load_profile(name)
	_check("badflags_load_migration_failed", loaded.get("error", "") == "migration_failed")
	_check("badflags_no_quarantine", not FileAccess.file_exists(path.path_join("state.json.broken")))
	var restored: Dictionary = store.restore_profile(name, "")
	_check("badflags_restore_refused", restored.get("error", "") == "migration_failed")
	var saved: Dictionary = store.save_profile(name, _state(2), digest, {})
	_check("badflags_save_refused", saved.get("error", "") == "migration_failed")
	_check("badflags_unchanged", _snapshot(path) == before)
