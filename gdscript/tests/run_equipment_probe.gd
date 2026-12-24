# {
#   責務: [run_equipment_probe: 装備の台帳計算、付け替えの保存と失敗、売却の拒否、キー操作での通しを実Godotで検査し、結果を1行で出力します]
#   フィールド: [
#     failures: 失敗した期待動作の説明一覧（PackedStringArray）
#     checks: 確認した項目数（int）
#   ]
# }
extends SceneTree

const FIELD_SCENE := "res://scenes/field.tscn"
const SaveStore = preload("res://data/field_save_store.gd")
const Repository = preload("res://data/content_repository.gd")
const Inventory = preload("res://application/inventory.gd")
const Persistence = preload("res://application/field_persistence.gd")
const EquipmentService = preload("res://application/equipment_service.gd")
const MonsterStore = preload("res://data/monster_store.gd")
const Contract = preload("res://engine/monster_record_contract.gd")
const Modifiers = preload("res://engine/monster_modifiers.gd")
const Ledger = preload("res://engine/equipment_ledger.gd")
const ShopContract = preload("res://engine/shop_contract.gd")
const ItemNameRepository = preload("res://data/item_name_repository.gd")
var failures: PackedStringArray = []
var checks := 0


# {
#   責務: [FailingPersistence: 個体の装備の保存だけが失敗するfield_persistenceです]
#   フィールド: []
# }
class FailingPersistence:
	extends "res://application/field_persistence.gd"

	# {
	#   責務: [save_monster_equipment: 何も書かずに失敗を返します]
	#   処理: [1: 失敗の結果を返します]
	#   引数: [
	#     _id: 個体ID（String）
	#     _digest: ダイジェスト（String）
	#     _equipment_id: 装備ID（Variant）
	#   ]
	#   戻り値: [result: okがfalseの結果（Dictionary）]
	# }
	func save_monster_equipment(_id: String, _digest: String, _equipment_id: Variant) -> Dictionary:
		return {"ok": false, "message": "保存できません（検査）"}


# {
#   責務: [FailingInventory: 所持品の保存だけが失敗するInventoryです]
#   フィールド: []
# }
class FailingInventory:
	extends "res://application/inventory.gd"

	# {
	#   責務: [save_document: 何も書かずに失敗を返します]
	#   処理: [1: 失敗の結果を返します]
	#   引数: [
	#     _document: 所持品文書（Dictionary）
	#     _digest: ダイジェスト（String）
	#   ]
	#   戻り値: [result: okがfalseの結果（Dictionary）]
	# }
	func save_document(_document: Dictionary, _digest: String) -> Dictionary:
		return {"ok": false, "message": "保存できません（検査）"}


# {
#   責務: [PatchedRepository: 装備の定義の一部（light_cloth）だけを差し替えて返すcontent取得先です]
#   フィールド: [
#     patch: light_clothへ上書きするキーと値（Dictionary）
#   ]
# }
class PatchedRepository:
	extends "res://data/content_repository.gd"
	var patch: Dictionary = {}

	# {
	#   責務: [load_equipment: 実際の装備定義の読込結果のlight_clothへpatchを書き込んで返します]
	#   処理: [
	#     1: 実際の定義を複製して読みます
	#     2: light_clothのキーをpatchの値で置き換えます
	#   ]
	#   引数: []
	#   戻り値: [result: 読込結果（Dictionary）]
	# }
	func load_equipment() -> Dictionary:
		var loaded: Dictionary = super.load_equipment().duplicate(true)
		if loaded.get("ok", false):
			for entry: Dictionary in loaded["value"]["equipment"]:
				if entry["id"] == "light_cloth":
					for key: String in patch:
						entry[key] = patch[key]
		return loaded


# {
#   責務: [_initialize: 検査本体を初期化後へ予約します]
#   処理: [1: 検査本体を遅延実行します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _initialize() -> void:
	_run.call_deferred()


# {
#   責務: [_run: 初期セーブと控えを作り、各検査を順に実行して結果を出力します]
#   処理: [
#     1: 探索画面の保存で初期仲間を作り、控えのスライム2体を加えます
#     2: 台帳、付け替え、失敗、売却、通しの順に検査します
#     3: 結果を1行のbase64 JSONで出力し、失敗があれば終了コード1にします
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run() -> void:
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	_check(field.save_current_position(), "初期セーブを作る: " + field.status.text)
	_add_bench("bench_a")
	_add_bench("bench_b")
	_run_ledger()
	_run_service()
	_run_failures()
	_run_sale()
	_run_unreadable()
	_run_calculation()
	_run_no_save()
	field.queue_free()
	await process_frame
	await _run_screen()
	var result := {"ok": failures.is_empty(), "failures": Array(failures), "checks": checks}
	print("KADOKA_EQUIPMENT_RESULT=" + Marshalls.utf8_to_base64(JSON.stringify(result)))
	quit(0 if failures.is_empty() else 1)


# {
#   責務: [_check: 条件を1件検査し、偽なら失敗の説明を残します]
#   処理: [1: 検査数を増やし、条件が偽なら説明を失敗一覧へ追加します]
#   引数: [
#     condition: 期待する条件（bool）
#     label: 期待動作の説明（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)


# {
#   責務: [_repository: 検査用コンテンツのデータ取得先を作ります]
#   処理: [1: KADOKA_CONTENT_ROOTを使います]
#   引数: []
#   戻り値: [result: ContentRepository（RefCounted）]
# }
func _repository() -> RefCounted:
	return Repository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))


# {
#   責務: [_saves: 検査用の保存先を作ります]
#   処理: [1: 環境変数の専用保存先を使います]
#   引数: []
#   戻り値: [result: FieldSaveStore（RefCounted）]
# }
func _saves() -> RefCounted:
	return SaveStore.new(OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT"))


# {
#   責務: [_inventory: 検査用セーブの所持品を作ります]
#   処理: [1: defaultプロファイルを使います]
#   引数: []
#   戻り値: [result: Inventory（RefCounted）]
# }
func _inventory() -> RefCounted:
	return Inventory.new(_saves(), "default")


# {
#   責務: [_persistence: 指定のセーブ名のfield_persistenceを作ります]
#   処理: [1: 検査用の定義と保存先を渡します]
#   引数: [name: セーブ名（String）]
#   戻り値: [result: field_persistence（RefCounted）]
# }
func _persistence(name := "default") -> RefCounted:
	var repository := _repository()
	return Persistence.new(repository, _saves(), repository.load_blocks(), name)


# {
#   責務: [_service: 付け替えのサービスを作ります]
#   処理: [1: 指定のセーブ名の依存を渡します]
#   引数: [name: セーブ名（String）]
#   戻り値: [result: EquipmentService（RefCounted）]
# }
func _service(name := "default") -> RefCounted:
	return EquipmentService.new(_repository(), _persistence(name), Inventory.new(_saves(), name))


# {
#   責務: [_profile: defaultプロファイルのフォルダを返します]
#   処理: [1: 保存先の直下です]
#   引数: []
#   戻り値: [result: パス（String）]
# }
func _profile() -> String:
	return OS.get_environment("KADOKA_GDSCRIPT_SAVE_ROOT").path_join("default")


# {
#   責務: [_monster_path: 個体のmonster.jsonのパスを返します]
#   処理: [1: プロファイルの下を組み立てます]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: パス（String）]
# }
func _monster_path(id: String) -> String:
	return _profile().path_join("monsters").path_join(id).path_join("monster.json")


# {
#   責務: [_items_path: 所持品ファイルのパスを返します]
#   処理: [1: プロファイルの下を組み立てます]
#   引数: []
#   戻り値: [result: パス（String）]
# }
func _items_path() -> String:
	return _profile().path_join("items/items.json")


# {
#   責務: [_text: ファイルの内容を返します]
#   処理: [1: 文字列として読みます]
#   引数: [path: パス（String）]
#   戻り値: [result: 内容（String）]
# }
func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


# {
#   責務: [_write_items: 所持品を検査の初期状態にします]
#   処理: [1: フォルダを作り、指定の所持数と所持金を書きます]
#   引数: [
#     items: 道具IDごとの所持数（Dictionary）
#     gold: 所持金（int）
#   ]
#   戻り値: [result: なし（void）]
# }
func _write_items(items: Dictionary, gold := 0) -> void:
	DirAccess.make_dir_recursive_absolute(_items_path().get_base_dir())
	var file := FileAccess.open(_items_path(), FileAccess.WRITE)
	file.store_string(JSON.stringify({"schema_version": 1, "items": items, "gold": gold}))
	file.close()


# {
#   責務: [_count: 保存されている所持数を返します]
#   処理: [1: 所持品を読みます]
#   引数: [id: 道具ID（String）]
#   戻り値: [result: 所持数（int）]
# }
func _count(id: String) -> int:
	return int(_inventory().load_items()["items"].get(id, 0))


# {
#   責務: [_equipped: 保存されている個体の装備IDを返します]
#   処理: [1: monster.jsonを読み、nullは空文字にします]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: 装備ID（String）]
# }
func _equipped(id: String) -> String:
	return Ledger.equipped_id(JSON.parse_string(_text(_monster_path(id))))


# {
#   責務: [_set_equipped: 個体の装備IDを検査の初期状態にします]
#   処理: [1: 現在のダイジェストで装備だけを保存します]
#   引数: [
#     id: 個体ID（String）
#     equipment_id: 装備ID。空文字は未装備（String）
#   ]
#   戻り値: [result: なし（void）]
# }
func _set_equipped(id: String, equipment_id: String) -> void:
	var store := MonsterStore.new(_profile())
	var value: Variant = null if equipment_id.is_empty() else equipment_id
	_check(store.save_equipment(id, store.read_monster(id)["digest"], value)["ok"], "初期状態の装備を書く: " + id)


# {
#   責務: [_reset: 全個体を未装備にし、所持品を指定の状態にします]
#   処理: [1: 走査した全個体の装備を外し、所持品を書きます]
#   引数: [items: 道具IDごとの所持数（Dictionary）]
#   戻り値: [result: なし（void）]
# }
func _reset(items: Dictionary) -> void:
	for entry: Dictionary in MonsterStore.new(_profile()).scan_documents()["entries"]:
		_set_equipped(entry["folder_id"], "")
	_write_items(items)


# {
#   責務: [_add_bench: パーティに入らないスライムを1体加えます]
#   処理: [1: 個体レコードを作り、新しいフォルダとして保存します]
#   引数: [id: 個体ID（String）]
#   戻り値: [result: なし（void）]
# }
func _add_bench(id: String) -> void:
	var record := Contract.create_record(id, _repository().load_species("slime"), id)
	_check(MonsterStore.new(_profile()).create_new(record)["ok"], "控えを作る: " + id)


# {
#   責務: [_id_of: 指定の種族の個体IDを返します]
#   処理: [1: 走査して最初の個体を返します]
#   引数: [species: 種族ID（String）]
#   戻り値: [result: 個体ID（String）]
# }
func _id_of(species: String) -> String:
	for entry: Dictionary in MonsterStore.new(_profile()).scan_documents()["entries"]:
		if entry["monster"]["species_id"] == species:
			return entry["folder_id"]
	return ""


# {
#   責務: [_row: 選択肢から指定の装備の行を返します]
#   処理: [1: IDが一致する行を探します]
#   引数: [
#     options: optionsの結果（Dictionary）
#     id: 装備ID（String）
#   ]
#   戻り値: [result: 行。無ければ空（Dictionary）]
# }
func _row(options: Dictionary, id: String) -> Dictionary:
	for row: Dictionary in options.get("choices", []):
		if row["id"] == id:
			return row
	return {}


# {
#   責務: [_change: 選択肢を作り直してから付け替えます]
#   処理: [1: 現在のダイジェストで付け替えます]
#   引数: [
#     id: 個体ID（String）
#     equipment_id: 装備ID（String）
#   ]
#   戻り値: [result: changeの結果（Dictionary）]
# }
func _change(id: String, equipment_id: String) -> Dictionary:
	var options: Dictionary = _service().options(id)
	if not options["ok"]:
		return options
	return _service().change(id, equipment_id, options["digest"])


# {
#   責務: [_change_failing: 読込は本物のまま、指定した書込みだけを失敗させて付け替えます。OSのファイル属性に依存しません]
#   処理: [1: 書込みを差し替えた依存でサービスを作り、選択肢を作ってから付け替えます]
#   引数: [
#     id: 個体ID（String）
#     equipment_id: 装備ID（String）
#     fail_monster: 個体の保存を失敗させるか（bool）
#     fail_items: 所持品の保存を失敗させるか（bool）
#   ]
#   戻り値: [result: changeの結果（Dictionary）]
# }
func _change_failing(id: String, equipment_id: String, fail_monster: bool, fail_items: bool) -> Dictionary:
	var repository := _repository()
	var persistence: RefCounted = _persistence()
	if fail_monster:
		persistence = FailingPersistence.new(repository, _saves(), repository.load_blocks(), "default")
	var inventory: RefCounted = _inventory()
	if fail_items:
		inventory = FailingInventory.new(_saves(), "default")
	var service := EquipmentService.new(repository, persistence, inventory)
	var options: Dictionary = service.options(id)
	if not options["ok"]:
		return options
	return service.change(id, equipment_id, options["digest"])


# {
#   責務: [_run_ledger: 空きの数と、種族の制限が能力値の補正と同じ判定であることを検査します]
#   処理: [1: 空きの計算を確かめ、全種族と全装備の組を補正の装備選択と照合します]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_ledger() -> void:
	_check(Ledger.free_count(2, 1) == 1 and Ledger.free_count(1, 3) == 0, "空きは所持数から装備中を引き、0未満は0")
	var document: Dictionary = _repository().load_equipment()["value"]
	var all := Ledger.definitions(document)
	_check(all.size() == 6, "装備は6種")
	for species: String in ["hero", "slime", "ball_slime", "dice_slime", "metal_slime", "ghost", "maru", "kadoka"]:
		for id: String in all:
			var applied: bool = Modifiers._select_equipment(document, id, species)["status"]["applied"]
			_check(Ledger.allowed(all[id], species) == applied, "種族の制限が補正と同じ: %s %s" % [species, id])


# {
#   責務: [_run_service: 選択肢、能力値の変化、種族の制限、同じ装備の不足、控え、外す、補充を検査します]
#   処理: [1: 所持品と装備を整えて、付け替えと保存内容を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_service() -> void:
	var hero := _id_of("hero")
	var ball := _id_of("ball_slime")
	_reset({"light_cloth": 1, "ken": 1})
	var options: Dictionary = _service().options(hero)
	_check(options["ok"], "選択肢を作れる: " + str(options.get("message", "")))
	var cloth := _row(options, "light_cloth")
	_check(
		cloth.get("reason") == "" and " ".join(PackedStringArray(cloth.get("changes", []))).contains("防 "),
		"能力値の変化を出す: " + str(cloth)
	)
	_check(_row(options, "wood_staff").is_empty(), "持っていない装備は並べない")
	_check(_row(options, "ken").get("reason") == "この種族は装備できません", "種族の制限")
	var before := _text(_monster_path(hero))
	_check(not _change(hero, "ken")["ok"] and _text(_monster_path(hero)) == before, "装備できない種族には書かない")
	var items_before := _text(_items_path())
	var ai_before := _text(_monster_path(hero).get_base_dir().path_join("ai.json"))
	var equipped := _change(hero, "light_cloth")
	_check(equipped["ok"] and _equipped(hero) == "light_cloth", "装備を保存する: " + str(equipped))
	_check(_text(_items_path()) == items_before, "装備しても所持品は変わらない")
	_check(_text(_monster_path(hero).get_base_dir().path_join("ai.json")) == ai_before, "ai.jsonは変えない")
	_check(_text(_monster_path(hero)).contains('"level": 1,'), "整数は整数のまま保つ: " + _text(_monster_path(hero)))
	_check(_row(_service().options(hero), "light_cloth").get("reason") == "装備中", "今の装備は装備中")
	# 同じ装備を2体に付ける時は、空きが無ければ断ります。
	before = _text(_monster_path(ball))
	var second := _change(ball, "light_cloth")
	_check(not second["ok"] and str(second["message"]).contains("空きがありません"), "同じ装備の2体目は不足: " + str(second))
	_check(_text(_monster_path(ball)) == before and _text(_items_path()) == items_before, "不足では何も変わらない")
	var removed := _change(hero, "")
	_check(removed["ok"] and _text(_monster_path(hero)).contains('"equipment_id": null'), "外すとnullを書く")
	# 控えの装備も数えます。
	_check(_change("bench_a", "light_cloth")["ok"], "控えに装備する")
	_check(not _change(hero, "light_cloth")["ok"], "控えの装備中の分は使えない")
	# 所持数が装備中より少ないセーブは、外す前に装備中の数まで補充します。
	_reset({})
	_set_equipped("bench_a", "ken")
	_set_equipped("bench_b", "ken")
	_check(_change("bench_a", "")["ok"] and _count("ken") == 2, "装備中の数まで補充して外す: %d" % _count("ken"))
	_check(_change("bench_b", "")["ok"] and _count("ken") == 2, "補充は繰り返しても増えない")
	_reset({})
	_set_equipped("bench_a", "ken")
	_check(not _change(ball, "ken")["ok"] and _count("ken") == 0, "不足している装備は他の仲間へ付けられない")


# {
#   責務: [_run_failures: 保存の失敗、補充の後の失敗、ダイジェストの不一致を検査します]
#   処理: [1: 書込みだけが失敗する依存と外部の書換えで失敗させ、数と個体を確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_failures() -> void:
	_reset({"light_cloth": 1})
	var path := _monster_path("bench_a")
	var before := _text(path)
	var items_before := _text(_items_path())
	var failed := _change_failing("bench_a", "light_cloth", true, false)
	_check(not failed["ok"] and str(failed["message"]).contains("保存できません"), "保存の失敗を理由にする: " + str(failed))
	_check(_text(path) == before and _text(_items_path()) == items_before, "保存の失敗では数と個体が変わらない")
	# 補充の書込みの失敗では、何も変わりません。
	_reset({})
	_set_equipped("bench_a", "ken")
	before = _text(path)
	items_before = _text(_items_path())
	failed = _change_failing("bench_a", "", false, true)
	_check(not failed["ok"] and _text(path) == before and _text(_items_path()) == items_before, "補充の失敗では変わらない: " + str(failed))
	# 補充の後で個体の保存が失敗しても、装備中の物を持っている正しい状態です。
	failed = _change_failing("bench_a", "", true, false)
	_check(not failed["ok"] and _text(path) == before and _count("ken") == 1, "補充の後の失敗: " + str(failed))
	_check(_change("bench_a", "")["ok"] and _count("ken") == 1, "やり直しても増えない")
	# 選択肢を作った後の外部の変更は、ダイジェストの不一致で書きません。
	_reset({"light_cloth": 1})
	_set_equipped("bench_a", "ken")
	var options: Dictionary = _service().options("bench_a")
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	file.seek_end()
	file.store_string("\n")
	file.close()
	before = _text(path)
	items_before = _text(_items_path())
	var stale: Dictionary = _service().change("bench_a", "light_cloth", options["digest"])
	_check(not stale["ok"] and str(stale["message"]).contains("外部で変更"), "外部の変更は理由を出す: " + str(stale))
	_check(_text(path) == before and _text(_items_path()) == items_before, "不一致では数と個体が変わらない")


# {
#   責務: [_run_sale: 装備中の分を、画面を通さない売却の処理が拒否することを検査します]
#   処理: [1: 所持1装備1は拒否し、所持2装備1は1個だけ売れることを確かめます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_sale() -> void:
	var shops := ShopContract.load_file(OS.get_environment("KADOKA_CONTENT_ROOT").path_join(ShopContract.SHOPS_PATH))
	var shop: Dictionary = ShopContract.shop_of(shops, "greenwood")["shop"]
	_reset({"light_cloth": 1})
	_set_equipped("bench_a", "light_cloth")
	var before := _text(_items_path())
	var refused: Dictionary = _inventory().sell(shop, "light_cloth")
	_check(not refused["ok"] and refused["error"] == "equipped", "装備中の分は売れない: " + str(refused))
	_check(_text(_items_path()) == before, "拒否した時は書かない")
	_write_items({"light_cloth": 2})
	_check(_inventory().sell(shop, "light_cloth")["ok"] and _count("light_cloth") == 1, "空きの分は売れる")
	_check(not _inventory().sell(shop, "light_cloth")["ok"], "残りの装備中は売れない")
	_write_items({})
	_check(_inventory().sell(shop, "light_cloth")["error"] == "equipped", "所持が不足するセーブでも装備中は売れない")


# {
#   責務: [_run_unreadable: 読めない個体がある時に、付け替えと装備の売却を断ることを検査します]
#   処理: [1: 壊れた個体を加えて確かめ、最後に取り除きます]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_unreadable() -> void:
	var shops := ShopContract.load_file(OS.get_environment("KADOKA_CONTENT_ROOT").path_join(ShopContract.SHOPS_PATH))
	var shop: Dictionary = ShopContract.shop_of(shops, "greenwood")["shop"]
	_reset({"light_cloth": 2, "apple": 2, "lost_gear": 1})
	var folder := _profile().path_join("monsters/broken")
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(folder.path_join("monster.json"), FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	var options: Dictionary = _service().options("bench_a")
	_check(not options["ok"] and str(options["message"]).contains("読めない仲間"), "読めない個体があれば断る: " + str(options))
	var before := _text(_monster_path("bench_a"))
	_check(not _service().change("bench_a", "light_cloth", "x")["ok"] and _text(_monster_path("bench_a")) == before, "付け替えない")
	_check(_inventory().sell(shop, "light_cloth")["error"] == "unreadable_monster", "装備は売らない")
	_check(_inventory().sell(shop, "apple")["error"] == "unreadable_monster", "確かめた道具が無い時は全て断る")
	var informed := _inventory()
	informed.plain_item_ids = ["apple"]
	_check(informed.sell(shop, "apple")["ok"], "装備でないと確かめた道具は売れる")
	_check(not informed.sell(shop, "light_cloth")["ok"] and _count("light_cloth") == 2, "装備の数は変わらない")
	_check(informed.sell(shop, "light_cloth")["error"] == "unreadable_monster", "確かめていない道具は売らない")
	# 定義から消えた装備IDを持つ仲間のai.jsonが壊れている時も、その装備は売れません。
	var ai_folder := _profile().path_join("monsters/ai_broken")
	DirAccess.make_dir_recursive_absolute(ai_folder)
	var record: Dictionary = JSON.parse_string(_text(_monster_path("bench_a")))
	record["equipment_id"] = "lost_gear"
	file = FileAccess.open(ai_folder.path_join("monster.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(record))
	file.close()
	file = FileAccess.open(ai_folder.path_join("ai.json"), FileAccess.WRITE)
	file.store_string("{ broken")
	file.close()
	var lost: Dictionary = _inventory().sell(shop, "lost_gear")
	_check(lost.get("error") == "unreadable_monster", "定義から消えた装備は売らない: " + str(lost))
	_check(_count("lost_gear") == 1, "売らなかった装備の数は変わらない")
	var known: Array = ItemNameRepository.load_plain_ids(OS.get_environment("KADOKA_CONTENT_ROOT"))
	_check("apple" in known and "magic_drop" in known and "kago" in known, "道具カタログは果物・薬・道具のIDを入れる")
	_check(not ("light_cloth" in known) and not ("ken" in known), "装備のIDは道具カタログに入らない")
	DirAccess.remove_absolute(ai_folder.path_join("ai.json"))
	DirAccess.remove_absolute(ai_folder.path_join("monster.json"))
	DirAccess.remove_absolute(ai_folder)
	DirAccess.remove_absolute(folder.path_join("monster.json"))
	DirAccess.remove_absolute(folder)


# {
#   責務: [_flawed_service: 装備の定義の一部を差し替えたサービスを作ります]
#   処理: [1: 差し替えた取得先と検査用の保存先でEquipmentServiceを作ります]
#   引数: [patch: light_clothへ上書きするキーと値（Dictionary）]
#   戻り値: [result: EquipmentService（RefCounted）]
# }
func _flawed_service(patch: Dictionary) -> RefCounted:
	var repository := PatchedRepository.new(OS.get_environment("KADOKA_CONTENT_ROOT"))
	repository.patch = patch
	return EquipmentService.new(repository, _persistence(), _inventory())


# {
#   責務: [_run_calculation: 能力値を計算できない装備が、選べず・書かれず、外すだけは選べることを検査します]
#   処理: [
#     1: 装備の倍率を壊したサービスで、理由の付いた行と書かない付け替えを確かめます
#     2: 壊れた装備を付けている時は、外すだけが選べることを確かめます
#     3: 変化が無いと確かめられた時だけ「変わりません」になることを確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_calculation() -> void:
	var broken := _flawed_service({"stat_multipliers": "壊れた値"})
	_reset({"light_cloth": 1})
	var options: Dictionary = broken.options("bench_a")
	_check(options["ok"], "計算できない装備があっても選択肢は作れる: " + str(options.get("message", "")))
	var cloth := _row(options, "light_cloth")
	_check(cloth.get("reason") == "能力値を計算できません" and not cloth["changes_known"], "計算できない装備は理由を付けて選べない: " + str(cloth))
	_check(_row(options, "").get("reason") == "装備中", "未装備では外すが装備中")
	var before := _text(_monster_path("bench_a"))
	var items_before := _text(_items_path())
	var refused: Dictionary = broken.change("bench_a", "light_cloth", options["digest"])
	_check(not refused["ok"] and str(refused["message"]).contains("能力値を計算できません"), "計算できない付け替えは断る: " + str(refused))
	_check(_text(_monster_path("bench_a")) == before and _text(_items_path()) == items_before, "計算できない付け替えは何も書かない")
	# 壊れた装備を付けていても、外した後を計算できれば外せます。
	_set_equipped("bench_a", "light_cloth")
	options = broken.options("bench_a")
	var removal := _row(options, "")
	_check(removal.get("reason") == "" and not removal["changes_known"], "今の装備が計算できなくても外すは選べる: " + str(removal))
	_check(broken.change("bench_a", "", options["digest"])["ok"] and _equipped("bench_a") == "", "壊れた装備を外して保存する")
	# 前後とも計算できて差が無い時だけ、変化は空で確定します。
	var plain := _flawed_service({"stat_multipliers": {}})
	_reset({"light_cloth": 1})
	var same: Dictionary = plain.options("bench_a")
	var cloth_same := _row(same, "light_cloth")
	_check(
		cloth_same.get("reason") == "" and cloth_same["changes_known"] and cloth_same["changes"].is_empty(),
		"差が無い時は変化を確定する: " + str(cloth_same)
	)
	_check(plain.change("bench_a", "light_cloth", same["digest"])["ok"], "差が無い装備も付けられる")


# {
#   責務: [_run_no_save: まだセーブが無い冒険では理由を出して断ることを検査します]
#   処理: [1: 存在しないセーブ名で選択肢を作ります]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_no_save() -> void:
	var options: Dictionary = _service("nosave").options("bench_a")
	_check(not options["ok"] and options["message"] == EquipmentService.NO_SAVE_REASON, "未保存は理由を出す: " + str(options))


# {
#   責務: [_run_screen: 買う、付ける、保存、読み直し、能力値、売却の拒否までをキー操作中心に通します]
#   処理: [
#     1: 店でかるい服を買います
#     2: キーだけで台帳、ステータス、装備の一覧を開き、付けて、1段ずつ戻ります
#     3: 探索画面を作り直して保存内容と能力値を確かめ、持ち物と店の表示と売却の拒否を確かめます
#   ]
#   引数: []
#   戻り値: [result: なし（void）]
# }
func _run_screen() -> void:
	_reset({})
	_write_items({}, 100)
	var field: Control = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	field.open_shop("greenwood")
	await process_frame
	var shop_view = field.shop_view
	var index: int = shop_view._ids.find("light_cloth")
	shop_view.item_list.select(index)
	_check(shop_view.item_list.get_item_text(index).begins_with("かるい服  60ゴールド"), "店は装備名を出す")
	_check(shop_view.trade() and _count("light_cloth") == 1, "かるい服を買う")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_F6)
	var roster = field.roster_view
	_check(roster.visible, "F6で台帳を開く")
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	await _tap(KEY_ENTER)
	var page = roster.status_view
	_check(page.visible, "キーでステータスを開く")
	var id := str(roster._records[0]["monster"]["id"])
	var old_defense: int = field.owned_snapshot["records"][id]["progression"]["modifiers"]["stats"]["defense"]
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	_check(page.equip_button.has_focus(), "Tabでそうびをかえるへ移る")
	await _tap(KEY_ENTER)
	var equipment = roster.equipment_view
	_check(equipment.visible and not page.visible and equipment.item_list.has_focus(), "Enterで装備の一覧を開く")
	# 左右キーは個体を切り替えず、Eは編成を開きません。
	var heading: String = equipment.heading.text
	await _tap(KEY_RIGHT)
	await _tap(KEY_E)
	_check(equipment.visible and equipment.heading.text == heading and not field.party_view.visible, "装備の一覧では個体も画面も変わらない")
	await _tap(KEY_ESCAPE)
	_check(page.visible and not equipment.visible and page.equip_button.has_focus(), "Escでステータスへ戻る")
	await _tap(KEY_ENTER)
	await _tap(KEY_DOWN)
	_check(
		equipment.detail.text.contains("軽い防具。") and equipment.detail.text.contains("防 "), "説明と変化を出す: " + equipment.detail.text
	)
	await _tap(KEY_ENTER)
	_check(_equipped(id) == "light_cloth", "Enterで装備して保存する")
	_check(
		page.visible and not equipment.visible and page.note.text.contains("かるい服を装備しました"), "結果を出してステータスへ戻る: " + page.note.text
	)
	_check(page.body.text.contains("装備: かるい服"), "ステータスは装備名: " + page.body.text)
	_check(roster.body.text.contains("装備: かるい服"), "台帳は装備名")
	var new_defense: int = field.owned_snapshot["records"][id]["progression"]["modifiers"]["stats"]["defense"]
	_check(new_defense > old_defense, "読み直した能力値が変わる: %d → %d" % [old_defense, new_defense])
	await _tap(KEY_ESCAPE)
	_check(roster.visible and roster.scrolling.visible and not page.visible, "Escで一覧へ戻る")
	await _tap(KEY_ESCAPE)
	_check(not roster.visible, "Escで台帳を閉じる")
	field.queue_free()
	await process_frame
	field = load(FIELD_SCENE).instantiate()
	root.add_child(field)
	await process_frame
	field.set_process(false)
	field.open_owned_roster()
	_check(
		field.owned_snapshot["records"][id]["progression"]["modifiers"]["stats"]["defense"] == new_defense, "読み直しても能力値が保たれる"
	)
	field.roster_view.hide()
	field.open_inventory()
	await process_frame
	var bag = field.inventory_view
	_check(bag.item_list.get_item_text(0) == "かるい服  x1（装備中 1）", "持ち物の表示: " + bag.item_list.get_item_text(0))
	_check(bag.detail.text.contains("仲間のステータス画面で装備します。"), "持ち物の説明")
	bag.hide()
	field.open_shop("greenwood")
	await process_frame
	shop_view = field.shop_view
	shop_view.toggle_mode()
	_check(shop_view.item_list.get_item_text(0).contains("（装備中 1）"), "店でも装備中の数が分かる")
	var gold_before := _text(_items_path())
	_check(not shop_view.trade() and shop_view.result_note.text.contains("装備中"), "店で売れない理由: " + shop_view.result_note.text)
	_check(_text(_items_path()) == gold_before, "店の拒否では書かない")
	field.queue_free()
	await process_frame


# {
#   責務: [_tap: 1つのキーを押して離し、入力を処理させます]
#   処理: [1: 押下と解放の入力イベントを順に画面へ渡し、各フレームを進めます]
#   引数: [keycode: キー（Key）]
#   戻り値: [result: なし（void）]
# }
func _tap(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		root.push_input(event)
		await process_frame
	await process_frame
